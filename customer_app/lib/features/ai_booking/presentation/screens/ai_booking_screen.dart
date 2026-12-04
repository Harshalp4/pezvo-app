import 'package:flutter/material.dart';

import '../../../../core/theme/app_color_scheme.dart';
import '../providers/ai_booking_provider.dart';
import '../widgets/ai_chat_panel.dart';
import '../widgets/bubbles_face.dart';

/// True while the Bubbles sheet is open — the global floating bubble watches
/// this and hides itself so it doesn't float over the open chat.
final ValueNotifier<bool> aiSheetOpen = ValueNotifier<bool>(false);

/// Opens Bubbles (the AI assistant) as an in-place popup — an 80%-height bottom
/// sheet over the current screen, with a close button. Used by BOTH the home
/// "Book with AI" bar and the global floating bubble. There is intentionally no
/// full-page version — the assistant is always a popup, per the design.
Future<void> showAiAssistantSheet(
  BuildContext context, {
  bool autoListen = false,
}) {
  final c = context.colors;
  // Drives the header droplet's mood live from the conversation state.
  final mode = ValueNotifier<BubblesMode>(
    autoListen ? BubblesMode.listening : BubblesMode.looking,
  );
  aiSheetOpen.value = true;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: c.surface,
    // We draw our own slim grip below; disable Material's drag handle so we
    // don't get a doubled handle + its large reserved top band.
    showDragHandle: false,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      final cc = ctx.colors;
      final viewInsets = MediaQuery.of(ctx).viewInsets.bottom;
      return Padding(
        padding: EdgeInsets.only(bottom: viewInsets),
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.82,
          child: Column(
            children: [
              // Slim grip.
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: 8, bottom: 6),
                decoration: BoxDecoration(
                  color: cc.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              // Compact header: the live droplet + name + one-line subtitle.
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 6, 8),
                child: Row(
                  children: [
                    ValueListenableBuilder<BubblesMode>(
                      valueListenable: mode,
                      builder: (_, m, __) => BubblesFace(size: 34, mode: m),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          kAiAssistantName,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15.5,
                            height: 1.1,
                            color: cc.textPrimary,
                          ),
                        ),
                        Text(
                          'Your laundry assistant',
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.1,
                            color: cc.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Close',
                      icon: Icon(
                        Icons.close,
                        color: cc.textSecondary,
                        size: 22,
                      ),
                      onPressed: () => Navigator.of(ctx).maybePop(),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: cc.border),
              Expanded(
                child: AiChatPanel(
                  inSheet: true,
                  autoListen: autoListen,
                  modeNotifier: mode,
                ),
              ),
            ],
          ),
        ),
      );
    },
  ).whenComplete(() {
    aiSheetOpen.value = false;
    mode.dispose();
  });
}
