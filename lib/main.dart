import 'dart:async';
import 'package:salatime/service/account_recovery.dart';
import 'package:salatime/service/cloud/phone_cloud_backup.dart';
import 'package:salatime/service/reading/reading_progress_service.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:salatime/controller/home_layout_controller.dart';
import 'package:salatime/helper/theme_helper.dart';
import 'package:salatime/service/first_launch_setup_service.dart';
import 'package:salatime/service/analytics/app_analytics_service.dart';
import 'package:salatime/service/analytics/analytics_navigator_observer.dart';
import 'package:salatime/service/analytics/firebase_analytics_bootstrap.dart';
import 'package:salatime/util/app_constants.dart';
import 'package:salatime/util/sentry_configuration.dart';

import 'controller/internet_check_controller.dart';
import 'controller/localization_controller.dart';
import 'controller/theme_controller.dart';
import 'helper/audio_service_helper.dart';
import 'helper/get_di.dart' as di;
import 'helper/prayer_time_startup.dart';
import 'helper/route_helper.dart';
import 'util/messages.dart';
import 'view/screens/location/background_location_screen.dart';
import 'view/base/app_system_ui.dart';

final _sentryConfiguration = AppSentryConfiguration.fromEnvironment();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  if (!_sentryConfiguration.enabled) {
    await _bootstrapApp();
    return;
  }

  await SentryFlutter.init((options) {
    options.dsn = const String.fromEnvironment(
      'SALATIME_SENTRY_DSN',
      defaultValue:
          'https://27e1be168bc55d72f29af823f175dbc5@o4511371910184960.ingest.de.sentry.io/4512053084356688',
    );
    options.environment = _sentryConfiguration.environment;
    options.sendDefaultPii = false;
    options.attachScreenshot = false;
    options.enablePrintBreadcrumbs = false;
    options.recordHttpBreadcrumbs = false;
    options.captureFailedRequests = false;
    options.captureNativeFailedRequests = false;
    options.enableUserInteractionBreadcrumbs = false;
    options.enableUserInteractionTracing = false;
    options.tracesSampleRate = 0.05;
  }, appRunner: _bootstrapApp);
}

Future<void> _bootstrapApp() async {
  // Initialize the AudioHandler
  await AudioServiceHelper.init();
  Map<String, Map<String, String>> languages = await di.init();
  final preferences = await SharedPreferences.getInstance();
  AppAnalyticsService.instance = createFirebaseAnalyticsService(preferences);
  final initialRoute = FirstLaunchSetupService(preferences).shouldShow
      ? RouteHelper.firstLaunchSetup
      : await BackgroundLocationScreen.shouldShow()
      ? RouteHelper.backgroundLocation
      : RouteHelper.bottomNavbar;
  if (initialRoute == RouteHelper.bottomNavbar) {
    await PrayerTimeStartup.restore();
  }
  final app = MyApp(languages: languages, initialRoute: initialRoute);
  runApp(_sentryConfiguration.enabled ? SentryWidget(child: app) : app);
  // Optional Analytics initialization never delays the first prayer screen.
  unawaited(AppAnalyticsService.instance.initialize());
  // Backup failures never block offline prayer times or onboarding.
  unawaited(PhoneCloudBackup.instance.initialize().catchError((_) {}));
  unawaited(ReadingProgressService.instance.initialize().catchError((_) {}));
  // Phones still signed in to a former account, once.
  unawaited(AccountRecovery.instance.recoverSignedInPhone().catchError((_) {}));
}

class MyApp extends StatelessWidget {
  final Map<String, Map<String, String>> languages;
  final String initialRoute;
  MyApp({super.key, required this.languages, required this.initialRoute});

  final InternetController internetController = Get.find<InternetController>();
  final AnalyticsNavigatorObserver _analyticsObserver =
      AnalyticsNavigatorObserver();

  @override
  Widget build(BuildContext context) {
    return GetBuilder<ThemeController>(
      builder: (themeController) {
        return GetBuilder<LocalizationController>(
          builder: (localizeController) {
            return GetX<HomeLayoutController>(
              builder: (layoutController) {
                return GetMaterialApp(
                  title: AppConstants.APP_NAME,
                  debugShowCheckedModeBanner: false,
                  navigatorKey: Get.key,
                  theme: getAppTheme(themeController.darkTheme),
                  locale: localizeController.locale,
                  localizationsDelegates: GlobalMaterialLocalizations.delegates,
                  supportedLocales: AppConstants.languages
                      .map(
                        (language) => Locale(
                          language.languageCode!,
                          language.countryCode,
                        ),
                      )
                      .toList(),
                  initialRoute: initialRoute,
                  getPages: RouteHelper.routes,
                  navigatorObservers: [
                    _analyticsObserver,
                    if (_sentryConfiguration.enabled) SentryNavigatorObserver(),
                  ],
                  defaultTransition: Transition.topLevel,
                  translations: Messages(languages: languages),
                  fallbackLocale: Locale(
                    AppConstants.languages[0].languageCode!,
                    AppConstants.languages[0].countryCode,
                  ),
                  transitionDuration: const Duration(milliseconds: 500),
                  builder: (context, child) {
                    return AppSystemUi(child: child!);
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}
