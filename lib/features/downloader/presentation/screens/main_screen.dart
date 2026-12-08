import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/services/app_update_service.dart';
import '../../../../core/services/native_platform_service.dart';
import '../../../../core/services/settings_service.dart';
import '../../../../core/services/share_intent_service.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_dimensions.dart';
import '../../../../shared/navigation/vyro_bottom_navigation.dart';
import '../../../../shared/navigation/vyro_desktop_navigation.dart';
import '../../../../shared/widgets/vyro_logo.dart';
import '../../../../shared/widgets/vyro_update_dialog.dart';
import '../../../music_player/presentation/bloc/music_player_cubit.dart';
import '../../../music_player/presentation/screens/music_tab.dart';
import '../../../music_player/presentation/screens/vyro_now_playing_screen.dart';
import '../../../music_player/presentation/widgets/vyro_mini_player.dart';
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

  const MainScreen({
    super.key,
    required this.onThemeModeChanged,
  });

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  int _currentIndex = 0;
  final GlobalKey<HomeTabState> _homeTabKey = GlobalKey<HomeTabState>();
  late ThemeMode _selectedThemeMode;
  Timer? _startupUpdateTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _selectedThemeMode = SettingsService.instance.getThemeMode();

    ShareIntentService.instance.initialize(
      onUrlReceived: _openIncomingUrlInHome,
    );

    NativePlatformService.instance.setOpenMainUrlHandler(_openIncomingUrlInHome);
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
    setState(() {
      _currentIndex = 0;
    });
    _homeTabKey.currentState?.handleIncomingUrl(url);
  }

  void _handleQuickAction(String action) {
    if (!mounted) return;
    setState(() {
      _currentIndex = 0;
    });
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
    ShareIntentService.instance.dispose();
    super.dispose();
  }

  void _onTabSelected(int index) {
    setState(() {
      _currentIndex = index;
    });
    if (index == 1) {
      final playerCubit = context.read<MusicPlayerCubit>();
      playerCubit.prewarmConnections();
      playerCubit.loadDiscoveryFeed();
    } else if (index == 3) {
      _refreshMusicLibrary();
    }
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

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return BlocBuilder<DownloadBloc, DownloadState>(
      builder: (context, state) {
        final activeCount = state.activeTasks.length;

        final screens = [
          HomeTab(
            key: _homeTabKey,
            onNavigateToQueue: () => _onTabSelected(2),
            onOpenSettings: _openSettingsScreen,
          ),
          MusicTab(
            onGoToDownloads: () => _onTabSelected(2),
            onGoToLibrary: () => _onTabSelected(3),
            onListenMusic: () {
              _onTabSelected(0);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                _homeTabKey.currentState?.openMusicRecognition();
              });
            },
          ),
          DownloadsTab(
            onPlayAudioInPlayer: () => VyroNowPlayingScreen.open(context),
            onGoToLibrary: () => _onTabSelected(3),
          ),
          LibraryTab(
            onPlayAudioInPlayer: () => VyroNowPlayingScreen.open(context),
          ),
        ];

        final isDesktop =
            MediaQuery.sizeOf(context).width >= kVyroDesktopBreakpoint;

        if (isDesktop) {
          return Scaffold(
            body: Row(
              children: [
                VyroDesktopSidebar(
                  currentIndex: _currentIndex,
                  activeDownloadsCount: activeCount,
                  onDestinationSelected: _onTabSelected,
                  onOpenSettings: _openSettingsScreen,
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1120),
                      child: IndexedStack(
                        index: _currentIndex,
                        children: screens,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            bottomNavigationBar: VyroDesktopPlayerBar(
              onOpenFullPlayer: () => VyroNowPlayingScreen.open(context),
              onOpenEqualizer: () =>
                  VyroNowPlayingScreen.openEqualizerSheet(context),
              onOpenQueue: () => VyroNowPlayingScreen.openQueueSheet(
                context,
                tokens,
                context.read<MusicPlayerCubit>().state,
              ),
            ),
          );
        }

        return Scaffold(
          appBar: AppBar(
            titleSpacing: VyroDimensions.space5,
            title: const VyroLogo(size: 26, showWordmark: true),
            actions: [
              IconButton(
                icon: Icon(
                  Icons.settings_outlined,
                  color: tokens.textSecondary,
                  size: 21,
                ),
                tooltip: 'Ajustes',
                onPressed: _openSettingsScreen,
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: IndexedStack(
            index: _currentIndex,
            children: screens,
          ),
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              VyroMiniPlayer(
                onOpenFullPlayer: () => VyroNowPlayingScreen.open(context),
              ),
              VyroBottomNavigation(
                currentIndex: _currentIndex,
                onDestinationSelected: _onTabSelected,
                activeDownloadsCount: activeCount,
              ),
            ],
          ),
        );
      },
    );
  }
}
