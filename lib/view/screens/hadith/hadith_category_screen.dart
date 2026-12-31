import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:salatime/data/hadith_library.dart';
import 'package:salatime/util/styles.dart';
import 'package:salatime/view/base/custom_app_bar.dart';
import 'package:salatime/view/screens/hadith/hadith_home_screen.dart';
import 'package:salatime/view/screens/hadith/widget/hadith_card.dart';
import 'package:salatime/view/screens/hadith/widget/hadith_library_builder.dart';

/// The hadiths of one category, with the narrower categories it holds.
class HadithCategoryScreen extends StatefulWidget {
  const HadithCategoryScreen({super.key, required this.appBackButton});

  final bool appBackButton;

  @override
  State<HadithCategoryScreen> createState() => _HadithCategoryScreenState();
}

class _HadithCategoryScreenState extends State<HadithCategoryScreen> {
  // Read once: another route may own Get.arguments when this one rebuilds.
  final _categoryId = Get.arguments as int;
  List<Hadith>? _hadiths;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: CustomAppBar(
      title: 'hadith'.tr,
      isBackButtonExist: widget.appBackButton,
    ),
    body: HadithLibraryBuilder(
      builder: (context, library) {
        final category = library.category(_categoryId);
        if (category == null) return const SizedBox();
        final hadiths = _hadiths ??= library.inCategory(category);
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          itemCount: hadiths.length + 1,
          itemBuilder: (context, index) => index == 0
              ? _header(context, library, category)
              : HadithListItem(
                  hadith: hadiths[index - 1],
                  library: library,
                  onTap: () => openHadith(hadiths[index - 1]),
                ),
        );
      },
    ),
  );

  Widget _header(
    BuildContext context,
    HadithLibrary library,
    HadithCategory category,
  ) {
    final theme = Theme.of(context);
    final style = hadithTextStyle(library.language);
    final parents = library.pathTo(category)..removeLast();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (parents.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                parents.map((parent) => parent.title).join('  ›  '),
                style: style.copyWith(fontSize: 12, color: theme.hintColor),
              ),
            ),
          Text(
            category.title,
            style: style.copyWith(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            '${category.count} ${'hadiths'.tr}',
            style: robotoRegular.copyWith(color: theme.hintColor),
          ),
          if (category.children.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final child in library.childrenOf(category))
                    ActionChip(
                      label: Text('${child.title} (${child.count})'),
                      onPressed: () => openHadithCategory(child),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
