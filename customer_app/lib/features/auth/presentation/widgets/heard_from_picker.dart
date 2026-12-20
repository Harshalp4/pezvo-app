import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/install_attribution.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_color_scheme.dart';
import '../../data/marketing_repository.dart';
import '../../domain/models/heard_from.dart';

/// One-tap "How did you hear about Pezvo?" chips. "Pezvo salesperson" asks
/// which one (or "Don't remember"); "Other" offers a short text box.
class HeardFromPicker extends StatefulWidget {
  const HeardFromPicker({
    super.key,
    required this.options,
    required this.selection,
    required this.onChanged,
  });

  final HeardFromOptions options;
  final HeardFromSelection selection;
  final ValueChanged<HeardFromSelection> onChanged;

  @override
  State<HeardFromPicker> createState() => _HeardFromPickerState();
}

class _HeardFromPickerState extends State<HeardFromPicker> {
  final _other = TextEditingController();

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    final c = context.colors;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        color: selected ? Colors.white : c.textPrimary,
      ),
      selectedColor: c.primary,
      backgroundColor: c.surface,
      side: BorderSide(color: selected ? c.primary : c.border),
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sel = widget.selection;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final o in widget.options.options)
              _chip(o, sel.answer == o, () {
                _other.clear();
                widget.onChanged(sel.choose(o));
              }),
          ],
        ),
        if (sel.isSalesperson && widget.options.salespeople.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            'Who helped you?',
            style: TextStyle(fontSize: 12, color: c.textSecondary),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final s in widget.options.salespeople)
                _chip(
                  s.name,
                  sel.salespersonId == s.id,
                  () => widget.onChanged(sel.chooseSalesperson(s.id)),
                ),
              _chip(
                'Don\u2019t remember',
                sel.salespersonUnknown,
                () => widget.onChanged(sel.chooseSalesperson(null)),
              ),
            ],
          ),
        ],
        if (sel.isOther) ...[
          const SizedBox(height: 10),
          TextField(
            key: const Key('heard-from-other'),
            controller: _other,
            maxLength: HeardFromSelection.maxOtherLength,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (t) => widget.onChanged(sel.withOtherText(t)),
            style: TextStyle(color: c.textPrimary, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Where did you hear about us? (optional)',
              counterText: '',
              isDense: true,
              filled: true,
              fillColor: c.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: c.border),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Small dismissible card on home for signed-in customers who were never
/// asked (signed up before the question existed). Shows nothing otherwise.
/// Also sends the install signals to the account once.
class HeardFromHomeCard extends ConsumerStatefulWidget {
  const HeardFromHomeCard({super.key, this.margin = EdgeInsets.zero});
  final EdgeInsetsGeometry margin;

  @override
  ConsumerState<HeardFromHomeCard> createState() => _HeardFromHomeCardState();
}

class _HeardFromHomeCardState extends ConsumerState<HeardFromHomeCard> {
  HeardFromOptions? _options;
  var _selection = const HeardFromSelection();
  var _hidden = false;
  var _saving = false;
  var _thanks = false;

  @override
  void initState() {
    super.initState();
    InstallAttribution.reportToAccountOnce(ref.read(dioProvider));
    ref.read(marketingRepositoryProvider).loadIfNeeded().then((o) {
      if (mounted && o != null) setState(() => _options = o);
    });
  }

  Future<void> _send({required bool skip}) async {
    setState(() => _saving = true);
    await ref.read(marketingRepositoryProvider).save(skip ? null : _selection);
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (skip) {
        _hidden = true;
      } else {
        _thanks = true;
      }
    });
    if (!skip) {
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _hidden = true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = _options;
    if (options == null || _hidden) return const SizedBox.shrink();
    final c = context.colors;
    return Padding(
      padding: widget.margin,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 12),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.cardBorder),
        ),
        child:
            _thanks
                ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Thank you! \u{1F64F}',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                )
                : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Quick question: how did you hear about Pezvo?',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Not now',
                          onPressed: _saving ? null : () => _send(skip: true),
                          icon: Icon(Icons.close, color: c.textSecondary),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: HeardFromPicker(
                        options: options,
                        selection: _selection,
                        onChanged: (s) => setState(() => _selection = s),
                      ),
                    ),
                    if (_selection.isComplete(options))
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _saving ? null : () => _send(skip: false),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(64, 44),
                          ),
                          child: const Text(
                            'Send',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                  ],
                ),
      ),
    );
  }
}
