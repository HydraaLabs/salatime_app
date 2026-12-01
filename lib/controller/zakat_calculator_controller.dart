// ignore_for_file: non_constant_identifier_names, prefer_null_aware_operators, strict_top_level_inference

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:salatime/data/model/response/mosque_settings_model.dart';

/// Which metal the Nisab threshold follows. Scholars differ: silver (595 g,
/// 200 dirhams) gives the lower threshold; gold (85 g, 20 mithqal) is preferred
/// by many contemporary scholars. Silver is the default, with the choice shown.
enum NisabBasis { silver, gold }

class ZakatCalculatorController extends GetxController {
  static const double goldNisabGrams = 85;
  static const double silverNisabGrams = 595;
  static const double zakatRate = 0.025;

  ZakatCalculatorController({Data? settings}) {
    applySettings(settings);
  }

  final zakatCalculatorformkey = GlobalKey<FormState>();

  //------------- Global Variable forSection   ------------//
  double oweResult = 0;
  double ownResult = 0;
  double equalResult = 0;
  double total_zakat = 0;

  //------------- All result TextEditingController Section   ------------//
  final totalOwn = TextEditingController();
  final totalOwe = TextEditingController();
  final equal = TextEditingController();
  final totalNisab = TextEditingController();
  final totalZakat = TextEditingController();
  bool hasConfiguredNisab = false;
  String currencySymbol = '';
  String? _configuredNisab;

  //------------- Nisab from the price of gold or silver ------------//
  NisabBasis nisabBasis = NisabBasis.silver;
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

  bool _priceNisabShown = false;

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
      _validateMetalPrice(own_gold, value);

  String? validateSilverPrice(String? value) =>
      _validateMetalPrice(own_silver, value);

  String? _validateMetalPrice(TextEditingController grams, String? price) {
    final weight = parseAmount(grams.text);
    final amount = parseAmount(price ?? '');
    if ((price ?? '').trim().isNotEmpty && amount == null) {
      return 'enter_amount'.tr;
    }
    if (weight != null && weight > 0 && (amount == null || amount <= 0)) {
      return 'zakat_enter_metal_price'.tr;
    }
    return null;
  }

  //------------- Variable for Own section ------------//

  final own_bank_cash = TextEditingController();
  final own_cash = TextEditingController();
  final own_loan = TextEditingController();
  final own_money_expected = TextEditingController();
  final own_gold = TextEditingController();
  final own_silver = TextEditingController();
  final own_shares_bought_exclusively = TextEditingController();
  final own_shares_bought = TextEditingController();
  final own_pension = TextEditingController();
  final own_cryptocurrency = TextEditingController();
  final own_business_cash = TextEditingController();
  final own_business_receivables = TextEditingController();
  final own_business_stock = TextEditingController();

  //------------- Variable for Owe section ------------//
  final owe_mortgage = TextEditingController();
  final owe_utility_bills = TextEditingController();
  final owe_personal_loans = TextEditingController();
  final owe_overdraft = TextEditingController();
  final owe_credit_card = TextEditingController();
  final owe_business_libilities = TextEditingController();

  /// Amounts entered directly in currency. Gold and silver are entered in
  /// grams and converted with their price per gram (see [_metalValue]).
  List<TextEditingController> get ownInputs => [
    own_bank_cash,
    own_cash,
    own_loan,
    own_money_expected,
    own_shares_bought_exclusively,
    own_shares_bought,
    own_pension,
    own_cryptocurrency,
    own_business_cash,
    own_business_receivables,
    own_business_stock,
  ];

  List<TextEditingController> get oweInputs => [
    owe_mortgage,
    owe_utility_bills,
    owe_personal_loans,
    owe_overdraft,
    owe_credit_card,
    owe_business_libilities,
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

  /// Value of a metal weight in grams. Null when the input is invalid or a
  /// weight is given without its price per gram.
  double? _metalValue(TextEditingController grams, TextEditingController price) {
    if (grams.text.trim().isEmpty) return 0;
    final weight = parseAmount(grams.text);
    if (weight == null) return null;
    if (weight == 0) return 0;
    final perGram = parseAmount(price.text);
    if (perGram == null || perGram <= 0) return null;
    return weight * perGram;
  }

  bool getTotalOwn() {
    final cash = _sum(ownInputs);
    final gold = _metalValue(own_gold, goldPricePerGram);
    final silver = _metalValue(own_silver, silverPricePerGram);
    if (cash == null || gold == null || silver == null) return false;
    final sum = cash + gold + silver;
    if (!sum.isFinite) return false;
    ownResult = (sum * 100).roundToDouble() / 100;
    totalOwn.text = ownResult.toString();
    return true;
  }

  bool getTotalOwe() {
    final sum = _sum(oweInputs);
    if (sum == null) return false;
    oweResult = sum;
    totalOwe.text = sum.toString();
    return true;
  }

  void getEqual() {
    equalResult = ((ownResult - oweResult) * 100).roundToDouble() / 100;
    equal.text = equalResult.toString();
  }

  bool getZakat() {
    final threshold = parseAmount(totalNisab.text);
    if (threshold == null || threshold <= 0 || !equalResult.isFinite) {
      total_zakat = 0;
      totalZakat.clear();
      return false;
    }
    if (equalResult >= threshold) {
      total_zakat = (equalResult * zakatRate * 100).roundToDouble() / 100;
      totalZakat.text = [
        currencySymbol,
        total_zakat.toString(),
      ].where((part) => part.isNotEmpty).join(' ');
    } else {
      total_zakat = 0;
      totalZakat.text = 'zakat_is_not_obligatory_on_you'.tr;
    }
    return true;
  }

  @override
  void onClose() {
    for (final field in [
      ...ownInputs,
      own_gold,
      own_silver,
      goldPricePerGram,
      silverPricePerGram,
      ...oweInputs,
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
