import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:media_kit/media_kit.dart';
import 'shared/widgets/vyro_tv_focus_layer.dart';
import 'shared/navigation/vyro_tv_exit_dialog.dart';
import 'shared/navigation/vyro_tv_keep_awake.dart';
import 'core/services/background_service.dart';
import 'core/services/native_platform_service.dart';
import 'core/services/notification_service.dart';
import 'core/services/settings_service.dart';
import 'core/theme/vyro_colors.dart';
import 'core/platform/vyro_device.dart';
import 'core/theme/vyro_theme.dart';
import 'features/downloader/presentation/bloc/download_bloc.dart';
import 'shared/navigation/vyro_tv_navigation.dart';
import 'features/downloader/presentation/screens/main_screen.dart';
import 'features/onboarding/presentation/onboarding_screen.dart';
import 'features/music_player/presentation/bloc/music_player_cubit.dart';
import 'features/music_recognition/presentation/bloc/music_recognition_cubit.dart';
import 'features/share_modal/presentation/screens/share_modal_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) {
    try {
      MediaKit.ensureInitialized();
    } catch (_) {}
  }
  await SettingsService.instance.initialize();
  // Decide fresh install vs. upgrade before other services write prefs.
  final showOnboarding = await SettingsService.instance
      .resolveOnboardingNeeded();
  await NotificationService.instance.initialize();
  BackgroundService.instance.initialize();

  await VyroDevice.initialize();
  if (VyroDevice.isTv) {
    VyroDevice.tvMargin = SettingsService.instance.getTvMargin();
    // TV boxes have little RAM: Flutter's default image cache (100 MiB of
    // decoded bitmaps, 1000 images) is too generous there.
    PaintingBinding.instance.imageCache
      ..maximumSizeBytes = 40 << 20
      ..maximumSize = 120;
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  } else if (Platform.isAndroid || Platform.isIOS) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  }

  final initialMode = SettingsService.instance.getThemeMode();
  runApp(
    VyroApp(initialThemeMode: initialMode, showOnboarding: showOnboarding),
  );
}

/// Separate lightweight entrypoint launched directly by `ShareModalActivity`
/// so shared links from YouTube open an instant bottom sheet without spawning the full app.
@pragma('vm:entry-point')
void shareModalMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SettingsService.instance.initialize();
  await NotificationService.instance.initialize();
  BackgroundService.instance.initialize();

  final initialMode = SettingsService.instance.getThemeMode();
  runApp(ShareModalApp(initialThemeMode: initialMode));
}

class VyroApp extends StatefulWidget {
  final ThemeMode initialThemeMode;

  /// First-run welcome flow, shown before [MainScreen] (never inside it).
  final bool showOnboarding;

  const VyroApp({
    super.key,
    this.initialThemeMode = ThemeMode.dark,
    this.showOnboarding = false,
  });

  @override
  State<VyroApp> createState() => _VyroAppState();
}

class _VyroAppState extends State<VyroApp> {
  late ThemeMode _themeMode;
  late bool _amoledDark;
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  bool? _closeGuardOn;

  @override
  void initState() {
    super.initState();
    _themeMode = widget.initialThemeMode;
    _readAppearancePreferences();
    SettingsService.instance.changesNotifier.addListener(_onSettingsChanged);
    _syncCloseGuard();
  }

  /// Windows: ask "¿Cerrar VYRO?" before the window closes (setting, default on).
  void _syncCloseGuard() {
    if (!Platform.isWindows) return;
    final on = SettingsService.instance.getConfirmClose();
    if (_closeGuardOn == on) return;
    _closeGuardOn = on;
    NativePlatformService.instance.setCloseGuard(
      enabled: on,
      handler: _confirmWindowClose,
    );
  }

  Future<bool> _confirmWindowClose() async {
    final context = _navigatorKey.currentContext;
    if (context == null || !context.mounted) return true;
    final playing = context.read<MusicPlayerCubit>().state.isPlaying;
    final downloads = context
        .read<DownloadBloc>()
        .state
        .tasks
        .where((t) => t.isActive)
        .length;
    final choice = await showVyroCloseDialog(
      context,
      playing: playing,
      activeDownloads: downloads,
    );
    if (choice.close && choice.dontAskAgain) {
      await SettingsService.instance.setConfirmClose(false);
    }
    return choice.close;
  }

  void _readAppearancePreferences() {
    _amoledDark = SettingsService.instance.getAmoledDark();
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    final nextMode = SettingsService.instance.getThemeMode();
    setState(() {
      _themeMode = nextMode;
      _readAppearancePreferences();
    });
    _syncCloseGuard();
  }

  @override
  void dispose() {
    SettingsService.instance.changesNotifier.removeListener(_onSettingsChanged);
    super.dispose();
  }

  void _updateThemeMode(ThemeMode newMode) {
    SettingsService.instance.setThemeMode(newMode);
    setState(() {
      _themeMode = newMode;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isSystemDark =
        MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final isEffectiveDark =
        _themeMode == ThemeMode.dark ||
        (_themeMode == ThemeMode.system && isSystemDark);

    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isEffectiveDark
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarColor: isEffectiveDark
            ? (_amoledDark ? VyroColors.amoledSurface : VyroColors.obsidian)
            : VyroColors.lightSurface,
        systemNavigationBarIconBrightness: isEffectiveDark
            ? Brightness.light
            : Brightness.dark,
      ),
    );

    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => DownloadBloc()),
        BlocProvider(create: (_) => MusicRecognitionCubit()),
        BlocProvider(create: (_) => MusicPlayerCubit()),
      ],
      child: MaterialApp(
        navigatorKey: _navigatorKey,
        title: 'VYRO',
        debugShowCheckedModeBanner: false,
        theme: VyroTheme.buildLight(),
        darkTheme: VyroTheme.buildDark(amoled: _amoledDark),
        themeMode: _themeMode,
        builder: (context, child) {
          Widget content = VyroDevice.isTv && child != null
              ? VyroTvFocusLayer(
                  child: VyroTvKeepAwake(child: VyroMediaKeys(child: child)),
                )
              : child ?? const SizedBox.shrink();
          // Motion is always on; it only drops when the system asks for it
          // (Android "Remove animations", Windows "Show animations" off).
          if (MediaQuery.disableAnimationsOf(context)) {
            final theme = Theme.of(context);
            final tokens = VyroThemeTokens.of(context);
            content = Theme(
              data: theme.copyWith(
                extensions: [tokens.copyWith(reduceAnimations: true)],
              ),
              child: content,
            );
          }
          return content;
        },
        home: VyroOnboardingGate(
          show: widget.showOnboarding,
          child: MainScreen(onThemeModeChanged: _updateThemeMode),
        ),
      ),
    );
  }
}
