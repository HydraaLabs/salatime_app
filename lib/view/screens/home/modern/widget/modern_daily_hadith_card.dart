// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:salatime/data/hadith_library.dart';
import 'package:salatime/helper/route_helper.dart';
import 'package:salatime/theme/modern_light_theme.dart';
import 'package:salatime/util/dimensions.dart';
import 'package:salatime/util/images.dart';
import 'package:salatime/util/styles.dart';
import 'package:salatime/view/screens/hadith/widget/hadith_card.dart';

class ModernDailyHadithCard extends StatefulWidget {
  final DateTime Function() now;

  const ModernDailyHadithCard({super.key, this.now = DateTime.now});

  @override
  State<ModernDailyHadithCard> createState() => _ModernDailyHadithCardState();
}

class _ModernDailyHadithCardState extends State<ModernDailyHadithCard>
    with WidgetsBindingObserver {
  DailyHadith? _daily;
  String? _loaded;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  /// Loads again only when the day or the app's language has changed.
  Future<void> _refresh() async {
    final day = widget.now();
    final language = HadithLibrary.languageFor(Get.locale?.languageCode);
    final key = '$language ${day.year}-${day.month}-${day.day}';
    if (_loaded == key) return;
    _loaded = key;
    try {
      final daily = await HadithLibrary.daily(day, language);
      if (mounted && _loaded == key) setState(() => _daily = daily);
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'hadith library',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    _refresh();
    final daily = _daily;
    final language = HadithLibrary.languageFor(Get.locale?.languageCode);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: Theme.of(context).cardColor,
      borderRadius: BorderRadius.circular(Dimensions.RADIUS_EXTRA_LARGE),
      clipBehavior: Clip.antiAlias,
      elevation: isDark ? 0 : 3,
      shadowColor: Colors.black.withOpacity(0.15),
      child: InkWell(
        onTap: () => daily == null
            ? Get.toNamed(RouteHelper.hadithBookName)
            : Get.toNamed(RouteHelper.hadithDetails, arguments: daily.id),
        child: Padding(
          padding: const EdgeInsets.all(Dimensions.PADDING_SIZE_DEFAULT),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 68,
                height: 68,
                padding: const EdgeInsets.all(10),
                decoration: const BoxDecoration(
                  color: AppColorModern.tintCream,
                  shape: BoxShape.circle,
                ),
                child: Image.asset(Images.ModernIllustration_HadithOfDay),
              ),
              const SizedBox(width: Dimensions.PADDING_SIZE_DEFAULT),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'hadith_of_the_day_title'.tr,
                      style: robotoBold.copyWith(
                        fontSize: Dimensions.FONT_SIZE_LARGE,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      daily?.text ?? 'hadith_of_the_day_subtitle'.tr,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      style: hadithTextStyle(language).copyWith(
                        fontSize: Dimensions.FONT_SIZE_DEFAULT,
                        color: Theme.of(context).hintColor,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      daily?.attribution ?? '',
                      style: robotoMedium.copyWith(
                        color: AppColorModern.emerald,
                        fontSize: Dimensions.FONT_SIZE_EXTRA_SMALL,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Padding(
                padding: EdgeInsets.only(top: 20),
                child: Icon(
                  Icons.chevron_right_rounded,
                  color: AppColorModern.emerald,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
