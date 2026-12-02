// ignore_for_file: non_constant_identifier_names, prefer_null_aware_operators, strict_top_level_inference

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:salatime/data/model/response/mosque_settings_model.dart';

/// Which metal the Nisab threshold follows. Silver (595 g, 200 dirhams) gives
/// the lower threshold; gold (85 g, 20 mithqal) is preferred by many
/// contemporary scholars. Silver is the default, with the choice shown.
enum NisabBasis { silver, gold }

/// How a metal holding is entered: by weight (converted with the price per
/// gram) or directly by its value.
enum MetalEntry { weight, value }

/// Where the calculation stands, shown under the totals.
enum ZakatStatus { needsNisab, invalidInput, belowNisab, due }

/// Zakat on wealth (cash, gold, silver, trade goods, receivables, shares),
/// at 2.5 % of the net amount when it reaches the Nisab. By default it follows
/// the majority of the schools: jewellery worn regularly is not counted, debts
/// due now are deducted, receivables that will surely be repaid are counted,
/// and locked pension savings are not counted.
class ZakatCalculatorController extends GetxController {
  ZakatCalculatorController({Data? settings}) {
    applySettings(settings);
  }

  static const double goldNisabGrams = 85;
  static const double silverNisabGrams = 595;
  static const double zakatRate = 0.025;

  final zakatCalculatorformkey = GlobalKey<FormState>();

  //------------- Results ------------//
  double oweResult = 0;
  double ownResult = 0;
  double equalResult = 0;
  double total_zakat = 0;
  ZakatStatus status = ZakatStatus.needsNisab;

  final totalOwn = TextEditingController();
  final totalOwe = TextEditingController();
  final equal = TextEditingController();
  final totalNisab = TextEditingController();
  final totalZakat = TextEditingController();
  bool hasConfiguredNisab = false;
  String currencySymbol = '';
  String? _configuredNisab;

  //------------- Today's prices and Nisab ------------//
  NisabBasis nisabBasis = NisabBasis.silver;

  /// Price per gram of pure (24 carat) gold.
  final goldPricePerGram = TextEditingController();
  final silverPricePerGram = TextEditingController();

  TextEditingController get _basisPrice =>
      nisabBasis == NisabBasis.gold ? goldPricePerGram : silverPricePerGram;

  double get _basisGrams =>
      nisabBasis == NisabBasis.gold ? goldNisabGrams : silverNisabGrams;

  /// True when the Nisab is computed from the metal price the user entered,
  /// so the Nisab field is read-only.
  bool get hasPriceBasedNisab {
    final price = parseAmount(_basisPrice.text);
    return price != null && price > 0;
  }

  bool _priceNisabShown = false;

  /// Recomputes the Nisab from the selected metal's price per gram. Without a
  /// price, falls back to the configured or manually entered Nisab.
  void updateNisabFromPrices() {
    final price = parseAmount(_basisPrice.text);
    if (price != null && price > 0) {
      totalNisab.text = _formatAmount(price * _basisGrams);
    } else if (_priceNisabShown) {
      totalNisab.text = _configuredNisab ?? '';
    }
    _priceNisabShown = price != null && price > 0;
    total_zakat = 0;
    totalZakat.clear();
  }

  void setNisabBasis(NisabBasis basis) {
    if (basis == nisabBasis) return;
    nisabBasis = basis;
    updateNisabFromPrices();
  }

  static String _formatAmount(double value) =>
      ((value * 100).roundToDouble() / 100).toString();

  // Missing settings always require a real, manually entered Nisab. Never use
  // zero as a substitute, or overwrite input entered while a retry completes.
  void applySettings(Data? settings) {
    final previousNisab = totalNisab.text;
    final previousCurrency = currencySymbol;
    final wasConfigured =
        hasConfiguredNisab && totalNisab.text == _configuredNisab;
    final automatic = settings?.automaticPayerTime == true;
    final configured = automatic
        ? null
        : parseAmount(settings?.zakatNisab?.toString() ?? '');
    currencySymbol = automatic ? '' : (settings?.currencySymbol?.trim() ?? '');
    hasConfiguredNisab = false;
    if (configured != null &&
        configured > 0 &&
        (totalNisab.text.trim().isEmpty || wasConfigured)) {
      _configuredNisab = configured.toString();
      totalNisab.text = _configuredNisab!;
      hasConfiguredNisab = true;
    } else if (wasConfigured) {
      totalNisab.clear();
      _configuredNisab = null;
    }
    // A Nisab computed from today's metal price wins over a fixed setting.
    if (hasPriceBasedNisab) {
      totalNisab.text = _formatAmount(
        parseAmount(_basisPrice.text)! * _basisGrams,
      );
      _priceNisabShown = true;
    }
    if (previousNisab != totalNisab.text ||
        previousCurrency != currencySymbol) {
      total_zakat = 0;
      totalZakat.clear();
    }
  }

  static double? parseAmount(String value) {
    final amount = double.tryParse(value.trim().replaceAll(',', '.'));
    return amount != null && amount.isFinite && amount >= 0 ? amount : null;
  }

  static String? validateAmount(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    return parseAmount(value) == null ? 'enter_amount'.tr : null;
  }

  String? validateTotalNisab(String? value) {
    final amount = parseAmount(value ?? '');
    return amount == null || amount <= 0 ? 'enter_your_Current_Nisab'.tr : null;
  }

  /// A metal weight needs that metal's price per gram to be converted.
  String? validateGoldPrice(String? value) =>
      _validateMetalPrice(goldWeights, goldEntry, value);

  String? validateSilverPrice(String? value) =>
      _validateMetalPrice([own_silver], silverEntry, value);

  String? _validateMetalPrice(
    List<TextEditingController> weights,
    MetalEntry entry,
    String? price,
  ) {
    final amount = parseAmount(price ?? '');
    if ((price ?? '').trim().isNotEmpty && amount == null) {
      return 'enter_amount'.tr;
    }
    final hasWeight = entry == MetalEntry.weight &&
        weights.any((field) => (parseAmount(field.text) ?? 0) > 0);
    if (hasWeight && (amount == null || amount <= 0)) {
      return 'zakat_enter_metal_price'.tr;
    }
    return null;
  }

  //------------- What I own ------------//
  // Cash
  final own_bank_cash = TextEditingController();
  final own_cash = TextEditingController();

  // Gold: by weight in grams for each carat, or by value.
  MetalEntry goldEntry = MetalEntry.weight;
  final own_gold = TextEditingController(); // 24 carat, grams
  final own_gold_22 = TextEditingController(); // grams
  final own_gold_18 = TextEditingController(); // grams
  final own_gold_value = TextEditingController();

  // Silver: by weight in grams, or by value.
  MetalEntry silverEntry = MetalEntry.weight;
  final own_silver = TextEditingController(); // grams
  final own_silver_value = TextEditingController();

  // Shares and investments
  final own_shares_bought_exclusively = TextEditingController();
  final own_shares_bought = TextEditingController();
  final own_cryptocurrency = TextEditingController();

  // Real estate
  final own_property_for_sale = TextEditingController();
  final own_rental_income = TextEditingController();

  // Business
  final own_business_cash = TextEditingController();
  final own_business_stock = TextEditingController();
  final own_business_receivables = TextEditingController();

  // Money owed to me and other assets
  final own_loan = TextEditingController();
  final own_money_expected = TextEditingController();
  final own_pension = TextEditingController();

  //------------- What I owe (due now) ------------//
  final owe_credit_card = TextEditingController();
  final owe_mortgage = TextEditingController();
  final owe_personal_loans = TextEditingController();
  final owe_utility_bills = TextEditingController();
  final owe_overdraft = TextEditingController();
  final owe_business_libilities = TextEditingController();

  List<TextEditingController> get goldWeights =>
      [own_gold, own_gold_22, own_gold_18];

  List<TextEditingController> get cashInputs => [own_cash, own_bank_cash];
  List<TextEditingController> get sharesInputs => [
    own_shares_bought_exclusively,
    own_shares_bought,
    own_cryptocurrency,
  ];
  List<TextEditingController> get propertyInputs =>
      [own_property_for_sale, own_rental_income];
  List<TextEditingController> get businessInputs => [
    own_business_cash,
    own_business_stock,
    own_business_receivables,
  ];
  List<TextEditingController> get otherInputs =>
      [own_loan, own_money_expected, own_pension];

  /// Amounts entered directly in currency. Gold and silver are added through
  /// [goldTotal] and [silverTotal].
  List<TextEditingController> get ownInputs => [
    ...cashInputs,
    ...sharesInputs,
    ...propertyInputs,
    ...businessInputs,
    ...otherInputs,
  ];

  List<TextEditingController> get oweInputs => [
    owe_credit_card,
    owe_mortgage,
    owe_personal_loans,
    owe_utility_bills,
    owe_overdraft,
    owe_business_libilities,
  ];

  List<TextEditingController> get allInputs => [
    ...ownInputs,
    ...goldWeights,
    own_gold_value,
    own_silver,
    own_silver_value,
    goldPricePerGram,
    silverPricePerGram,
    ...oweInputs,
  ];

  double? _sum(List<TextEditingController> fields) {
    var sum = 0.0;
    for (final field in fields) {
      final amount = field.text.trim().isEmpty ? 0.0 : parseAmount(field.text);
      if (amount == null) return null;
      sum += amount;
    }
    return sum.isFinite ? sum : null;
  }

  /// Sum of a group of fields for a section header; null when one is invalid.
  double? sectionTotal(List<TextEditingController> fields) => _sum(fields);

  /// Value of gold by weight of a given carat. Null when the input is invalid
  /// or a weight is given without the price per gram.
  double? goldCaratValue(TextEditingController grams, int carat) {
    final value = _metalValue(grams, goldPricePerGram);
    return value == null ? null : value * carat / 24;
  }

  double? get goldTotal {
    if (goldEntry == MetalEntry.value) return _sum([own_gold_value]);
    var sum = 0.0;
    for (final (field, carat) in [
      (own_gold, 24),
      (own_gold_22, 22),
      (own_gold_18, 18),
    ]) {
      final value = goldCaratValue(field, carat);
      if (value == null) return null;
      sum += value;
    }
    return sum;
  }

  double? get silverTotal => silverEntry == MetalEntry.value
      ? _sum([own_silver_value])
      : _metalValue(own_silver, silverPricePerGram);

  double? _metalValue(TextEditingController grams, TextEditingController price) {
    if (grams.text.trim().isEmpty) return 0;
    final weight = parseAmount(grams.text);
    if (weight == null) return null;
    if (weight == 0) return 0;
    final perGram = parseAmount(price.text);
    if (perGram == null || perGram <= 0) return null;
    return weight * perGram;
  }

  static double _round(double value) => (value * 100).roundToDouble() / 100;

  bool getTotalOwn() {
    final cash = _sum(ownInputs);
    final gold = goldTotal;
    final silver = silverTotal;
    if (cash == null || gold == null || silver == null) return false;
    final sum = cash + gold + silver;
    if (!sum.isFinite) return false;
    ownResult = _round(sum);
    totalOwn.text = ownResult.toString();
    return true;
  }

  bool getTotalOwe() {
    final sum = _sum(oweInputs);
    if (sum == null) return false;
    oweResult = _round(sum);
    totalOwe.text = oweResult.toString();
    return true;
  }

  void getEqual() {
    equalResult = _round(ownResult - oweResult);
    equal.text = equalResult.toString();
  }

  bool getZakat() {
    final threshold = parseAmount(totalNisab.text);
    if (threshold == null || threshold <= 0 || !equalResult.isFinite) {
      total_zakat = 0;
      totalZakat.clear();
      status = ZakatStatus.needsNisab;
      return false;
    }
    if (equalResult >= threshold) {
      total_zakat = _round(equalResult * zakatRate);
      totalZakat.text = formatMoney(total_zakat);
      status = ZakatStatus.due;
    } else {
      total_zakat = 0;
      totalZakat.text = 'zakat_is_not_obligatory_on_you'.tr;
      status = ZakatStatus.belowNisab;
    }
    return true;
  }

  /// Runs the whole calculation, as the screen does after every change.
  ZakatStatus recalculate() {
    if (!getTotalOwn() || !getTotalOwe()) {
      total_zakat = 0;
      totalZakat.clear();
      status = ZakatStatus.invalidInput;
      return status;
    }
    getEqual();
    getZakat();
    return status;
  }

  String formatMoney(double value) => [
    currencySymbol,
    value.toString(),
  ].where((part) => part.isNotEmpty).join(' ');

  @override
  void onClose() {
    for (final field in [
      ...allInputs,
      totalOwn,
      totalOwe,
      equal,
      totalNisab,
      totalZakat,
    ]) {
      field.dispose();
    }
    super.onClose();
  }
}
