import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:salatime/data/hadith_library.dart';
import 'package:salatime/helper/route_helper.dart';
import 'package:salatime/util/styles.dart';
import 'package:salatime/view/base/custom_app_bar.dart';
import 'package:salatime/view/screens/hadith/widget/hadith_card.dart';
import 'package:salatime/view/screens/hadith/widget/hadith_library_builder.dart';

/// Hadith of the day, categories and search, laid out like hadithshare.com.
class HadithHomeScreen extends StatelessWidget {
  const HadithHomeScreen({super.key, required this.appBackButton});

  final bool appBackButton;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: CustomAppBar(title: 'hadith'.tr, isBackButtonExist: appBackButton),
    body: HadithLibraryBuilder(
      builder: (context, library) => _HadithHome(library: library),
    ),
  );
}

void openHadith(Hadith hadith) =>
    Get.toNamed(RouteHelper.hadithDetails, arguments: hadith.id);

void openHadithCategory(HadithCategory category) => Get.toNamed(
  RouteHelper.hadithChapters,
  arguments: category.id,
  preventDuplicates: false,
);

class _HadithHome extends StatefulWidget {
  const _HadithHome({required this.library});

  final HadithLibrary library;

  @override
  State<_HadithHome> createState() => _HadithHomeState();
}

class _HadithHomeState extends State<_HadithHome> {
  final _query = TextEditingController();
  Timer? _debounce;
  List<Hadith>? _results;
  Hadith? _daily;

  HadithLibrary get library => widget.library;

  @override
  void initState() {
    super.initState();
    HadithLibrary.daily(DateTime.now(), library.language).then((daily) {
      if (mounted) setState(() => _daily = library.byId(daily.id));
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onQuery(String value) {
    _debounce?.cancel();
    if (value.trim().isEmpty) {
      setState(() => _results = null);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final results = await library.search(value);
      // A slower, older search must not replace the current one.
      if (mounted && _query.text == value) setState(() => _results = results);
    });
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          sliver: SliverToBoxAdapter(child: _searchField(context)),
        ),
        if (results == null)
          ..._browse(context)
        else ...[
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverToBoxAdapter(
              child: Text(
                results.isEmpty
                    ? 'hadith_no_result'.tr
                    : '${results.length} ${'hadiths'.tr}',
                style: robotoMedium,
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.builder(
              itemCount: results.length,
              itemBuilder: (context, index) => HadithListItem(
                hadith: results[index],
                library: library,
                onTap: () => openHadith(results[index]),
              ),
            ),
          ),
        ],
        const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
      ],
    );
  }

  Widget _searchField(BuildContext context) => TextField(
    controller: _query,
    onChanged: _onQuery,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: 'hadith_search_hint'.tr,
      prefixIcon: const Icon(Icons.search),
      suffixIcon: _results == null
          ? null
          : IconButton(
              tooltip: 'close'.tr,
              icon: const Icon(Icons.close),
              onPressed: () {
                _query.clear();
                _onQuery('');
              },
            ),
      filled: true,
      fillColor: Theme.of(context).cardColor,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Theme.of(context).dividerColor),
      ),
    ),
  );

  List<Widget> _browse(BuildContext context) {
    final daily = _daily;
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (Get.locale?.languageCode == 'ms')
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    'hadith_language_note'.tr,
                    style: robotoRegular.copyWith(
                      color: Theme.of(context).hintColor,
                    ),
                  ),
                ),
              _heading('hadith_of_the_day_title'.tr),
              const SizedBox(height: 12),
              if (daily != null)
                HadithListItem(
                  hadith: daily,
                  library: library,
                  onTap: () => openHadith(daily),
                ),
              Center(
                child: OutlinedButton.icon(
                  onPressed: () => openHadith(library.random()),
                  icon: const Icon(Icons.shuffle),
                  label: Text('hadith_random'.tr),
                ),
              ),
              const SizedBox(height: 24),
              _heading('hadith_categories'.tr),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverToBoxAdapter(child: _CategoryGrid(library: library)),
      ),
    ];
  }

  Widget _heading(String text) =>
      Text(text, style: robotoBold.copyWith(fontSize: 19));
}

class _CategoryGrid extends StatelessWidget {
  const _CategoryGrid({required this.library});

  final HadithLibrary library;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 600 ? 3 : 2;
      final width = (constraints.maxWidth - 12 * (columns - 1)) / columns;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final category in library.topCategories)
            SizedBox(width: width, child: _box(context, category)),
        ],
      );
    },
  );

  Widget _box(BuildContext context, HadithCategory category) {
    final theme = Theme.of(context);
    return Material(
      color: theme.cardColor,
      elevation: 1,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openHadithCategory(category),
        child: Container(
          constraints: const BoxConstraints(minHeight: 104),
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: theme.colorScheme.primary, width: 4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                category.title,
                style: hadithTextStyle(
                  library.language,
                ).copyWith(fontSize: 15, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 6),
              Text(
                '${category.count} ${'hadiths'.tr}',
                style: robotoRegular.copyWith(
                  fontSize: 12,
                  color: theme.hintColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
