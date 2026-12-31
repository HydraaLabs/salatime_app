import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:salatime/data/hadith_library.dart';
import 'package:salatime/util/images.dart';

/// The look of a card, taken from the ones published on hadithshare.com.
class _CardStyle {
  const _CardStyle({
    required this.background,
    required this.pill,
    required this.accent,
    this.ink = const Color(0xFF14171F),
    this.frame,
    this.footer,
  });

  final List<Color> background;
  final Color pill;
  final Color accent;
  final Color ink;
  final Color? frame;

  /// Set when the card ends with a colored band instead of plain text.
  final Color? footer;
}

const _styles = [
  _CardStyle(
    background: [Color(0xFFFFFDF8), Color(0xFFF7EFDF)],
    pill: Color(0xFF9A4226),
    accent: Color(0xFF9A4226),
    frame: Color(0xFFCFAE74),
  ),
  _CardStyle(
    background: [Color(0xFFF4EEFD), Color(0xFFDDCDF5)],
    pill: Color(0xFF5B1A98),
    accent: Color(0xFF5B1A98),
    footer: Color(0xFF5B1A98),
  ),
  _CardStyle(
    background: [Color(0xFFFFFFFF), Color(0xFFFFFFFF)],
    pill: Color(0xFF08086F),
    accent: Color(0xFF08086F),
  ),
  _CardStyle(
    background: [Color(0xFFFFFDF7), Color(0xFFF3ECDC)],
    pill: Color(0xFF0B6B5F),
    accent: Color(0xFF0B6B5F),
  ),
  _CardStyle(
    background: [Color(0xFFE2C9A3), Color(0xFFCBAA7B)],
    pill: Color(0xFF4A3216),
    accent: Color(0xFF3A2811),
    ink: Color(0xFF241A0C),
  ),
  _CardStyle(
    background: [Color(0xFFFDF9EE), Color(0xFFFBF3DF)],
    pill: Color(0xFF124734),
    accent: Color(0xFF14284B),
    frame: Color(0xFFB08D45),
    footer: Color(0xFF124734),
  ),
  _CardStyle(
    background: [Color(0xFFFFFBE6), Color(0xFFFFF0B8)],
    pill: Color(0xFFB90E0E),
    accent: Color(0xFF7A0B0B),
    frame: Color(0xFFB90E0E),
  ),
  _CardStyle(
    background: [Color(0xFFE3ECFC), Color(0xFFD3E1FA)],
    pill: Color(0xFF11118C),
    accent: Color(0xFF11118C),
  ),
];

TextStyle hadithTextStyle(String language) => TextStyle(
  fontFamily: switch (language) {
    'ar' => 'Amiri',
    'ur' || 'fa' => 'NotoNaskhArabic',
    _ => 'Roboto',
  },
  // Amiri draws ﷺ, which Roboto lacks.
  fontFamilyFallback: const ['Amiri'],
  height: HadithLibrary.isRtl(language) ? 1.8 : 1.4,
);

TextDirection hadithTextDirection(String language) =>
    HadithLibrary.isRtl(language) ? TextDirection.rtl : TextDirection.ltr;

/// One hadith drawn as a HadithShare card. It is at least square and grows with
/// its text, unless [maxLines] shortens it for a list.
class HadithCard extends StatelessWidget {
  const HadithCard({
    super.key,
    required this.hadith,
    required this.language,
    this.category,
    this.arabic,
    this.maxLines,
    this.onTap,
  });

  final Hadith hadith;
  final String language;
  final String? category;

  /// The Arabic text, shown above the translation.
  final String? arabic;
  final int? maxLines;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = _styles[hadith.id % _styles.length];
    final textStyle = hadithTextStyle(language);
    final direction = hadithTextDirection(language);
    final intro = switch (hadith.speaker) {
      HadithSpeaker.prophet => 'hadith_intro_prophet'.tr,
      HadithSpeaker.qudsi => 'hadith_intro_qudsi'.tr,
      HadithSpeaker.other => null,
    };
    final length = hadith.text.length + (arabic?.length ?? 0);
    final fontSize = length < 110
        ? 23.0
        : length < 220
        ? 20.0
        : length < 420
        ? 17.0
        : 15.0;
    const radius = BorderRadius.all(Radius.circular(20));

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 360.0;
        return Material(
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          elevation: 2,
          shadowColor: Colors.black26,
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: style.background,
              ),
            ),
            child: InkWell(
              onTap: onTap,
              child: Container(
                constraints: BoxConstraints(minHeight: width.clamp(0, 460)),
                margin: const EdgeInsets.all(8),
                padding: const EdgeInsets.all(12),
                decoration: style.frame == null
                    ? null
                    : BoxDecoration(
                        border: Border.all(color: style.frame!, width: 1.5),
                        borderRadius: const BorderRadius.all(
                          Radius.circular(14),
                        ),
                      ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      children: [
                        if (category != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: style.pill,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              category!,
                              textAlign: TextAlign.center,
                              textDirection: direction,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: textStyle.copyWith(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        if (intro != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              intro,
                              textAlign: TextAlign.center,
                              style: textStyle.copyWith(
                                color: style.accent,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Column(
                        children: [
                          if (arabic != null) ...[
                            Text(
                              arabic!,
                              textAlign: TextAlign.center,
                              textDirection: TextDirection.rtl,
                              style: hadithTextStyle('ar').copyWith(
                                color: style.ink,
                                fontSize: fontSize + 3,
                              ),
                            ),
                            const SizedBox(height: 14),
                          ],
                          Text(
                            hadith.text,
                            textAlign: TextAlign.center,
                            textDirection: direction,
                            maxLines: maxLines,
                            overflow: maxLines == null
                                ? null
                                : TextOverflow.ellipsis,
                            style: textStyle.copyWith(
                              color: style.ink,
                              fontSize: language == 'ar'
                                  ? fontSize + 3
                                  : fontSize,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _Footer(hadith: hadith, style: style, language: language),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.hadith,
    required this.style,
    required this.language,
  });

  final Hadith hadith;
  final _CardStyle style;
  final String language;

  @override
  Widget build(BuildContext context) {
    final color = style.footer == null ? style.ink : Colors.white;
    return Container(
      padding: style.footer == null
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: style.footer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          SvgPicture.asset(
            Images.Icon_HadithShare,
            width: 16,
            height: 16,
            excludeFromSemantics: true,
          ),
          const SizedBox(width: 5),
          Text(
            'hadithshare.com',
            style: TextStyle(color: color.withValues(alpha: .7), fontSize: 10),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              [
                hadith.attribution,
                hadith.gradeLabel,
              ].where((part) => part.isNotEmpty).join('\n'),
              textAlign: TextAlign.end,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              textDirection: hadithTextDirection(language),
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A card in a list, with its title underneath as on HadithShare.
class HadithListItem extends StatelessWidget {
  const HadithListItem({
    super.key,
    required this.hadith,
    required this.library,
    required this.onTap,
  });

  final Hadith hadith;
  final HadithLibrary library;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HadithCard(
              hadith: hadith,
              language: library.language,
              category: hadith.categoryIds.isEmpty
                  ? null
                  : library.category(hadith.categoryIds.first)?.title,
              maxLines: 12,
              onTap: onTap,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
              child: Text(
                hadith.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textDirection: hadithTextDirection(library.language),
                style: hadithTextStyle(
                  library.language,
                ).copyWith(fontSize: 13, color: Theme.of(context).hintColor),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
