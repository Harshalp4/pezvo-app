import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/care_preferences_provider.dart';

Future<void> showCarePreferencesSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  final saved = await ref.read(carePreferencesProvider.future);
  if (!context.mounted) return;
  final result = await showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => CarePreferencesSheet(initial: saved),
  );
  if (result != null) ref.invalidate(carePreferencesProvider);
}

class CarePreferencesSheet extends StatefulWidget {
  const CarePreferencesSheet({super.key, this.initial = const []});
  final List<String> initial;
  @override
  State<CarePreferencesSheet> createState() => _CarePreferencesSheetState();
}

class _CarePreferencesSheetState extends State<CarePreferencesSheet> {
  late final Set<String> _selected = widget.initial.toSet();
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await saveCarePreferences(_selected.toList());
      if (mounted) Navigator.pop(context, _selected.toList());
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = 'Couldn’t save. Please try again.';
        });
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        24,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Care, your way.',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
                tooltip: 'Close preferences',
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Saved on this device and added to your booking notes. Our team will confirm what is possible at pickup.',
            style: TextStyle(fontSize: 15, height: 1.5),
          ),
          const SizedBox(height: 16),
          for (final option in careOptions)
            CheckboxListTile(
              value: _selected.contains(option),
              title: Text(option),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              onChanged:
                  _saving
                      ? null
                      : (selected) => setState(() {
                        if (selected == true) {
                          _selected.add(option);
                        } else {
                          _selected.remove(option);
                        }
                      }),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving…' : 'Save preferences'),
          ),
        ],
      ),
    ),
  );
}
