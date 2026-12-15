import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/platform/vyro_device.dart';
import '../../../../core/services/app_update_service.dart';
import '../../../../core/services/native_platform_service.dart';
import '../../../../core/services/settings_service.dart';
import '../../../../core/services/share_intent_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_motion.dart';
import '../../../../shared/navigation/vyro_dock.dart';
import '../../../../shared/navigation/vyro_desktop_navigation.dart';
import '../../../../shared/navigation/vyro_desktop_now_panel.dart';
import '../../../../shared/navigation/vyro_tv_exit_dialog.dart';
import '../../../../shared/navigation/vyro_tv_focus_shell.dart';
import '../../../../shared/navigation/vyro_tv_navigation.dart';
import '../../../../shared/navigation/vyro_tv_text_guard.dart';
import '../../../../shared/widgets/vyro_logo.dart';
import '../../../../shared/widgets/vyro_update_dialog.dart';
import '../../../music_player/presentation/bloc/music_player_cubit.dart';
import '../../../music_player/presentation/screens/music_tab.dart';
import '../../../music_player/presentation/screens/vyro_now_playing_screen.dart';
import '../../../capture/presentation/clipboard_link_chip.dart';
import '../../../capture/presentation/link_drop_target.dart';
import '../../../capture/presentation/vyro_capture_layer.dart';
import '../../../settings/presentation/screens/settings_tab.dart';
import '../../data/models/download_task.dart';
import '../bloc/download_bloc.dart';
import '../bloc/download_event.dart';
import '../bloc/download_state.dart';
import 'downloads_tab.dart';
import 'home_tab.dart';
import 'library_tab.dart';

class MainScreen extends StatefulWidget {
  final ValueChanged<ThemeMode> onThemeModeChanged;

  const MainScreen({super.key, required this.onThemeModeChanged});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  int _currentIndex = 0;
  final GlobalKey<HomeTabState> _homeTabKey = GlobalKey<HomeTabState>();
  late ThemeMode _selectedThemeMode;
  final GlobalKey<VyroCaptureLayerState> _captureKey =
      GlobalKey<VyroCaptureLayerState>();
  bool _captureOpen = false;
  Timer? _startupUpdateTimer;
  final GlobalKey<VyroTvFocusShellState> _tvShellKey =
      GlobalKey<VyroTvFocusShellState>();
  bool _exitDialogOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    VyroTvTextGuard.install();
    _selectedThemeMode = SettingsService.instance.getThemeMode();

    // TV is a music player: no shared links, "open with" URLs or launcher
    // quick actions (paste / recognize) exist there, so none are wired.
    if (!VyroDevice.isTv) {
      ShareIntentService.instance.initialize(
        onUrlReceived: _openIncomingUrlInHome,
      );

      NativePlatformService.instance.setOpenMainUrlHandler(
        _openIncomingUrlInHome,
      );
      NativePlatformService.instance.getMainOpenUrl().then((url) {
        if (url != null && url.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _openIncomingUrlInHome(url);
          });
        }
      });

      NativePlatformService.instance.setQuickActionHandler(_handleQuickAction);
      NativePlatformService.instance.getPendingQuickAction().then((action) {
        if (action != null && action.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _handleQuickAction(action);
          });
        }
      });
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _refreshMusicLibrary();
        _scheduleStartupUpdateCheck();
      }
    });
  }

  void _scheduleStartupUpdateCheck() {
    if (!SettingsService.instance.getAutoCheckUpdates()) return;
    _startupUpdateTimer?.cancel();
    _startupUpdateTimer = Timer(const Duration(milliseconds: 1600), () {
      _runStartupUpdateCheck();
    });
  }

  Future<void> _runStartupUpdateCheck() async {
    if (!mounted) return;
    final result = await AppUpdateService.instance.checkForUpdates();
    if (!mounted) return;
    final release = result.release;
    if (result.hasUpdate && release != null) {
      await showVyroUpdateDialog(
        context,
        release: release,
        currentVersion: result.currentVersion,
        deviceAbi: result.deviceAbi,
        allowSkipVersion: true,
        changelog: result.changelog,
        channel: result.channel,
      );
    }
  }

  void _refreshMusicLibrary() {
    final completedAudio = context
        .read<DownloadBloc>()
        .state
        .completedTasks
        .where((t) => t.mediaType == MediaType.audio)
        .toList();
    context.read<MusicPlayerCubit>().refreshLibrary(
      completedAudioTasks: completedAudio,
    );
  }

  void _openIncomingUrlInHome(String url) {
    if (!mounted) return;
    _openCapture(tab: 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _homeTabKey.currentState?.handleIncomingUrl(url);
    });
  }

  void _openCapture({int tab = 0}) {
    // TV is a music player: saving by link needs typing, so it is not offered.
    if (!mounted || VyroDevice.isTv) return;
    setState(() => _captureOpen = true);
    _captureKey.currentState?.showTab(tab);
  }

  void _closeCapture() {
    if (!mounted || !_captureOpen) return;
    setState(() => _captureOpen = false);
  }

  void _handleQuickAction(String action) {
    if (!mounted) return;
    if (action == 'paste_and_analyze') _openCapture(tab: 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (action == 'paste_and_analyze') {
        _homeTabKey.currentState?.pasteAndAnalyzeFromClipboard();
      } else if (action == 'listen_music') {
        _homeTabKey.currentState?.openMusicRecognition();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      SettingsService.instance.reload();
      context.read<DownloadBloc>().add(const SyncTasksEvent());
      _refreshMusicLibrary();
    }
  }

  @override
  void dispose() {
    _startupUpdateTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    VyroTvTextGuard.uninstall();
    ShareIntentService.instance.dispose();
    super.dispose();
  }

  void _onTabSelected(int index, {bool deferRefresh = false}) {
    setState(() {
      _currentIndex = index;
    });
    if (index == 0) {
      final playerCubit = context.read<MusicPlayerCubit>();
      playerCubit.prewarmConnections();
      playerCubit.loadDiscoveryFeed();
    } else if (index == 2) {
      // Leaving the Capture layer: let its slide-out finish before the
      // library rescan starts competing for the UI thread.
      if (deferRefresh) {
        Future<void>.delayed(
          VyroMotion.slow + const Duration(milliseconds: 60),
          () {
            if (mounted) _refreshMusicLibrary();
          },
        );
      } else {
        _refreshMusicLibrary();
      }
    }
  }

  /// TV Back / Escape, in priority order (open routes - sheets, dialogs, the
  /// queue lift, pushed screens - already consumed Back before this runs):
  /// close Capture -> leave a focused text field -> return to Descubrir (focus
  /// on the rail) -> ask for confirmation before exiting.
  void _handleTvBack() {
    if (!mounted) return;
    if (_captureOpen) {
      _closeCapture();
    } else if (VyroTvTextGuard.leaveFocusedField()) {
      return;
    } else if (_currentIndex != 0) {
      _onTabSelected(0);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _tvShellKey.currentState?.focusRail(),
      );
    } else {
      _confirmExit();
    }
  }

  Future<void> _confirmExit() async {
    if (_exitDialogOpen || !mounted) return;
    _exitDialogOpen = true;
    final exit = await showVyroExitDialog(context);
    _exitDialogOpen = false;
    if (exit) await SystemNavigator.pop();
  }

  void _handleThemeModeChanged(ThemeMode mode) {
    setState(() => _selectedThemeMode = mode);
    widget.onThemeModeChanged(mode);
  }

  void _openSettingsScreen() {
    final playerCubit = context.read<MusicPlayerCubit>();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BlocProvider<MusicPlayerCubit>.value(
          value: playerCubit,
          child: SettingsScreen(
            currentThemeMode: _selectedThemeMode,
            onThemeModeChanged: _handleThemeModeChanged,
          ),
        ),
      ),
    );
  }

  double? _aggregateProgress(DownloadState state) {
    final active = state.activeTasks;
    if (active.isEmpty) return null;
    final sum = active.fold<double>(0, (a, t) => a + t.progress);
    return (sum / active.length).clamp(0.0, 1.0);
  }

  Widget _buildTopBar(
    VyroThemeTokens tokens,
    int activeCount,
    double? progress,
  ) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
        child: Row(
          children: [
            const VyroLogo(size: 26, showWordmark: true),
            const Spacer(),
            VyroCaptureChip(
              activeCount: activeCount,
              progress: progress,
              onTap: () => _openCapture(tab: activeCount > 0 ? 1 : 0),
            ),
            const SizedBox(width: 4),
            IconButton(
              icon: Icon(
                Icons.tune_rounded,
                color: tokens.textSecondary,
                size: 22,
              ),
              tooltip: 'Ajustes',
              onPressed: _openSettingsScreen,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return BlocBuilder<DownloadBloc, DownloadState>(
      builder: (context, state) {
        final activeCount = state.activeTasks.length;
        final progress = _aggregateProgress(state);

        final screens = [
          MusicTab(
            section: VyroMusicSection.discover,
            onGoToDownloads: () => _openCapture(tab: 1),
            onGoToLibrary: () => _onTabSelected(2),
            onListenMusic: () =>
                _homeTabKey.currentState?.openMusicRecognition(),
          ),
          MusicTab(
            section: VyroMusicSection.collection,
            onGoToDownloads: () => _openCapture(tab: 1),
            onGoToLibrary: () => _onTabSelected(2),
            onListenMusic: () =>
                _homeTabKey.currentState?.openMusicRecognition(),
          ),
          LibraryTab(
            onPlayAudioInPlayer: () => VyroNowPlayingScreen.open(context),
          ),
        ];

        final captureChild = HomeTab(
          key: _homeTabKey,
          onNavigateToQueue: () => _captureKey.currentState?.showTab(1),
          onOpenSettings: _openSettingsScreen,
        );
        final queueChild = DownloadsTab(
          onPlayAudioInPlayer: () {
            _closeCapture();
            VyroNowPlayingScreen.open(context);
          },
          onGoToLibrary: () {
            _closeCapture();
            _onTabSelected(2, deferRefresh: true);
          },
        );
        final capture = VyroCaptureLayer(
          key: _captureKey,
          open: _captureOpen,
          onClose: _closeCapture,
          queueCount: activeCount,
          capture: captureChild,
          queue: queueChild,
        );

        final isDesktop =
            MediaQuery.sizeOf(context).width >= kVyroDesktopBreakpoint;

        Widget scaffold;
        if (VyroDevice.isTv) {
          final insets = VyroDevice.tvSafeInsets(context);
          scaffold = Scaffold(
            body: VyroMediaKeys(
              autofocus: true,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape):
                      _handleTvBack,
                },
                child: Padding(
                  padding: insets,
                  child: VyroTvFocusShell(
                    key: _tvShellKey,
                    currentIndex: _currentIndex,
                    destinationCount: kVyroDockDestinations.length,
                    railBuilder: (context, nodes) => VyroTvRail(
                      currentIndex: _currentIndex,
                      onDestinationSelected: _onTabSelected,
                      onOpenSettings: _openSettingsScreen,
                      focusNodes: nodes,
                    ),
                    content: IndexedStack(
                      index: _currentIndex,
                      children: [
                        for (var i = 0; i < screens.length; i++)
                          ExcludeFocus(
                            excluding: i != _currentIndex,
                            child: screens[i],
                          ),
                      ],
                    ),
                    nowBar: VyroTvNowBar(
                      onOpenFullPlayer: () =>
                          VyroNowPlayingScreen.open(context),
                      onOpenQueue: () => VyroNowPlayingScreen.openQueueSheet(
                        context,
                        tokens,
                        context.read<MusicPlayerCubit>().state,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        } else if (isDesktop) {
          final width = MediaQuery.sizeOf(context).width;
          final compact = width < 1040;
          final showPanel = width >= 1240;
          final desktopCapture = VyroCaptureLayer(
            key: _captureKey,
            open: _captureOpen,
            onClose: _closeCapture,
            queueCount: activeCount,
            side: true,
            capture: captureChild,
            queue: queueChild,
          );
          void openFull() => VyroNowPlayingScreen.open(context);
          scaffold = Scaffold(
            body: VyroMediaKeys(
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape):
                      _closeCapture,
                  const SingleActivator(
                    LogicalKeyboardKey.digit1,
                    control: true,
                  ): () =>
                      _onTabSelected(0),
                  const SingleActivator(
                    LogicalKeyboardKey.digit2,
                    control: true,
                  ): () =>
                      _onTabSelected(1),
                  const SingleActivator(
                    LogicalKeyboardKey.digit3,
                    control: true,
                  ): () =>
                      _onTabSelected(2),
                  const SingleActivator(
                    LogicalKeyboardKey.keyL,
                    control: true,
                  ): () =>
                      _openCapture(tab: 0),
                },
                child: Focus(
                  autofocus: true,
                  child: Stack(
                    children: [
                      Row(
                        children: [
                          VyroDesktopSidebar(
                            currentIndex: _currentIndex,
                            compact: compact,
                            activeDownloadsCount: activeCount,
                            downloadProgress: progress,
                            onDestinationSelected: _onTabSelected,
                            onOpenSettings: _openSettingsScreen,
                            onOpenCapture: () =>
                                _openCapture(tab: activeCount > 0 ? 1 : 0),
                          ),
                          Expanded(
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 1560,
                                ),
                                child: IndexedStack(
                                  index: _currentIndex,
                                  children: screens,
                                ),
                              ),
                            ),
                          ),
                          if (showPanel)
                            Container(
                              width: 380,
                              color: tokens.surface,
                              child: VyroDesktopNowPanel(
                                onOpenFullPlayer: openFull,
                                onOpenEqualizer: () =>
                                    VyroNowPlayingScreen.openEqualizerSheet(
                                      context,
                                    ),
                                onOpenQueue: () =>
                                    VyroNowPlayingScreen.openQueueSheet(
                                      context,
                                      tokens,
                                      context.read<MusicPlayerCubit>().state,
                                    ),
                              ),
                            ),
                        ],
                      ),
                      Positioned.fill(child: desktopCapture),
                      Positioned.fill(
                        child: ClipboardLinkChipHost(
                          onSave: _openIncomingUrlInHome,
                          recheck: _captureOpen,
                          alignment: Alignment.topCenter,
                          padding: EdgeInsets.fromLTRB(
                            16,
                            16,
                            16 + (_captureOpen ? 520 : 0),
                            0,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            bottomNavigationBar: showPanel
                ? null
                : VyroDesktopPlayerBar(
                    onOpenFullPlayer: openFull,
                    onOpenEqualizer: () =>
                        VyroNowPlayingScreen.openEqualizerSheet(context),
                    onOpenQueue: () => VyroNowPlayingScreen.openQueueSheet(
                      context,
                      tokens,
                      context.read<MusicPlayerCubit>().state,
                    ),
                  ),
          );
        } else {
          final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
          scaffold = Scaffold(
            body: Stack(
              children: [
                Column(
                  children: [
                    _buildTopBar(tokens, activeCount, progress),
                    Expanded(
                      child: IndexedStack(
                        index: _currentIndex,
                        children: screens,
                      ),
                    ),
                  ],
                ),
                if (!keyboardOpen)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: VyroDock(
                      currentIndex: _currentIndex,
                      onSelected: _onTabSelected,
                      onOpenPlayer: () => VyroNowPlayingScreen.open(context),
                      onOpenCapture: () => _openCapture(tab: 1),
                      downloadProgress: progress,
                    ),
                  ),
                Positioned.fill(child: capture),
                // "Enlace copiado" chip (phone only; never on TV).
                Positioned.fill(
                  child: ClipboardLinkChipHost(
                    onSave: _openIncomingUrlInHome,
                    recheck: _captureOpen,
                    padding: EdgeInsets.fromLTRB(
                      16,
                      0,
                      16,
                      MediaQuery.paddingOf(context).bottom + 108,
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        // Windows: drop a link / .url shortcut anywhere on the window.
        if (!VyroDevice.isTv) {
          scaffold = VyroLinkDropTarget(
            onLink: _openIncomingUrlInHome,
            child: scaffold,
          );
        }

        // TV Back is fully managed here (see _handleTvBack); other form
        // factors keep the system behavior (close Capture, else exit).
        if (VyroDevice.isTv) {
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _handleTvBack();
            },
            child: scaffold,
          );
        }
        return PopScope(
          canPop: !_captureOpen,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _captureOpen) _closeCapture();
          },
          child: scaffold,
        );
      },
    );
  }
}
