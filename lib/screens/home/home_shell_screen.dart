import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_sreerajp_imgvidgal/widgets/common/grid_viewport_reporter.dart';
import 'package:in_sreerajp_imgvidgal/l10n/generated/app_localizations.dart';
import 'package:in_sreerajp_imgvidgal/providers/media_providers.dart';
import 'package:in_sreerajp_imgvidgal/providers/pick_providers.dart';
import 'package:in_sreerajp_imgvidgal/providers/selection_providers.dart';
import 'package:in_sreerajp_imgvidgal/screens/home/albums_tab.dart';
import 'package:in_sreerajp_imgvidgal/screens/home/folders_tab.dart';
import 'package:in_sreerajp_imgvidgal/screens/memories/memories_screen.dart';
import 'package:in_sreerajp_imgvidgal/screens/timeline/timeline_screen.dart';
import 'package:in_sreerajp_imgvidgal/models/media/media_permission_status.dart';
import 'package:in_sreerajp_imgvidgal/widgets/home/manage_media_prompt_dialog.dart';

/// The top-level home screen with four tabs: Timeline, Memories, Folders,
/// Albums.
///
/// Uses a [NavigationBar] (Material 3) at the bottom and an [IndexedStack]
/// to keep each tab's scroll position and state alive when switching.
///
/// Permission handling lives here because it applies to all the tabs:
/// none of them can show media without it.
class HomeShellScreen extends ConsumerStatefulWidget {
  const HomeShellScreen({super.key});

  @override
  ConsumerState<HomeShellScreen> createState() => _HomeShellScreenState();
}

class _HomeShellScreenState extends ConsumerState<HomeShellScreen> {
  int _tabIndex = 0;

  /// Set once this screen has checked whether to ask for "Manage media".
  bool _manageMediaChecked = false;

  @override
  void initState() {
    super.initState();
  }

  /// Asks for "Manage media" once per app start, after the first frame with
  /// photo access. The provider decides; this only shows the dialog.
  void _maybeAskManageMedia(MediaPermissionStatus status) {
    if (_manageMediaChecked) return;
    _manageMediaChecked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final show = await ref
          .read(manageMediaPromptProvider.notifier)
          .takePrompt(status);
      if (!show || !mounted) return;
      final open = await showManageMediaPromptDialog(context);
      if (open && mounted) {
        await ref.read(mediaStoreChannelProvider).openManageMediaSettings();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final permission = ref.watch(mediaPermissionStatusProvider);
    final selecting = ref.watch(selectionModeProvider);

    // While a selection is running, hide the tab bar so it cannot clash with
    // the batch action bar that the individual tab screens show.
    // While picking for another app only the timeline is offered, so the tab
    // bar is hidden for the whole pick.
    final picking = ref.watch(isPickingProvider);
    final showNavBar = !selecting && !picking;

    // Reports the screen shape so the grids show more columns sideways.
    return GridViewportReporter(
      child: _buildScaffold(context, l10n, permission, picking, showNavBar),
    );
  }

  Widget _buildScaffold(
    BuildContext context,
    AppLocalizations l10n,
    AsyncValue<MediaPermissionStatus> permission,
    bool picking,
    bool showNavBar,
  ) {
    return Scaffold(
      body: permission.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _PermissionMessage(
          icon: Icons.error_outline,
          title: l10n.errorScanFailed,
          actionLabel: l10n.labelScanMedia,
          onAction: () => ref.invalidate(mediaPermissionStatusProvider),
        ),
        data: (status) {
          if (!status.canRead) {
            final isPermanentlyDenied =
                status == MediaPermissionStatus.permanentlyDenied;
            return _PermissionMessage(
              icon: Icons.photo_library_outlined,
              title: l10n.labelPermissionRequired,
              body: l10n.bodyPermissionRequired,
              actionLabel: isPermanentlyDenied
                  ? l10n.labelOpenSettings
                  : l10n.labelGrantPermission,
              onAction: () async {
                if (isPermanentlyDenied) {
                  await ref.read(mediaPermissionServiceProvider).openSettings();
                } else {
                  final newStatus = await ref
                      .read(mediaPermissionServiceProvider)
                      .request();
                  ref.invalidate(mediaPermissionStatusProvider);
                  if (newStatus.canRead) {
                    await ref.read(mediaScanControllerProvider.notifier).scan();
                  }
                }
              },
            );
          }

          // No "Manage media" question while another app waits for a pick.
          if (!picking) _maybeAskManageMedia(status);
          return IndexedStack(
            index: picking ? 0 : _tabIndex,
            children: const <Widget>[
              TimelineScreen(),
              MemoriesScreen(),
              FoldersTab(),
              AlbumsTab(),
            ],
          );
        },
      ),
      bottomNavigationBar: showNavBar
          ? NavigationBar(
              selectedIndex: _tabIndex,
              onDestinationSelected: (index) {
                final returningToTimeline = index == 0 && _tabIndex != 0;
                setState(() => _tabIndex = index);
                // The tabs stay alive in an IndexedStack, so coming back to
                // the timeline would otherwise show what was indexed before.
                // The controller ignores this while a scan is already running.
                if (returningToTimeline) {
                  ref
                      .read(mediaScanControllerProvider.notifier)
                      .scan(incremental: true);
                }
              },
              destinations: <NavigationDestination>[
                NavigationDestination(
                  icon: const Icon(Icons.photo_library_outlined),
                  selectedIcon: const Icon(Icons.photo_library),
                  label: l10n.tabTimeline,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.auto_awesome_outlined),
                  selectedIcon: const Icon(Icons.auto_awesome),
                  label: l10n.tabMemories,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.folder_outlined),
                  selectedIcon: const Icon(Icons.folder),
                  label: l10n.tabFolders,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.photo_album_outlined),
                  selectedIcon: const Icon(Icons.photo_album),
                  label: l10n.tabAlbums,
                ),
              ],
            )
          : null,
    );
  }
}

/// Full-screen message for permission and error states.
class _PermissionMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? body;
  final String actionLabel;
  final VoidCallback onAction;

  const _PermissionMessage({
    required this.icon,
    required this.title,
    this.body,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 56, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (body != null) ...[
                const SizedBox(height: 8),
                Text(
                  body!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.refresh),
                label: Text(actionLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
