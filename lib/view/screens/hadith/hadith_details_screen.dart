import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:salatime/data/hadith_library.dart';
import 'package:salatime/util/styles.dart';
import 'package:salatime/view/base/custom_app_bar.dart';
import 'package:salatime/view/screens/hadith/hadith_home_screen.dart';
import 'package:salatime/view/screens/hadith/widget/hadith_card.dart';
import 'package:salatime/view/screens/hadith/widget/hadith_library_builder.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// One hadith: its card, text, translation, source, explanation and lessons,
/// in the order used by hadithshare.com.
class HadithDetailsScreen extends StatefulWidget {
  const HadithDetailsScreen({super.key, required this.appBackButton});

  final bool appBackButton;

  @override
  State<HadithDetailsScreen> createState() => _HadithDetailsScreenState();
}

class _HadithDetailsScreenState extends State<HadithDetailsScreen> {
  // Read once: another route may own Get.arguments when this one rebuilds.
  final _hadithId = Get.arguments as int;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: CustomAppBar(
      title: 'hadith'.tr,
      isBackButtonExist: widget.appBackButton,
    ),
    body: HadithLibraryBuilder(
      builder: (context, library) {
        final hadith = library.byId(_hadithId);
        return hadith == null
            ? const SizedBox()
            : _HadithDetails(library: library, hadith: hadith);
      },
    ),
  );
}

class _HadithDetails extends StatefulWidget {
  const _HadithDetails({required this.library, required this.hadith});

  final HadithLibrary library;
  final Hadith hadith;

  @override
  State<_HadithDetails> createState() => _HadithDetailsState();
}

class _HadithDetailsState extends State<_HadithDetails> {
  final _cardKey = GlobalKey();
  HadithDetails? _text;
  HadithDetails? _arabic;
  bool _showArabic = false;
  bool _sharing = false;

  HadithLibrary get library => widget.library;
  Hadith get hadith => widget.hadith;
  String get language => library.language;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final loaded = await Future.wait([
      library.details(hadith),
      library.details(hadith, language: 'ar'),
    ]);
    if (!mounted) return;
    setState(() {
      _text = loaded[0];
      _arabic = loaded[1];
    });
  }

  Future<void> _share(BuildContext buttonContext) async {
    if (_sharing) return;
    final box = buttonContext.findRenderObject() as RenderBox?;
    // iPad opens the share sheet from this rectangle.
    final origin = box != null && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : const Rect.fromLTWH(0, 0, 1, 1);
    setState(() => _sharing = true);
    try {
      final boundary =
          _cardKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final picture = await boundary.toImage(pixelRatio: 3);
      final ByteData? bytes;
      try {
        bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        picture.dispose();
      }
      if (bytes == null) throw StateError('Hadith card capture failed');
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(bytes.buffer.asUint8List(), mimeType: 'image/png'),
          ],
          fileNameOverrides: ['hadith-${hadith.id}.png'],
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      _notify('prayer_share_error'.tr);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final style = hadithTextStyle(language);
    final category = hadith.categoryIds.isEmpty
        ? null
        : library.category(hadith.categoryIds.first);
    final related = library.related(hadith);
    final text = _text;
    final arabic = _arabic;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (category != null)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final (index, parent)
                    in library.pathTo(category).indexed) ...[
                  if (index > 0)
                    Text('›', style: TextStyle(color: theme.hintColor)),
                  InkWell(
                    onTap: () => openHadithCategory(parent),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Text(
                        parent.title,
                        style: style.copyWith(
                          fontSize: 12,
                          color: theme.hintColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          const SizedBox(height: 8),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: RepaintBoundary(
                key: _cardKey,
                child: HadithCard(
                  hadith: hadith,
                  language: language,
                  category: category?.title,
                  arabic: _showArabic ? arabic?.full : null,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (language != 'ar')
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _showArabic,
              onChanged: arabic == null
                  ? null
                  : (value) => setState(() => _showArabic = value),
              title: Text('hadith_show_arabic'.tr, style: robotoRegular),
            ),
          Wrap(
            spacing: 8,
            children: [
              Builder(
                builder: (buttonContext) => FilledButton.icon(
                  onPressed: _sharing ? null : () => _share(buttonContext),
                  icon: const Icon(Icons.share_outlined),
                  label: Text('hadith_share_image'.tr),
                ),
              ),
              if (text != null)
                OutlinedButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: _plainText(text)),
                    );
                    _notify('hadith_copied'.tr);
                  },
                  icon: const Icon(Icons.copy_outlined),
                  label: Text('copy'.tr),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            hadith.title,
            textDirection: hadithTextDirection(language),
            style: style.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (hadith.gradeLabel.isNotEmpty)
                _chip(
                  '${'hadith_grade'.tr} : ${hadith.gradeLabel}',
                  switch (hadith.grade) {
                    HadithGrade.sahih =>
                      dark ? const Color(0xFF5FD39B) : const Color(0xFF1F8A5B),
                    HadithGrade.hasan =>
                      dark ? const Color(0xFFE6B54A) : const Color(0xFFB07A12),
                    HadithGrade.other => theme.hintColor,
                  },
                ),
              if (hadith.attribution.isNotEmpty)
                _chip(hadith.attribution, theme.hintColor),
            ],
          ),
          const SizedBox(height: 16),
          if (text == null || arabic == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            ..._sections(context, text, arabic),
          if (related.isNotEmpty) ...[
            _heading('hadith_same_category'.tr),
            for (final other in related)
              HadithListItem(
                hadith: other,
                library: library,
                // Replaces this hadith, so that Back returns to the list.
                onTap: () => Get.off(
                  () => const HadithDetailsScreen(appBackButton: true),
                  routeName: '/hadithDetails',
                  arguments: other.id,
                  preventDuplicates: false,
                ),
              ),
          ],
        ],
      ),
    );
  }

  List<Widget> _sections(
    BuildContext context,
    HadithDetails text,
    HadithDetails arabic,
  ) {
    final theme = Theme.of(context);
    final style = hadithTextStyle(language).copyWith(fontSize: 16);
    final direction = hadithTextDirection(language);
    final uri = hadith.sourceUri(language);
    final reference = hadith.hadeethEncId != 0
        ? '#${hadith.hadeethEncId}'
        : hadith.sourceLabel;
    // The translated vocabulary is rarely filled in; the Arabic one helps then.
    final vocabulary = text.vocabulary.isNotEmpty
        ? text.vocabulary
        : arabic.vocabulary;

    return [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: theme.cardColor,
          border: Border.all(color: theme.dividerColor),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SelectableText(
              arabic.full,
              textDirection: TextDirection.rtl,
              style: hadithTextStyle('ar').copyWith(fontSize: 22),
            ),
            if (language != 'ar') ...[
              const Divider(height: 32),
              Text(
                'hadith_translation'.tr,
                style: robotoBold.copyWith(
                  fontSize: 12,
                  color: theme.hintColor,
                ),
              ),
              const SizedBox(height: 8),
              SelectableText(text.full, textDirection: direction, style: style),
              if (hadith.aiTranslated) _aiNote(context),
            ],
          ],
        ),
      ),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.colorScheme.primary.withValues(alpha: .08),
          border: Border.all(
            color: theme.colorScheme.primary.withValues(alpha: .35),
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'hadith_source'.tr,
                    style: robotoBold.copyWith(
                      fontSize: 12,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    [
                      hadith.sourceName,
                      reference,
                    ].where((part) => part.isNotEmpty).join(' · '),
                    style: robotoRegular,
                  ),
                ],
              ),
            ),
            if (uri != null)
              TextButton(
                onPressed: () async {
                  try {
                    if (await launchUrl(
                      uri,
                      mode: LaunchMode.externalApplication,
                    )) {
                      return;
                    }
                  } catch (_) {
                    // Reported below, like a browser that refused the link.
                  }
                  _notify('please_try_again'.tr);
                },
                child: Text('hadith_view_source'.tr),
              ),
          ],
        ),
      ),
      if (text.explanation.isNotEmpty) ...[
        _heading('hadith_explanation'.tr),
        SelectableText(
          text.explanation,
          textDirection: direction,
          style: style,
        ),
        if (hadith.aiTranslated) _aiNote(context),
      ],
      if (text.lessons.isNotEmpty) ...[
        _heading('hadith_lessons'.tr),
        for (final lesson in text.lessons)
          Directionality(
            textDirection: direction,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(top: 9, end: 10),
                    child: Icon(
                      Icons.circle,
                      size: 7,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  Expanded(child: Text(lesson, style: style)),
                ],
              ),
            ),
          ),
      ],
      if (vocabulary.isNotEmpty) ...[
        _heading('hadith_vocabulary'.tr),
        for (final entry in vocabulary)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${entry.word} : ',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: entry.meaning),
                ],
              ),
              textDirection: identical(vocabulary, arabic.vocabulary)
                  ? TextDirection.rtl
                  : direction,
              style: identical(vocabulary, arabic.vocabulary)
                  ? hadithTextStyle('ar').copyWith(fontSize: 18)
                  : style,
            ),
          ),
      ],
      if (arabic.references.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            title: Text(
              'hadith_references'.tr,
              style: robotoBold.copyWith(fontSize: 17),
            ),
            children: [
              SizedBox(
                width: double.infinity,
                child: Text(
                  arabic.references,
                  textDirection: TextDirection.rtl,
                  style: hadithTextStyle('ar').copyWith(fontSize: 15),
                ),
              ),
            ],
          ),
        ),
    ];
  }

  String _plainText(HadithDetails text) => [
    if (_arabic != null && language != 'ar') _arabic!.full,
    text.full,
    [
      hadith.attribution,
      hadith.gradeLabel,
    ].where((part) => part.isNotEmpty).join(' · '),
    if (text.explanation.isNotEmpty)
      '${'hadith_explanation'.tr}\n${text.explanation}',
    '${'hadith_source'.tr} : ${hadith.sourceUri(language) ?? '${hadith.sourceName} · ${hadith.sourceLabel}'}',
  ].join('\n\n');

  Widget _aiNote(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      'hadith_ai_note'.tr,
      style: robotoRegular.copyWith(
        fontSize: 12,
        color: Theme.of(context).hintColor,
      ),
    ),
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 28, bottom: 12),
    child: Text(text, style: robotoBold.copyWith(fontSize: 17)),
  );

  Widget _chip(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(text, style: robotoMedium.copyWith(fontSize: 13, color: color)),
  );
}
