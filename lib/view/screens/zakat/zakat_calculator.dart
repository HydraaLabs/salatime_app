// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:salatime/controller/quran_settings_controller.dart';
import 'package:salatime/helper/route_helper.dart';
import 'package:salatime/util/images.dart';
import 'package:salatime/view/base/custom_app_bar.dart';
import 'package:salatime/view/screens/zakat/item_field.dart';
import 'package:salatime/view/screens/zakat/result_field.dart';
import '../../../controller/zakat_calculator_controller.dart';
import '../../../util/dimensions.dart';
import '../../../util/styles.dart';

/// One screen: foldable sections with their subtotal and an (i) explanation,
/// and the net wealth, Nisab and zakat always visible at the bottom, updated
/// on every change.
class ZakatCalculator extends StatefulWidget {
  final bool appBackButton;
  const ZakatCalculator({super.key, required this.appBackButton});

  static const resultKey = Key('zakat_result');
  static const nisabKey = Key('zakat_nisab');

  @override
  State<ZakatCalculator> createState() => _ZakatCalculatorState();
}

class _ZakatCalculatorState extends State<ZakatCalculator> {
  late final SettingsController _settings;
  late final ZakatCalculatorController _calculator;
  bool _loading = true;

  static const _debtColor = Color(0xFFB12105);

  @override
  void initState() {
    super.initState();
    _settings = Get.find<SettingsController>();
    _calculator = ZakatCalculatorController(
      settings: _settings.mosqueSettingsApiData?.data,
    );
    _calculator.recalculate();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadSettings();
    });
  }

  Future<void> _loadSettings() async {
    setState(() => _loading = true);
    await _settings.fetchMosqueSettingsData();
    if (!mounted) return;
    _calculator.applySettings(_settings.mosqueSettingsApiData?.data);
    _calculator.recalculate();
    setState(() => _loading = false);
  }

  void _changed() => setState(_calculator.recalculate);

  void _priceChanged() => setState(() {
    _calculator.updateNisabFromPrices();
    _calculator.recalculate();
  });

  @override
  void dispose() {
    _calculator.onClose();
    super.dispose();
  }

  String _money(double? value) =>
      value == null ? '—' : _calculator.formatMoney(value);

  void _showInfo(String title, String text) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: robotoMedium.copyWith(
                  fontSize: Dimensions.FONT_SIZE_LARGE,
                  color: Theme.of(context).primaryColor,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                text,
                style: robotoRegular.copyWith(
                  fontSize: Dimensions.FONT_SIZE_DEFAULT,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section({
    required String title,
    required String info,
    required List<Widget> children,
    double? subtotal,
    bool isDebt = false,
    bool initiallyExpanded = false,
  }) {
    final theme = Theme.of(context);
    final accent = isDebt ? _debtColor : theme.primaryColor;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: accent.withOpacity(0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.only(left: 12, right: 8),
        title: Row(
          children: [
            Container(width: 4, height: 22, color: accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: robotoMedium.copyWith(
                  fontSize: Dimensions.FONT_SIZE_DEFAULT,
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'about_zakat'.tr,
              icon: Icon(Icons.info_outline, size: 20, color: accent),
              onPressed: () => _showInfo(title, info),
            ),
          ],
        ),
        trailing: subtotal == null
            ? null
            : Text(
                (isDebt && subtotal > 0 ? '− ' : '') + _money(subtotal),
                style: robotoMedium.copyWith(color: accent),
              ),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: children,
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    FormFieldValidator<String>? validator,
    VoidCallback? onChanged,
    String? computed,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          ItemField(
            fieldName: label,
            controllerValue: controller,
            validator: validator,
            onChanged: (_) => (onChanged ?? _changed)(),
          ),
          if (computed != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                computed,
                style: robotoRegular.copyWith(
                  fontSize: Dimensions.FONT_SIZE_SMALL,
                  color: Theme.of(context).hintColor,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _entryToggle(MetalEntry value, ValueChanged<MetalEntry> onChanged) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: SegmentedButton<MetalEntry>(
        segments: [
          ButtonSegment(
            value: MetalEntry.weight,
            label: Text('zakat_by_weight'.tr),
          ),
          ButtonSegment(
            value: MetalEntry.value,
            label: Text('zakat_by_value'.tr),
          ),
        ],
        selected: {value},
        onSelectionChanged: (selection) {
          setState(() {
            onChanged(selection.first);
            _calculator.recalculate();
          });
        },
      ),
    );
  }

  List<Widget> _sections() {
    final c = _calculator;
    final goldValue = c.goldTotal;
    final silverValue = c.silverTotal;
    String? caratValue(TextEditingController grams, int carat) {
      final value = c.goldCaratValue(grams, carat);
      return (value ?? 0) > 0 ? '= ${_money(value)}' : null;
    }

    return [
      _section(
        title: 'zakat_section_prices'.tr,
        info: '${'zakat_prices_hint'.tr}\n\n${'zakat_nisab_basis_note'.tr}',
        initiallyExpanded: true,
        children: [
          _field(
            'gold_price_per_gram'.tr,
            c.goldPricePerGram,
            validator: c.validateGoldPrice,
            onChanged: _priceChanged,
          ),
          _field(
            'silver_price_per_gram'.tr,
            c.silverPricePerGram,
            validator: c.validateSilverPrice,
            onChanged: _priceChanged,
          ),
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              'zakat_nisab_basis'.tr,
              style: robotoMedium.copyWith(
                fontSize: Dimensions.FONT_SIZE_DEFAULT,
              ),
            ),
          ),
          const SizedBox(height: 6),
          SegmentedButton<NisabBasis>(
            segments: [
              ButtonSegment(
                value: NisabBasis.silver,
                label: Text('zakat_nisab_silver'.tr),
              ),
              ButtonSegment(
                value: NisabBasis.gold,
                label: Text('zakat_nisab_gold'.tr),
              ),
            ],
            selected: {c.nisabBasis},
            onSelectionChanged: (selection) => setState(() {
              c.setNisabBasis(selection.first);
              c.recalculate();
            }),
          ),
        ],
      ),
      _section(
        title: 'my_cash'.tr,
        info: 'zakat_cash_hint'.tr,
        subtotal: c.sectionTotal(c.cashInputs),
        initiallyExpanded: true,
        children: [
          _field('cash_in_hand'.tr, c.own_cash),
          _field('cash_in_bank_accounts'.tr, c.own_bank_cash),
        ],
      ),
      _section(
        title: 'zakat_section_gold'.tr,
        info: 'zakat_gold_silver_hint'.tr,
        subtotal: goldValue,
        children: [
          _entryToggle(c.goldEntry, (value) => c.goldEntry = value),
          if (c.goldEntry == MetalEntry.weight) ...[
            _field('gold_24'.tr, c.own_gold,
                computed: caratValue(c.own_gold, 24)),
            _field('gold_22'.tr, c.own_gold_22,
                computed: caratValue(c.own_gold_22, 22)),
            _field('gold_18'.tr, c.own_gold_18,
                computed: caratValue(c.own_gold_18, 18)),
            if (goldValue == null) _warning('zakat_enter_metal_price'.tr),
          ] else
            _field('gold_value'.tr, c.own_gold_value),
        ],
      ),
      _section(
        title: 'zakat_section_silver'.tr,
        info: 'zakat_gold_silver_hint'.tr,
        subtotal: silverValue,
        children: [
          _entryToggle(c.silverEntry, (value) => c.silverEntry = value),
          if (c.silverEntry == MetalEntry.weight) ...[
            _field('silver_grams'.tr, c.own_silver),
            if (silverValue == null) _warning('zakat_enter_metal_price'.tr),
          ] else
            _field('silver_value'.tr, c.own_silver_value),
        ],
      ),
      _section(
        title: 'my_shares'.tr,
        info: '${'zakat_shares_hint'.tr}\n\n${'zakat_crypto_hint'.tr}',
        subtotal: c.sectionTotal(c.sharesInputs),
        children: [
          _field('sharesbought_exclusively_to_resell_for_capital_gain'.tr,
              c.own_shares_bought_exclusively),
          _field('shares_bought_for_any_other_reason'.tr,
              c.own_shares_bought),
          _field('cryptocurrency_value'.tr, c.own_cryptocurrency),
        ],
      ),
      _section(
        title: 'zakat_section_property'.tr,
        info: 'zakat_property_hint'.tr,
        subtotal: c.sectionTotal(c.propertyInputs),
        children: [
          _field('property_for_sale'.tr, c.own_property_for_sale),
          _field('rental_income'.tr, c.own_rental_income),
        ],
      ),
      _section(
        title: 'my_business_assets'.tr,
        info: 'zakat_business_hint'.tr,
        subtotal: c.sectionTotal(c.businessInputs),
        children: [
          _field('business_cash'.tr, c.own_business_cash),
          _field('business_stock'.tr, c.own_business_stock),
          _field('business_receivables'.tr, c.own_business_receivables),
        ],
      ),
      _section(
        title: 'zakat_section_other'.tr,
        info: '${'zakat_other_hint'.tr}\n\n${'zakat_pension_hint'.tr}',
        subtotal: c.sectionTotal(c.otherInputs),
        children: [
          _field('loan'.tr, c.own_loan),
          _field('money_expected_from_a_sale'.tr, c.own_money_expected),
          _field('amount_of_pension'.tr, c.own_pension),
        ],
      ),
      _section(
        title: 'zakat_section_debts'.tr,
        info: 'zakat_debts_hint'.tr,
        subtotal: c.sectionTotal(c.oweInputs),
        isDebt: true,
        children: [
          _field('credit_card'.tr, c.owe_credit_card),
          _field('mortgage'.tr, c.owe_mortgage),
          _field('personal_loans'.tr, c.owe_personal_loans),
          _field('utility_bills'.tr, c.owe_utility_bills),
          _field('overdraft'.tr, c.owe_overdraft),
          _field('business_liabilities'.tr, c.owe_business_libilities),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
        child: Text(
          'zakat_not_covered'.tr,
          textAlign: TextAlign.justify,
          style: robotoRegular.copyWith(
            fontSize: Dimensions.FONT_SIZE_SMALL,
            color: Theme.of(context).hintColor,
          ),
        ),
      ),
    ];
  }

  Widget _warning(String text) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Text(
        text,
        style: robotoRegular.copyWith(
          fontSize: Dimensions.FONT_SIZE_SMALL,
          color: Theme.of(context).colorScheme.error,
        ),
      ),
    ),
  );

  String _statusText() {
    switch (_calculator.status) {
      case ZakatStatus.needsNisab:
        return 'zakat_status_needs_nisab'.tr;
      case ZakatStatus.invalidInput:
        return 'zakat_status_invalid'.tr;
      case ZakatStatus.belowNisab:
        return 'zakat_status_below'.tr;
      case ZakatStatus.due:
        return 'zakat_hawl_note'.tr;
    }
  }

  Widget _summary() {
    final theme = Theme.of(context);
    final c = _calculator;
    final due = c.status == ZakatStatus.due;
    final net = c.status == ZakatStatus.invalidInput ? null : c.equalResult;
    return Material(
      elevation: 8,
      color: theme.cardColor,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(15, 10, 15, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _total('zakat_net_wealth'.tr, _money(net),
                        theme.primaryColor),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ResultField(
                      key: ZakatCalculator.nisabKey,
                      readOnly: c.hasConfiguredNisab || c.hasPriceBasedNisab,
                      labelText: [
                        'todays_nisab'.tr,
                        c.currencySymbol,
                      ].where((part) => part.isNotEmpty).join(' '),
                      controllerValue: c.totalNisab,
                      validator: c.validateTotalNisab,
                      onChanged: (_) => _changed(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                key: ZakatCalculator.resultKey,
                readOnly: true,
                keyboardType: TextInputType.none,
                controller: c.totalZakat,
                style: robotoMedium.copyWith(
                  fontSize: due ? 22 : Dimensions.FONT_SIZE_DEFAULT,
                  color: due ? theme.primaryColor : null,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  labelText: 'my_zakat_is'.tr,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: theme.primaryColor,
                      width: due ? 2 : 1,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _statusText(),
                textAlign: TextAlign.center,
                style: robotoRegular.copyWith(
                  fontSize: Dimensions.FONT_SIZE_SMALL,
                  color: c.status == ZakatStatus.invalidInput
                      ? theme.colorScheme.error
                      : theme.textTheme.bodyMedium?.color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _total(String label, String value, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: robotoRegular.copyWith(fontSize: Dimensions.FONT_SIZE_SMALL),
      ),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          value,
          style: robotoMedium.copyWith(
            fontSize: Dimensions.FONT_SIZE_LARGE,
            color: color,
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final waiting = _loading && _settings.mosqueSettingsApiData?.data == null;
    return Scaffold(
      appBar: CustomAppBar(
        title: "zakat_calculator".tr,
        isBackButtonExist: widget.appBackButton == true ? true : false,
        actions: [
          IconButton(
            onPressed: () {
              Get.toNamed(RouteHelper.zakatDetaile);
            },
            icon: SvgPicture.asset(
              Images.Icon_Details,
              color: Get.isDarkMode
                  ? Theme.of(context).textTheme.bodyMedium!.color
                  : Theme.of(context).cardColor,
              height: 28,
            ),
          ),
        ],
      ),
      bottomNavigationBar: waiting ? null : _summary(),
      body: waiting
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _calculator.zakatCalculatorformkey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(15, 8, 15, 8),
                children: [
                  if (_loading) const LinearProgressIndicator(),
                  if (!_loading &&
                      (_settings.mosqueSettingsLoadFailed ||
                          _settings.mosqueSettingsApiData?.data == null))
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            (_settings.mosqueSettingsLoadFailed
                                    ? 'please_try_again'
                                    : 'no_data_found')
                                .tr,
                          ),
                        ),
                        TextButton(
                          onPressed: _loadSettings,
                          child: Text('try_again'.tr),
                        ),
                      ],
                    ),
                  ..._sections(),
                ],
              ),
            ),
    );
  }
}
