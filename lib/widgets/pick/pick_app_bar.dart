import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_sreerajp_imgvidgal/l10n/generated/app_localizations.dart';
import 'package:in_sreerajp_imgvidgal/models/pick/pick_request.dart';
import 'package:in_sreerajp_imgvidgal/providers/pick_providers.dart';
import 'package:in_sreerajp_imgvidgal/providers/selection_providers.dart';

/// The timeline's bar while another app waits for the user to choose.
///
/// It says what to choose, offers X to give up, and, when the other app takes
/// several items, a "Done (n)" button. It replaces the normal bar, so search,
/// PDF export and the menu are out of reach until the pick is over.
class PickAppBar extends ConsumerWidget implements PreferredSizeWidget {
  final PickRequest request;

  /// Called when "Done" sends the ticked items back but Android refuses.
  final VoidCallback onFailed;

  const PickAppBar({super.key, required this.request, required this.onFailed});

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final count = ref.watch(selectionCountProvider);

    final title = switch (request.kind) {
      PickKind.image => l10n.titlePickPhoto,
      PickKind.video => l10n.titlePickVideo,
      PickKind.any => l10n.titlePickAny,
    };

    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.close),
        tooltip: l10n.tooltipPickCancel,
        onPressed: () => ref.read(pickControllerProvider).cancel(),
      ),
      title: Text(title),
      actions: [
        if (request.allowMultiple && count > 0)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: FilledButton(
              onPressed: () async {
                final ids = ref.read(selectionProvider).toList();
                final sent = await ref
                    .read(pickControllerProvider)
                    .finishWithIds(ids);
                if (!sent) onFailed();
              },
              child: Text(l10n.labelPickDone(count)),
            ),
          ),
      ],
    );
  }
}
