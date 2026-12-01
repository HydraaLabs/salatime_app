// ignore_for_file: non_constant_identifier_names, deprecated_member_use, unnecessary_null_comparison

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:salatime/controller/quran_settings_controller.dart';
import 'package:salatime/helper/route_helper.dart';
import 'package:salatime/util/images.dart';
import 'package:salatime/view/base/custom_app_bar.dart';
import 'package:salatime/view/base/custom_button.dart';
import 'package:salatime/view/screens/zakat/item_field.dart';
import 'package:salatime/view/screens/zakat/result_field.dart';
import '../../../controller/zakat_calculator_controller.dart';
import '../../../util/dimensions.dart';
import '../../../util/styles.dart';

class ZakatCalculator extends StatefulWidget {
  final bool appBackButton;
  const ZakatCalculator({super.key, required this.appBackButton});

  @override
  State<ZakatCalculator> createState() => _ZakatCalculatorState();
}

class _ZakatCalculatorState extends State<ZakatCalculator> {
  late final SettingsController _settings;
  late final ZakatCalculatorController _calculator;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _settings = Get.find<SettingsController>();
    _calculator = ZakatCalculatorController(
      settings: _settings.mosqueSettingsApiData?.data,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadSettings();
    });
  }

  Future<void> _loadSettings() async {
    setState(() => _loading = true);
    await _settings.fetchMosqueSettingsData();
    if (!mounted) return;
    _calculator.applySettings(_settings.mosqueSettingsApiData?.data);
    setState(() => _loading = false);
  }

  void _priceChanged() {
    setState(_calculator.updateNisabFromPrices);
  }

  Widget _hint(BuildContext context, String text) => Text(
        text,
        textAlign: TextAlign.justify,
        style: robotoMedium.copyWith(fontSize: Dimensions.FONT_SIZE_DEFAULT),
      );

  @override
  void dispose() {
    _calculator.onClose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Appbar start ===>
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
          )
        ],
      ),

      // body start
      body: _loading && _settings.mosqueSettingsApiData?.data == null
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
        child: Builder(
          builder: (context) {
            final zakatCalculatorController = _calculator;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 15),
              child: Form(
                key: zakatCalculatorController.zakatCalculatorformkey,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.start,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 5),
                    if (_loading) const LinearProgressIndicator(),
                    if (!_loading && (_settings.mosqueSettingsLoadFailed ||
                        _settings.mosqueSettingsApiData?.data == null))
                      Row(
                        children: [
                          Expanded(child: Text(
                            (_settings.mosqueSettingsLoadFailed
                                ? 'please_try_again' : 'no_data_found').tr,
                          )),
                          TextButton(
                            onPressed: _loadSettings,
                            child: Text('try_again'.tr),
                          ),
                        ],
                      ),
//---------------------------------------------------------//
//----------------- What I OWN section here ---------------//
                    Center(
                      child: Text(
                        "what_i_own".tr,
                        style: robotoMedium.copyWith(
                          fontSize: Dimensions.FONT_SIZE_LARGE,
                          color: Theme.of(context).primaryColor,
                        ),
                      ),
                    ),
                    const Divider(),
                    Text(
                      "my_cash".tr,
                      style: robotoMedium.copyWith(
                        fontSize: Dimensions.FONT_SIZE_LARGE,
                        color: Theme.of(context).primaryColor,
                      ),
                    ),
                    Text(
                      "enter_the_amount_of_cash_you_have".tr,
                      textAlign: TextAlign.justify,
                      style: robotoMedium.copyWith(
                          fontSize: Dimensions.FONT_SIZE_DEFAULT),
                    ),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "cash_in_bank_accounts".tr,
                      controllerValue: zakatCalculatorController.own_bank_cash,
                    ),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "cash_in_hand".tr,
                      controllerValue: zakatCalculatorController.own_cash,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      "money_owed_to_me".tr,
                      style: robotoMedium.copyWith(
                        fontSize: Dimensions.FONT_SIZE_LARGE,
                        color: Theme.of(context).primaryColor,
                      ),
                    ),
                    Text(
                      "if_you_have_lent_money_to_someone_and_are_confident_it_will_be_repaid"
                          .tr,
                      textAlign: TextAlign.justify,
                      style: robotoMedium.copyWith(
                          fontSize: Dimensions.FONT_SIZE_DEFAULT),
                    ),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "loan".tr,
                      controllerValue: zakatCalculatorController.own_loan,
                    ),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "money_expected_from_a_sale".tr,
                      controllerValue:
                          zakatCalculatorController.own_money_expected,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      "my_gold_and_silver".tr,
                      style: robotoMedium.copyWith(
                        fontSize: Dimensions.FONT_SIZE_LARGE,
                        color: Theme.of(context).primaryColor,
                      ),
                    ),
                    _hint(context, "zakat_gold_silver_hint".tr),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "gold_grams".tr,
                      controllerValue: zakatCalculatorController.own_gold,
                      onChanged: (_) => _priceChanged(),
                    ),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "gold_price_per_gram".tr,
                      controllerValue:
                          zakatCalculatorController.goldPricePerGram,
                      validator: zakatCalculatorController.validateGoldPrice,
                      onChanged: (_) => _priceChanged(),
                    ),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "silver_grams".tr,
                      controllerValue: zakatCalculatorController.own_silver,
                      onChanged: (_) => _priceChanged(),
                    ),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "silver_price_per_gram".tr,
                      controllerValue:
                          zakatCalculatorController.silverPricePerGram,
                      validator: zakatCalculatorController.validateSilverPrice,
                      onChanged: (_) => _priceChanged(),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      "my_shares".tr,
                      style: robotoMedium.copyWith(
                        fontSize: Dimensions.FONT_SIZE_LARGE,
                        color: Theme.of(context).primaryColor,
                      ),
                    ),
                    _hint(context, "zakat_shares_hint".tr),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName:
                          "sharesbought_exclusively_to_resell_for_capital_gain"
                              .tr,
                      controllerValue: zakatCalculatorController
                          .own_shares_bought_exclusively,
                    ),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "shares_bought_for_any_other_reason".tr,
                      controllerValue:
                          zakatCalculatorController.own_shares_bought,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      "my_pensions".tr,
                      style: robotoMedium.copyWith(
                        fontSize: Dimensions.FONT_SIZE_LARGE,
                        color: Theme.of(context).primaryColor,
                      ),
                    ),
                    _hint(context, "zakat_pension_hint".tr),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "amount_of_pension".tr,
                      controllerValue: zakatCalculatorController.own_pension,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      "my_crypto".tr,
                      textAlign: TextAlign.justify,
                      style: robotoMedium.copyWith(
                        fontSize: Dimensions.FONT_SIZE_LARGE,
                        color: Theme.of(context).primaryColor,
                      ),
                    ),
                    _hint(context, "zakat_crypto_hint".tr),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "cryptocurrency_value".tr,
                      controllerValue:
                          zakatCalculatorController.own_cryptocurrency,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      "my_business_assets".tr,
                      textAlign: TextAlign.justify,
                      style: robotoMedium.copyWith(
                        fontSize: Dimensions.FONT_SIZE_LARGE,
                        color: Theme.of(context).primaryColor,
                      ),
                    ),
                    _hint(context, "zakat_business_hint".tr),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "business_cash".tr,
                      controllerValue:
                          zakatCalculatorController.own_business_cash,
                    ),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "business_receivables".tr,
                      controllerValue:
                          zakatCalculatorController.own_business_receivables,
                    ),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "business_stock".tr,
                      controllerValue:
                          zakatCalculatorController.own_business_stock,
                    ),
                    const SizedBox(height: 10),
//---------------------------------------------------------//
//----------------- What I OWE section here ---------------//
                    const Divider(),
                    Center(
                      child: Text(
                        "money_i_owe".tr,
                        style: robotoMedium.copyWith(
                          fontSize: Dimensions.FONT_SIZE_LARGE,
                          color: Theme.of(context).primaryColor,
                        ),
                      ),
                    ),
                    const Divider(),
                    _hint(context, "zakat_debts_hint".tr),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "mortgage".tr,
                      controllerValue: zakatCalculatorController.owe_mortgage,
                    ),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "utility_bills".tr,
                      controllerValue:
                          zakatCalculatorController.owe_utility_bills,
                    ),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "personal_loans".tr,
                      controllerValue:
                          zakatCalculatorController.owe_personal_loans,
                    ),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "overdraft".tr,
                      controllerValue: zakatCalculatorController.owe_overdraft,
                    ),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "credit_card".tr,
                      controllerValue:
                          zakatCalculatorController.owe_credit_card,
                    ),
                    const SizedBox(height: 10),
                    ItemField(
                      fieldName: "business_liabilities".tr,
                      controllerValue:
                          zakatCalculatorController.owe_business_libilities,
                    ),
                    const SizedBox(height: 10),
                    const Divider(),

                    // Result Section ====>
                    Center(
                      child: Text(
                        "all_done".tr,
                        style: robotoMedium.copyWith(
                          fontSize: Dimensions.FONT_SIZE_LARGE,
                          color: Theme.of(context).primaryColor,
                        ),
                      ),
                    ),
                    const Divider(),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: ResultField(
                              readOnly: true,
                              labelText: "what_i_have".tr,
                              controllerValue:
                                  zakatCalculatorController.totalOwn),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ResultField(
                              readOnly: true,
                              labelText: "what_i_owe".tr,
                              controllerValue:
                                  zakatCalculatorController.totalOwe),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      "zakat_nisab_basis".tr,
                      style: robotoMedium.copyWith(
                        fontSize: Dimensions.FONT_SIZE_LARGE,
                        color: Theme.of(context).primaryColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SegmentedButton<NisabBasis>(
                      segments: [
                        ButtonSegment(
                          value: NisabBasis.silver,
                          label: Text("zakat_nisab_silver".tr),
                        ),
                        ButtonSegment(
                          value: NisabBasis.gold,
                          label: Text("zakat_nisab_gold".tr),
                        ),
                      ],
                      selected: {zakatCalculatorController.nisabBasis},
                      onSelectionChanged: (selection) {
                        setState(() => zakatCalculatorController
                            .setNisabBasis(selection.first));
                      },
                    ),
                    const SizedBox(height: 6),
                    _hint(context, "zakat_nisab_basis_note".tr),
                    const SizedBox(height: 10),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: ResultField(
                                readOnly: true,
                                labelText: "is_equal_to".tr,
                                controllerValue:
                                    zakatCalculatorController.equal),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ResultField(
                              readOnly: zakatCalculatorController.hasConfiguredNisab ||
                                  zakatCalculatorController.hasPriceBasedNisab,
                              labelText: [
                                'todays_nisab'.tr,
                                zakatCalculatorController.currencySymbol,
                              ].where((part) => part.isNotEmpty).join(' '),
                              controllerValue: zakatCalculatorController.totalNisab,
                              validator: zakatCalculatorController.validateTotalNisab,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 15),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            readOnly: true,
                            keyboardType: TextInputType.none,
                            controller: zakatCalculatorController.totalZakat,
                            style: const TextStyle(fontSize: 22),
                            decoration: InputDecoration(
                              contentPadding:
                                  const EdgeInsets.fromLTRB(10, 70, 10, 20),
                              labelText: "my_zakat_is".tr,
                              labelStyle: TextStyle(
                                fontSize: Dimensions.FONT_SIZE_EXTRA_LARGE,
                                color: Theme.of(context)
                                    .textTheme
                                    .bodyMedium!
                                    .color,
                                fontWeight: FontWeight.w400,
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderSide: BorderSide(
                                    color: Theme.of(context).primaryColor,
                                    width: 1),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderSide: BorderSide(
                                    color: Theme.of(context).primaryColor,
                                    width: 1),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _hint(context, "zakat_hawl_note".tr),
                    const SizedBox(height: 15),

                    CustomButton(
                        buttonWidth: Get.width,
                        buttonName: "click_for_result".tr,
                        fontSize: Dimensions.FONT_SIZE_DEFAULT,
                        onPressed: () {
                          final isValidForm = zakatCalculatorController
                              .zakatCalculatorformkey.currentState?.validate() ?? false;
                          if (!isValidForm) {
                            zakatCalculatorController.totalZakat.clear();
                            return;
                          }
                          if (zakatCalculatorController.getTotalOwn() &&
                              zakatCalculatorController.getTotalOwe()) {
                            zakatCalculatorController.getEqual();
                            zakatCalculatorController.getZakat();
                          } else {
                            zakatCalculatorController.totalZakat.clear();
                          }
                        }),
                    const SizedBox(height: 15),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
