import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:showcaseview/showcaseview.dart';
import 'package:team_sync/app_config.dart';
import 'package:team_sync/core/services/auth_service.dart';
import 'package:team_sync/core/services/locale_notifier.dart';
import 'package:team_sync/core/services/subscription_service.dart';
import 'package:team_sync/core/widgets/app_update_banner_shell.dart';
import 'package:team_sync/features/database_sharing/services/database_sharing_service.dart';
import 'package:team_sync/features/sports/services/sport_strategy.dart';
import 'package:team_sync/l10n/app_localizations.dart';
import 'package:team_sync/router.dart';

Future<void> mainCommon(
    SportStrategy strategy, FirebaseOptions Function() optionsBuilder) async {
  // Use PathUrlStrategy to remove the hash (#) from the URL
  usePathUrlStrategy();

  // Initialize as TeamSync (single-team app)
  AppConfig.initialize(strategy.appConfig);

  // Initialize SportStrategy
  SportStrategy.initialize(strategy);

  await _initializeApp(optionsBuilder);
}

void _configureGlobalErrorHandlers() {
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('FlutterError: ${details.exceptionAsString()}');
    // Once firebase_crashlytics is configured on native targets:
    // FirebaseCrashlytics.instance.recordFlutterFatalError(details);
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    debugPrint('Uncaught platform error: $error\n$stack');
    // Once firebase_crashlytics is configured on native targets:
    // FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
    return true;
  };
}

Future<void> _initializeApp(FirebaseOptions Function() optionsBuilder) async {
  WidgetsFlutterBinding.ensureInitialized();
  _configureGlobalErrorHandlers();

  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    final ImagePickerPlatform imagePickerImplementation =
        ImagePickerPlatform.instance;
    if (imagePickerImplementation is ImagePickerAndroid) {
      imagePickerImplementation.useAndroidPhotoPicker = true;
    }
  }

  if (!kIsWeb) {
    try {
      await dotenv.load();
    } catch (e) {
      debugPrint('dotenv load failed (OK if using system env vars): $e');
    }
  }

  if (Firebase.apps.isEmpty) {
    try {
      await Firebase.initializeApp(
        options: optionsBuilder(),
      );
    } on FirebaseException catch (e) {
      if (e.code == 'duplicate-app') {
        debugPrint('Firebase already initialized: $e');
      } else {
        rethrow;
      }
    }
  }

  // Enable offline persistence on platforms that support it (mobile/desktop).
  // Web does not support setPersistenceEnabled, so guard with kIsWeb.
  try {
    if (!kIsWeb) {
      FirebaseDatabase.instance.setPersistenceEnabled(true);
      // Set a reasonable cache size (10 MB) — adjust if needed.
      FirebaseDatabase.instance.setPersistenceCacheSizeBytes(10 * 1024 * 1024);
    }
  } catch (e) {
    debugPrint('Could not enable RTDB persistence: $e');
  }

  // Run independent startup tasks in parallel to reduce time to first frame.
  await Future.wait([
    SubscriptionService.instance.initialize(),
    if (kIsWeb) AuthService.instance.ensureAnonymousSignIn(),
  ]);

  // Register user in lookup table in the background so it does not block first frame.
  if (!kIsWeb) {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser != null && currentUser.email != null) {
      unawaited(
        DatabaseSharingService.instance
            .registerUserInLookup()
            .catchError((Object e) {
          debugPrint('Failed to register user in lookup: $e');
        }),
      );
    }
  }

  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ThemeNotifier()),
      ChangeNotifierProvider(create: (_) => LocaleNotifier()),
    ],
    child: const MyApp(),
  ));
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer2<ThemeNotifier, LocaleNotifier>(
      builder: (context, themeNotifier, localeNotifier, child) {
        final lightColorScheme = ColorScheme.fromSeed(
          seedColor: SportStrategy.current.primaryColor,
        );
        final darkColorScheme = ColorScheme.fromSeed(
          seedColor: SportStrategy.current.primaryColor,
          brightness: Brightness.dark,
        );

        return MaterialApp.router(
          title: SportStrategy.current.appTitle,
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            colorScheme: lightColorScheme,
            useMaterial3: true,
            appBarTheme: AppBarTheme(
              iconTheme: IconThemeData(color: lightColorScheme.primary),
              actionsIconTheme: IconThemeData(color: lightColorScheme.primary),
              titleTextStyle: TextStyle(
                color: lightColorScheme.primary,
                fontSize: 20,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          darkTheme: ThemeData(
            colorScheme: darkColorScheme,
            useMaterial3: true,
            appBarTheme: AppBarTheme(
              iconTheme: IconThemeData(color: darkColorScheme.primary),
              actionsIconTheme: IconThemeData(color: darkColorScheme.primary),
              titleTextStyle: TextStyle(
                color: darkColorScheme.primary,
                fontSize: 20,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          themeMode: themeNotifier.themeMode,
          locale: localeNotifier.locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
          builder: (context, child) {
            return OrientationLocker(
              child: ShowCaseWidget(
                builder: (context) => ResponsiveBreakpoints.builder(
                  child: AppUpdateBannerShell(child: child!),
                  breakpoints: const [
                    Breakpoint(start: 0, end: 450, name: MOBILE),
                    Breakpoint(start: 451, end: 800, name: TABLET),
                    Breakpoint(start: 801, end: 1920, name: DESKTOP),
                    Breakpoint(start: 1921, end: double.infinity, name: '4K'),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class ThemeNotifier extends ChangeNotifier {
  ThemeMode _themeMode = ThemeMode.system;
  bool _isAutoMode = false;
  Timer? _timer;

  ThemeMode get themeMode => _themeMode;
  bool get isAutoMode => _isAutoMode;

  ThemeNotifier() {
    unawaited(_loadPreferences());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _updateThemeForAutoMode() {
    final hour = DateTime.now().hour;
    // Switch to dark mode at 6 PM (18:00), and light mode at 6 AM (06:00)
    final newMode = (hour >= 6 && hour < 18) ? ThemeMode.light : ThemeMode.dark;
    if (_themeMode != newMode) {
      _themeMode = newMode;
      notifyListeners();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _updateThemeForAutoMode();
    _timer = Timer.periodic(
        const Duration(minutes: 1), (_) => _updateThemeForAutoMode());
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final savedIndex = prefs.getInt('themeMode');
    if (savedIndex != null &&
        savedIndex >= 0 &&
        savedIndex < ThemeMode.values.length) {
      _themeMode = ThemeMode.values[savedIndex];
    } else {
      _themeMode = ThemeMode.system;
    }
    _isAutoMode = prefs.getBool('isAutoMode') ?? false;

    if (_isAutoMode) {
      _startTimer();
    }
    notifyListeners();
  }

  Future<void> _savePreferences() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('themeMode', _themeMode.index);
    await prefs.setBool('isAutoMode', _isAutoMode);
  }

  void setThemeMode(ThemeMode mode) {
    _isAutoMode = false;
    _stopTimer();

    _themeMode = mode;
    notifyListeners();
    unawaited(_savePreferences());
  }

  void setAutoMode(bool isAuto) {
    _isAutoMode = isAuto;
    if (_isAutoMode) {
      _startTimer();
    } else {
      _stopTimer();
    }
    notifyListeners();
    unawaited(_savePreferences());
  }
}

class OrientationLocker extends StatefulWidget {
  final Widget child;
  const OrientationLocker({super.key, required this.child});

  @override
  State<OrientationLocker> createState() => _OrientationLockerState();
}

class _OrientationLockerState extends State<OrientationLocker> {
  bool? _lastIsCompact;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!kIsWeb) {
      final isCompact = MediaQuery.sizeOf(context).shortestSide < 600;
      if (_lastIsCompact == isCompact) return;
      _lastIsCompact = isCompact;

      if (isCompact) {
        unawaited(SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
        ]));
      } else {
        unawaited(SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
