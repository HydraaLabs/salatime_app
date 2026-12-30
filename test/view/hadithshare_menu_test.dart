import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:salatime/controller/category_controller.dart';
import 'package:salatime/controller/home_layout_controller.dart';
import 'package:salatime/view/screens/category/category_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/link.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

class _Launcher extends UrlLauncherPlatform {
  final urls = <String>[];
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    expect(options.mode, PreferredLaunchMode.externalApplication);
    urls.add(url);
    return true;
  }
}

void main() {
  const stores = {
    TargetPlatform.android:
        'https://play.google.com/store/apps/details?id=com.hadithshare.app',
    TargetPlatform.iOS: 'https://apps.apple.com/app/id6845103546',
  };

  for (final platform in stores.keys) {
    for (final grid in [false, true]) {
      testWidgets('menu opens HadithShare in the store: ${platform.name}, '
          '${grid ? 'grid' : 'list'}', (tester) async {
        SharedPreferences.setMockInitialValues({});
        final launcher = _Launcher();
        UrlLauncherPlatform.instance = launcher;
        addTearDown(Get.reset);
        Get.put(
          HomeLayoutController(
            sharedPreferences: await SharedPreferences.getInstance(),
          ),
        );
        await tester.pumpWidget(
          GetMaterialApp(home: CategoryScreen(appBackButton: false)),
        );
        Get.find<CategoryListController>().isCategoryChange.value = grid;
        await tester.pumpAndSettle();

        final item = find.text('HadithShare');
        expect(item, findsOneWidget);
        await tester.ensureVisible(item);
        await tester.pumpAndSettle();
        await tester.tap(item);
        await tester.pump();
        expect(launcher.urls, [stores[platform]]);
        expect(tester.takeException(), isNull);
      }, variant: TargetPlatformVariant.only(platform));
    }
  }
}
