import 'prayer_time_adjustment.dart';
// ignore_for_file: avoid_print, deprecated_member_use, strict_top_level_inference

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:salatime/helper/prayer_time_zones.dart';
import 'package:salatime/helper/debug_http_client.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:salatime/service/analytics/app_analytics_service.dart';
import 'package:salatime/data/city_library.dart';
import 'package:salatime/data/model/response/city_suggestion_model.dart';
import 'package:salatime/data/model/response/todays_prayer_time_model.dart';
import 'package:salatime/controller/theme_controller.dart';
import 'package:salatime/helper/location_helper.dart';
import 'package:salatime/helper/location_permission_coordinator.dart';
import 'package:salatime/helper/location_auto_update_service.dart';
import 'package:salatime/helper/local_prayer_calculator.dart';
import 'package:salatime/helper/automatic_prayer_method.dart';
import 'package:salatime/helper/built_in_cities.dart';
import 'package:salatime/helper/ramadan_isha_settings.dart';
import 'package:salatime/helper/prayer_calculation_methods.dart';
import 'package:salatime/helper/salat_waqt_service.dart';
import 'package:salatime/service/cloud/phone_cloud_backup.dart';
import 'package:salatime/util/app_constants.dart';
import 'package:salatime/view/base/custom_snackbar.dart';

class PrayerTimeController extends GetxController implements GetxService {
  // local variable
  RxBool isprayerTimeLoading = false.obs;
  PrayerTimeModel? prayerTimeModel;

  // Prayer Time
  TextEditingController citySearchController = TextEditingController();
  final RxString search = ''.obs;

  RxString fajrStart = "--".obs;
  RxString sunriseStart = "--".obs;
  RxString dhuhrStart = "--".obs;
  RxString asrStart = "--".obs;
  RxString magribStart = "--".obs;
  RxString ishaStart = "--".obs;
  RxString currentWaktTime = "--".obs;
  RxString currentWaqtName = "--".obs;

  RxString currentAddress = '--'.obs;
  RxString saveAddress = '--'.obs;
  RxBool isLocationDenied = false.obs;

  RxBool isPrayerTimes = false.obs;
  double? latitude;
  double? longitude;
  String? saveLocalStoreCity;
  Position? _lastPosition;
  void useCurrentPosition(Position position) => _lastPosition = position;
  static const String _prayerTimeCachePrefix = 'prayer_time_response_cache_v1_';
  static const String _prayerTimeCacheIndexKey =
      'prayer_time_response_cache_v1_index';
  static const String _automaticLatitudeKey = 'prayer_time_automatic_latitude';
  static const String _automaticLongitudeKey =
      'prayer_time_automatic_longitude';
  static const String _automaticCityKey = 'prayer_time_automatic_city';
  static const int _maxCachedPrayerTimes = 430;
  final Map<String, PrayerTimeModel> _prayerTimeCache = {};
  Map<String, dynamic>? _lastPrayerTimeRequestTemplate;

  String? get prayerTimeZone =>
      _lastPrayerTimeRequestTemplate?['timezone'] as String?;

  Future<Position> _resolvePosition() async {
    final inMemory = _lastPosition;
    if (inMemory != null) return inMemory;

    final cached = await Geolocator.getLastKnownPosition();
    if (cached != null) {
      _lastPosition = cached;
      return cached;
    }

    final current = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 8),
      ),
    );
    _lastPosition = current;
    return current;
  }

  /// Picks the first non-empty city field of a [Placemark].
  /// `subAdministrativeArea` is often null on Android depending on the
  /// city/country, so we fall back through several fields and finally keep
  /// the previous address (or '--') instead of crashing on a null `!`.
  String _placemarkCity(Placemark placemark) {
    for (final value in [
      placemark.locality,
      placemark.subAdministrativeArea,
      placemark.administrativeArea,
      placemark.subLocality,
    ]) {
      if (value != null && value.trim().isNotEmpty) return value;
    }
    return currentAddress.value;
  }

  Future<void> _cacheAutomaticLocation(
    SharedPreferences prefs,
    Position position,
  ) async {
    await prefs.setDouble(_automaticLatitudeKey, position.latitude);
    await prefs.setDouble(_automaticLongitudeKey, position.longitude);
    try {
      final addressList = await placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );
      final address = addressList.first;
      currentAddress.value = _placemarkCity(address);
      await prefs.setString(_automaticCityKey, currentAddress.value);
      await AutomaticPrayerMethod.saveCountry(
        prefs,
        manual: false,
        code: address.isoCountryCode,
        latitude: position.latitude,
        longitude: position.longitude,
      );
    } catch (_) {
      // A cached country is only reusable when its coordinates still match.
      currentAddress.value =
          prefs.getString(_automaticCityKey) ?? currentAddress.value;
    }
  }

  Future<void>? _locating;

  Future<void> getLocation() {
    final pending = _locating;
    if (pending != null) return pending;
    return _locating = _getLocationSafely().whenComplete(
      () => _locating = null,
    );
  }

  Future<void> _getLocationSafely() async {
    try {
      await _getLocation();
    } catch (_) {
      if (isClosed || !LocationPermissionCoordinator.isForeground) return;
      isLocationDenied.value = true;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('isLocationDenied', true);
      if (isClosed || !LocationPermissionCoordinator.isForeground) return;
      showCustomSnackBar(
        'for_getting_Automatic_Prayer_Time_Nearby_Mosque_Qibla_Compass_need_to_enable_location_permission'
            .tr,
        isError: true,
      );
    }
  }

  Future<void> _getLocation() async {
    bool serviceEnabled = false;
    SharedPreferences prefs = await SharedPreferences.getInstance();
    LocationPermission permission;

    await BuiltInCities.addMissingCoordinates(prefs);
    // A manually searched city with saved coordinates does not need GPS:
    // prayer times are computed for those coordinates instead.
    final savedManualCity = prefs.getString(AppConstants.saveCityName);
    if ((prefs.getBool(AppConstants.isPrayerTme) ?? false) &&
        savedManualCity != null &&
        prefs.getDouble(AppConstants.manualCityLat) != null &&
        prefs.getDouble(AppConstants.manualCityLng) != null) {
      isLocationDenied.value = false;
      await fetchPrayerTime(
        reload: false,
        isManualPrayerTme: true,
        manualCity: savedManualCity,
      );
      update();
      return;
    }

    // Geolocator is not implemented on every platform (e.g. Linux desktop).
    if (!isGeolocatorSupported) {
      isLocationDenied.value = true;
      await prefs.setBool("isLocationDenied", true);
      debugPrint('Geolocator is not supported on this platform');
      return;
    }

    if (isClosed || !LocationPermissionCoordinator.isForeground) return;

    // Check if location services are enabled
    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (isClosed || !LocationPermissionCoordinator.isForeground) return;
    if (!serviceEnabled) {
      trackAppAction(AppAnalyticsAction.locationServiceOff);
      // If not enabled, prompt user to enable location services
      await Geolocator.openLocationSettings();
      return;
    }

    permission = await LocationPermissionCoordinator.instance.ensureForeground(
      canRequest: () => !isClosed,
    );
    if (isClosed || !LocationPermissionCoordinator.isForeground) return;
    if (!LocationPermissionCoordinator.isGranted(permission)) {
      trackAppAction(AppAnalyticsAction.locationPermissionDenied);
      isLocationDenied.value = true;
      await prefs.setBool('isLocationDenied', true);
      if (isClosed || !LocationPermissionCoordinator.isForeground) return;
      showCustomSnackBar(
        'for_getting_Automatic_Prayer_Time_Nearby_Mosque_Qibla_Compass_need_to_enable_location_permission'
            .tr,
        isError: true,
        onTap: permission == LocationPermission.deniedForever
            ? () => openAppSettings()
            : null,
      );
      return;
    }

    // If permission is granted, retrieve the current position
    if (serviceEnabled) {
      var resolved = false;
      try {
        final position = await _resolvePosition();
        if (isClosed || !LocationPermissionCoordinator.isForeground) return;
        resolved = true;
        trackAppAction(AppAnalyticsAction.locationResolved);
        latitude = position.latitude;
        longitude = position.longitude;

        final isPrayerTme = prefs.getBool(AppConstants.isPrayerTme);
        bool isTimeTrue = prefs.getBool(AppConstants.isPrayerTme) ?? false;

        isPrayerTimes.value = isTimeTrue;
        debugPrint("isTimeTrue: ${isPrayerTimes.value}");

        final saveCityName = prefs.getString(AppConstants.saveCityName);

        await fetchPrayerTime(
          reload: false,
          isManualPrayerTme: isPrayerTme ?? false,
          manualCity: saveCityName ?? currentAddress.toString(),
        );

        update();
      } catch (e) {
        if (isClosed || !LocationPermissionCoordinator.isForeground) return;
        if (!resolved) {
          trackAppAction(AppAnalyticsAction.locationPositionFailed);
        }
        await prefs.setBool("isLocationDenied", true);
        bool? storedFontSize = prefs.getBool("isLocationDenied");
        if (storedFontSize != null) {
          isLocationDenied.value = storedFontSize;
        }
        // Permission is granted here: the position itself (GPS fix, timeout
        // or geocoding) is unavailable, so do not ask to enable a permission.
        showCustomSnackBar('travel_location_error'.tr, isError: true);
      }
    }
  }

  List<Map<String, String>> get calculationMethod => [
    for (final method in PrayerCalculationMethods.all)
      {'id': method.id, 'value': method.fallbackName},
  ];

  bool get usesManualPrayerTimetable =>
      _lastPrayerTimeRequestTemplate?['type'] == 'manual';

  Future<void> _methodWrites = Future<void>.value();
  int _calculationRevision = 0;
  String? _selectedCalculationMethod;
  String? get selectedCalculationMethod => _selectedCalculationMethod;
  bool _automaticCalculationMethod = false;
  bool get automaticCalculationMethod => _automaticCalculationMethod;
  String? _calculationCountry;
  String? get calculationCountry => _calculationCountry;

  // Madhab List
  final List<Map<String, String>> _prayerMadhabList = [
    {'id': 'STANDARD', 'value': 'STANDARD'},
    {'id': 'HANAFI', 'value': 'HANAFI'},
  ];

  List<Map<String, String>> get prayerMadhabList => _prayerMadhabList;

  String? _selectedPrayerMadhab;
  String? get selectedPrayerMadhab => _selectedPrayerMadhab;

  /// Load the settings from local storage or set default values.
  Future<void> loadPrayerTimeSettings() async {
    final write = _methodWrites.then((_) => _loadCalculationSettings());
    _methodWrites = write.catchError((Object _) {});
    await write;
  }

  Future<void> _loadCalculationSettings({bool? manualLocation}) async {
    final prefs = await SharedPreferences.getInstance();

    isManualPrayerTime.value =
        prefs.getBool(AppConstants.IS_MANUAL_PRAYER_TIME) ?? false;

    final savedMethod = prefs.getString('selectedCalculationMethod');
    final automatic =
        prefs.getBool(AutomaticPrayerMethod.enabledKey) ??
        (savedMethod == null);
    if (!prefs.containsKey(AutomaticPrayerMethod.enabledKey)) {
      if (!await prefs.setBool(AutomaticPrayerMethod.enabledKey, automatic)) {
        throw StateError('Automatic calculation preference could not be saved');
      }
    }
    _calculationCountry = AutomaticPrayerMethod.configuredCountry(
      prefs,
      manual: manualLocation,
    );
    final lastAutomatic = prefs.getString(AutomaticPrayerMethod.lastMethodKey);
    final manualMethod = PrayerCalculationMethods.contains(savedMethod)
        ? savedMethod!
        : PrayerCalculationMethods.defaultId;
    final method = automatic
        ? AutomaticPrayerMethod.methodForCountry(_calculationCountry) ??
              (PrayerCalculationMethods.contains(lastAutomatic)
                  ? lastAutomatic!
                  : manualMethod)
        : manualMethod;
    // The cloud field remains the user's manual choice. Moving between countries
    // must not overwrite a manual choice on another device.
    if (savedMethod != manualMethod) {
      await _persistCalculationMethod(manualMethod);
    }
    if (automatic && lastAutomatic != method) {
      await _persistCalculationMethod(method, automatic: true);
    }
    _automaticCalculationMethod = automatic;
    if (_selectedCalculationMethod != method) _calculationRevision++;
    _selectedCalculationMethod = method;

    // Load Prayer Madhab
    String? savedMadhab = prefs.getString('selectedPrayerMadhab');
    if (savedMadhab == null) {
      Map<String, String> defaultMadhab = {
        'id': 'STANDARD',
        'value': 'STANDARD',
      };
      await prefs.setString('selectedPrayerMadhab', defaultMadhab['id']!);
      _selectedPrayerMadhab = defaultMadhab['id'];
    } else {
      _selectedPrayerMadhab = savedMadhab;
    }

    update();
  }

  /// Persist a validated method without starting device or network work.
  Future<void> setSelectedCalculationMethod(String? value) async {
    if (value == null) return;
    if (!PrayerCalculationMethods.contains(value)) {
      throw ArgumentError.value(value, 'value', 'Unknown calculation method');
    }
    final write = _methodWrites.then(
      (_) => _persistCalculationChoice(value, automatic: false),
    );
    _methodWrites = write.catchError((Object _) {});
    await write;
  }

  Future<void> _persistCalculationChoice(
    String value, {
    required bool automatic,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getBool(AutomaticPrayerMethod.enabledKey);
    try {
      if (!await prefs.setBool(AutomaticPrayerMethod.enabledKey, automatic)) {
        throw StateError('Automatic calculation preference could not be saved');
      }
      await _persistCalculationMethod(value, automatic: automatic);
    } catch (_) {
      try {
        if (previous == null) {
          await prefs.remove(AutomaticPrayerMethod.enabledKey);
        } else {
          await prefs.setBool(AutomaticPrayerMethod.enabledKey, previous);
        }
      } catch (_) {
        // Preserve the original persistence failure for the settings screen.
      }
      rethrow;
    }
    _automaticCalculationMethod = automatic;
    update();
  }

  Future<void> setAutomaticCalculationMethod(bool enabled) async {
    final write = _methodWrites.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      _calculationCountry = AutomaticPrayerMethod.configuredCountry(prefs);
      final saved =
          _selectedCalculationMethod ??
          prefs.getString('selectedCalculationMethod');
      final lastAutomatic = prefs.getString(
        AutomaticPrayerMethod.lastMethodKey,
      );
      final method =
          (enabled
              ? AutomaticPrayerMethod.methodForCountry(_calculationCountry) ??
                    (PrayerCalculationMethods.contains(lastAutomatic)
                        ? lastAutomatic
                        : null)
              : null) ??
          (PrayerCalculationMethods.contains(saved)
              ? saved!
              : PrayerCalculationMethods.defaultId);
      await _persistCalculationChoice(method, automatic: enabled);
    });
    _methodWrites = write.catchError((Object _) {});
    await write;
  }

  Future<void> selectAutomaticCalculationMethod(bool enabled) async {
    if (enabled) await _resolveConfiguredCountry();
    PhoneCloudBackup.instance.noteLocalChange();
    await setAutomaticCalculationMethod(enabled);
    PhoneCloudBackup.instance.noteLocalChange();
    _refreshCalculation();
  }

  /// An explicit opt-in can upgrade an existing saved city without asking for
  /// GPS or location permission. Passive refreshes never perform this lookup.
  Future<void> _resolveConfiguredCountry() async {
    final prefs = await SharedPreferences.getInstance();
    if (AutomaticPrayerMethod.configuredCountry(prefs) != null) return;
    final manual =
        !(prefs.getBool(LocationAutoUpdateService.enabledKey) ?? false) &&
        (prefs.getBool(AppConstants.isPrayerTme) ??
            prefs.getBool(AppConstants.IS_MANUAL_PRAYER_TIME) ??
            false);
    final latKey = manual ? AppConstants.manualCityLat : _automaticLatitudeKey;
    final lngKey = manual ? AppConstants.manualCityLng : _automaticLongitudeKey;
    final lat = prefs.getDouble(latKey);
    final lng = prefs.getDouble(lngKey);
    if (lat == null ||
        lng == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat.abs() > 90 ||
        lng.abs() > 180) {
      return;
    }
    try {
      final addresses = await placemarkFromCoordinates(
        lat,
        lng,
      ).timeout(const Duration(seconds: 5));
      if (addresses.isEmpty ||
          prefs.getDouble(latKey) != lat ||
          prefs.getDouble(lngKey) != lng) {
        return;
      }
      await AutomaticPrayerMethod.saveCountry(
        prefs,
        manual: manual,
        code: addresses.first.isoCountryCode,
        latitude: lat,
        longitude: lng,
      );
    } catch (_) {
      // Offline/unavailable geocoding leaves the previous method in place.
    }
  }

  Future<void> _persistCalculationMethod(
    String value, {
    bool automatic = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final key = automatic
        ? AutomaticPrayerMethod.lastMethodKey
        : 'selectedCalculationMethod';
    final previous = prefs.getString(key);
    try {
      if (!await prefs.setString(key, value)) {
        throw StateError('Calculation method could not be saved');
      }
    } catch (_) {
      // SharedPreferences updates its memory cache before writing to the device.
      try {
        if (previous == null) {
          await prefs.remove(key);
        } else {
          await prefs.setString(key, previous);
        }
      } catch (_) {
        // Keep the original persistence error visible to the selection screen.
      }
      rethrow;
    }
    if (_selectedCalculationMethod != value) _calculationRevision++;
    _selectedCalculationMethod = value;
    update();
  }

  /// A settings tap waits only for local persistence. Recalculation uses the
  /// existing passive scheduler; cloud upload keeps its one-minute quiet period.
  Future<void> selectCalculationMethod(String id) async {
    if (!PrayerCalculationMethods.contains(id)) {
      throw ArgumentError.value(id, 'id', 'Unknown calculation method');
    }
    PhoneCloudBackup.instance.noteLocalChange();
    await setSelectedCalculationMethod(id);
    PhoneCloudBackup.instance.noteLocalChange();
    _refreshCalculation();
  }

  void _refreshCalculation() {
    unawaited(
      SalatWaqtService.requestRefresh().catchError((Object error) {
        // The scheduler persists its failure status for the alarm diagnostics.
        debugPrint('Calculation method refresh failed: $error');
      }),
    );
  }

  /// Set a new prayer Madhab and save it in local storage.
  Future<void> setSelectedPrayerMadhab(String? value) async {
    if (value != null) {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString('selectedPrayerMadhab', value);
      _selectedPrayerMadhab = value;
      update();
    }
  }

  var isManualPrayerTime = false.obs;

  String _normalizedCoordinate(dynamic value) {
    final coordinate = double.tryParse('$value');
    return coordinate == null ? '$value' : coordinate.toStringAsFixed(3);
  }

  String _prayerTimeCacheKey(Map<String, dynamic> requestBody) {
    final automatic = requestBody['type'] == 'automatic';
    return jsonEncode([
      requestBody['type'],
      requestBody['date'],
      automatic ? '' : '${requestBody['city']}'.trim().toLowerCase(),
      automatic
          ? _normalizedCoordinate(requestBody['lat'])
          : requestBody['lat'],
      automatic
          ? _normalizedCoordinate(requestBody['lng'])
          : requestBody['lng'],
      automatic ? requestBody['prayer_method'] : null,
      automatic ? requestBody['school'] : null,
      requestBody['timezone'],
    ]);
  }

  String _prayerTimeStorageKey(String cacheKey) {
    return '$_prayerTimeCachePrefix${base64Url.encode(utf8.encode(cacheKey))}';
  }

  Iterable<String> _legacyManualCacheKeys(
    SharedPreferences prefs,
    String cacheKey,
  ) sync* {
    final requested = jsonDecode(cacheKey) as List;
    if (requested[0] != 'manual' ||
        requested[5] != null ||
        requested[6] != null) {
      return;
    }
    // Older releases keyed city timetables by method and school even though
    // neither changes published times. Match the same date/city/zone only.
    final candidates = <String>{
      ...?prefs.getStringList(_prayerTimeCacheIndexKey)?.reversed,
      ...prefs.getKeys().where((key) => key.startsWith(_prayerTimeCachePrefix)),
    };
    for (final storageKey in candidates) {
      if (!storageKey.startsWith(_prayerTimeCachePrefix)) continue;
      try {
        final oldKey = utf8.decode(
          base64Url.decode(storageKey.substring(_prayerTimeCachePrefix.length)),
        );
        if (oldKey == cacheKey) continue;
        final parts = jsonDecode(oldKey);
        if (parts is! List || parts.length != 8 || parts[0] != 'manual') {
          continue;
        }
        parts[5] = null;
        parts[6] = null;
        if (jsonEncode(parts) == cacheKey) yield oldKey;
      } catch (_) {
        // Ignore unrelated or malformed legacy cache entries.
      }
    }
  }

  Future<PrayerTimeModel?> _cachedPrayerTime(
    SharedPreferences prefs,
    String cacheKey,
  ) async {
    final memoryValue = _prayerTimeCache[cacheKey];
    if (memoryValue != null) return memoryValue;

    final storageKey = _prayerTimeStorageKey(cacheKey);
    final storedValue = prefs.getString(storageKey);
    if (storedValue == null) {
      for (final oldKey in _legacyManualCacheKeys(prefs, cacheKey)) {
        final legacy = await _cachedPrayerTime(prefs, oldKey);
        if (legacy != null) {
          _rememberPrayerTime(cacheKey, legacy);
          return legacy;
        }
      }
      return null;
    }

    try {
      final decoded = jsonDecode(storedValue) as Map<String, dynamic>;
      final model = PrayerTimeModel.fromJson(decoded);
      if (!_isUsablePrayerTime(model, cacheKey: cacheKey)) {
        await prefs.remove(storageKey);
        return null;
      }
      _rememberPrayerTime(cacheKey, model);
      return model;
    } catch (_) {
      await prefs.remove(storageKey);
      return null;
    }
  }

  bool _isUsablePrayerTime(
    PrayerTimeModel model, {
    String? expectedDate,
    String? cacheKey,
  }) {
    final data = model.data;
    if (model.status == false || data == null) return false;
    if (expectedDate != null && data.date != expectedDate) return false;
    if (cacheKey != null) {
      final keyParts = jsonDecode(cacheKey) as List<dynamic>;
      if (data.date == null || data.date != keyParts[1]) return false;
    }
    final validClock = RegExp(r'^(?:[01]?\d|2[0-3]):[0-5]\d$');
    return [
      data.fajrStart,
      data.sunrise,
      data.zuhrStart,
      data.asrStart,
      data.maghribStart,
      data.ishaStart,
    ].every(
      (value) => value != null && value != '0:00' && validClock.hasMatch(value),
    );
  }

  void _rememberPrayerTime(String cacheKey, PrayerTimeModel model) {
    if (!_prayerTimeCache.containsKey(cacheKey) &&
        _prayerTimeCache.length >= _maxCachedPrayerTimes) {
      _prayerTimeCache.remove(_prayerTimeCache.keys.first);
    }
    _prayerTimeCache[cacheKey] = model;
  }

  Future<PrayerTimeModel?> _loadPrayerTime(
    SharedPreferences prefs,
    Map<String, dynamic> requestBody,
  ) async {
    if (requestBody['type'] == 'automatic') {
      return LocalPrayerCalculator.calculate(
        RamadanIshaSettings.enrichRequest(requestBody, prefs),
      );
    }
    // A city saved by name only, whose place is unknown. Older versions stored
    // its published timetable; it must not be replaced by invented times.
    return _cachedPrayerTime(prefs, _prayerTimeCacheKey(requestBody));
  }

  bool _isToday(DateTime date) => DateUtils.isSameDay(date, DateTime.now());

  Future<Map<String, dynamic>?> _restoreConfiguredTemplate(
    SharedPreferences prefs,
  ) async {
    await BuiltInCities.addMissingCoordinates(prefs);
    final useAutomaticLocation =
        prefs.getBool(LocationAutoUpdateService.enabledKey) ?? false;
    final manual =
        !useAutomaticLocation &&
        (prefs.getBool(AppConstants.isPrayerTme) ??
            prefs.getBool(AppConstants.IS_MANUAL_PRAYER_TIME) ??
            false);
    final city = prefs.getString(AppConstants.saveCityName);
    final lat = manual
        ? prefs.getDouble(AppConstants.manualCityLat)
        : _lastPosition?.latitude ?? prefs.getDouble(_automaticLatitudeKey);
    final lng = manual
        ? prefs.getDouble(AppConstants.manualCityLng)
        : _lastPosition?.longitude ?? prefs.getDouble(_automaticLongitudeKey);
    final coordinates =
        lat != null &&
        lng != null &&
        lat.isFinite &&
        lng.isFinite &&
        lat.abs() <= 90 &&
        lng.abs() <= 180;
    if (!coordinates && (!manual || city == null || city.trim().isEmpty)) {
      return null;
    }
    final zone = await PrayerTimeZones.refreshDeviceZone();
    isManualPrayerTime.value = manual;
    if (manual) {
      saveAddress.value = city ?? '';
    } else {
      currentAddress.value =
          prefs.getString(_automaticCityKey) ?? currentAddress.value;
    }
    return {
      'type': coordinates ? 'automatic' : 'manual',
      'city': manual ? city : currentAddress.value,
      'lat': coordinates ? '$lat' : '',
      'lng': coordinates ? '$lng' : '',
      'prayer_method': _selectedCalculationMethod,
      'school': _selectedPrayerMadhab,
      'timezone': zone,
    };
  }

  /// Reload cloud preferences using only the already configured city/template.
  /// Never opens a location/notification permission dialog or requests GPS.
  Future<void> refreshConfiguredPrayerTime() async {
    await loadPrayerTimeSettings();
    final revision = _calculationRevision;
    final zone = await PrayerTimeZones.refreshDeviceZone();
    final prefs = await SharedPreferences.getInstance();
    final template =
        _lastPrayerTimeRequestTemplate ??
        await _restoreConfiguredTemplate(prefs);
    if (template == null || revision != _calculationRevision) return;
    // A city's published timetable is independent of calculation preferences.
    // Preserve its cache identity when saving a method for future local use.
    _lastPrayerTimeRequestTemplate = template['type'] == 'manual'
        ? {...template, 'timezone': zone}
        : {
            ...template,
            'prayer_method': _selectedCalculationMethod,
            'school': _selectedPrayerMadhab,
            'timezone': zone,
          };
    final model = await getPrayerTimeForDate(
      DateTime.now(),
      allowNetwork: false,
    );
    if (model != null && revision == _calculationRevision) {
      prayerTimeModel = model;
      prayerNameAndTimes();
      if (Get.isRegistered<ThemeController>()) {
        await Get.find<ThemeController>().updateDaylightTimes(
          model.data?.sunrise,
          model.data?.maghribStart,
        );
      }
      update();
    }
  }

  Future<PrayerTimeModel?> getPrayerTimeForDate(
    DateTime date, {
    bool allowNetwork = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final template = _lastPrayerTimeRequestTemplate;
    if (template != null) {
      return _loadPrayerTime(prefs, {
        ...template,
        'date': DateFormat('yyyy-MM-dd').format(date),
      });
    }
    if (!allowNetwork) return null;
    final manualMode =
        prefs.getBool(AppConstants.IS_MANUAL_PRAYER_TIME) ??
        isManualPrayerTime.value;
    return fetchPrayerTime(
      reload: false,
      isManualPrayerTme: manualMode,
      manualCity: prefs.getString(AppConstants.saveCityName),
      date: date,
      applyResult: false,
    );
  }

  Future<PrayerTimeModel?> fetchPrayerTime({
    bool reload = true,
    bool isManualPrayerTme = false,
    String? manualCity,
    DateTime? date,
    bool applyResult = true,
  }) async {
    try {
      await loadPrayerTimeSettings();
      var revision = _calculationRevision;
      if (reload) isprayerTimeLoading(true);

      SharedPreferences prefs = await SharedPreferences.getInstance();

      await BuiltInCities.addMissingCoordinates(prefs);
      // A manually selected city that has saved coordinates (from the online
      // city search) is sent in "automatic" mode with the city coordinates,
      // so prayer times are computed on the fly for that exact location.
      final savedCity = prefs.getString(AppConstants.saveCityName);
      final cityLat = prefs.getDouble(AppConstants.manualCityLat);
      final cityLng = prefs.getDouble(AppConstants.manualCityLng);
      final bool useManualCityCoords =
          isManualPrayerTme &&
          manualCity != null &&
          manualCity == savedCity &&
          cityLat != null &&
          cityLng != null;

      // Geolocator is not implemented on every platform (e.g. Linux
      // desktop): fall back to the manually selected city in that case.
      Position? position;
      double? fallbackLatitude;
      double? fallbackLongitude;
      if (isManualPrayerTme) {
        // Neither a saved city nor a manually maintained timetable needs GPS.
      } else if (isGeolocatorSupported) {
        try {
          position = await _resolvePosition();
        } catch (_) {
          fallbackLatitude = prefs.getDouble(_automaticLatitudeKey);
          fallbackLongitude = prefs.getDouble(_automaticLongitudeKey);
          if (fallbackLatitude == null || fallbackLongitude == null) rethrow;
        }
      } else {
        isManualPrayerTme = true;
        manualCity ??= savedCity;
      }

      isManualPrayerTime.value = isManualPrayerTme;

      // Save the prayer time type to SharedPreferences
      await prefs.setBool(
        AppConstants.IS_MANUAL_PRAYER_TIME,
        isManualPrayerTme,
      );

      saveLocalStoreCity = prefs.getString(AppConstants.saveCityName);
      saveAddress.value = prefs.getString(AppConstants.saveCityName) ?? "";
      if (position != null) {
        await _cacheAutomaticLocation(prefs, position);
        if (kDebugMode) {
          print("Address: ${currentAddress.value}");
        }
      } else if (!useManualCityCoords) {
        currentAddress.value =
            prefs.getString(_automaticCityKey) ?? currentAddress.value;
      }
      if (revision != _calculationRevision) return null;
      final resolve = _methodWrites.then(
        (_) => _loadCalculationSettings(manualLocation: isManualPrayerTme),
      );
      _methodWrites = resolve.catchError((Object _) {});
      await resolve;
      revision = _calculationRevision;
      final requestedDate = date ?? DateTime.now();
      final formattedDate = DateFormat('yyyy-MM-dd').format(requestedDate);

      var lat = useManualCityCoords
          ? cityLat
          : position?.latitude ?? fallbackLatitude ?? '';
      var lng = useManualCityCoords
          ? cityLng
          : position?.longitude ?? fallbackLongitude ?? '';
      var prayerMethod = _selectedCalculationMethod;
      var school = _selectedPrayerMadhab;
      var timezone = await PrayerTimeZones.refreshDeviceZone();

      final requestBody = <String, dynamic>{
        "type": (isManualPrayerTme && !useManualCityCoords)
            ? "manual"
            : "automatic",
        "date": formattedDate,
        "city": isManualPrayerTme ? manualCity ?? "" : currentAddress.value,
        "lat": "$lat",
        "lng": "$lng",
        "prayer_method": "$prayerMethod",
        "school": "$school",
        "timezone": timezone,
      };
      if (revision == _calculationRevision) {
        _lastPrayerTimeRequestTemplate = Map<String, dynamic>.from(requestBody)
          ..remove('date');
      }
      final model = await _loadPrayerTime(prefs, requestBody);
      if (model != null && applyResult && revision == _calculationRevision) {
        prayerTimeModel = model;
        if (_isToday(requestedDate)) {
          prayerNameAndTimes();
        }
        if (_isToday(requestedDate) && Get.isRegistered<ThemeController>()) {
          await Get.find<ThemeController>().updateDaylightTimes(
            prayerTimeModel?.data?.sunrise,
            prayerTimeModel?.data?.maghribStart,
          );
        }
      }
      return model;
    } catch (e) {
      if (kDebugMode) {
        print("Error fetching data: $e");
      }
      return null;
    } finally {
      if (reload) isprayerTimeLoading(false);
      update();
    }
  }

  static DateTime? _parsePrayerClock(String? clock) {
    if (clock == null) return null;
    final trimmed = clock.trim();
    final match = RegExp(
      r'^(\d{1,2}):(\d{2})(?::(\d{2}))?$',
    ).firstMatch(trimmed);
    if (match == null) return null;
    final hour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    final second = match.group(3) != null ? int.tryParse(match.group(3)!) : 0;
    if (hour == null ||
        minute == null ||
        second == null ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59 ||
        second < 0 ||
        second > 59) {
      return null;
    }
    return DateTime(2000, 1, 1, hour, minute, second);
  }

  // Get Prayer Owakt Function
  void prayerNameAndTimes() {
    final data = prayerTimeModel?.data;
    if (data == null) return;
    final apiwaktTime = PrayerTimeAdjustmentController.adjustedDay(data);
    if (apiwaktTime == null) return;

    final now = DateTime.now();
    final finalCurrentTime = DateTime(
      2000,
      1,
      1,
      now.hour,
      now.minute,
      now.second,
    );
    final fajr = _parsePrayerClock(apiwaktTime.fajrStart);
    final sunrise = _parsePrayerClock(apiwaktTime.sunrise);
    final zuhr = _parsePrayerClock(apiwaktTime.zuhrStart);
    final asr = _parsePrayerClock(apiwaktTime.asrStart);
    final maghrib = _parsePrayerClock(apiwaktTime.maghribStart);
    var isha = _parsePrayerClock(apiwaktTime.ishaStart);
    if (isha != null && maghrib != null && isha.isBefore(maghrib)) {
      isha = isha.add(const Duration(days: 1));
    }

    if (fajr != null && finalCurrentTime.isBefore(fajr)) {
      currentWaqtName.value = "fajr".tr;
      currentWaktTime.value = apiwaktTime.fajrStart!;
    } else if (sunrise != null && finalCurrentTime.isBefore(sunrise)) {
      currentWaqtName.value = "sunrise".tr;
      currentWaktTime.value = apiwaktTime.sunrise!;
    } else if (zuhr != null && finalCurrentTime.isBefore(zuhr)) {
      currentWaqtName.value = now.weekday == DateTime.friday
          ? "jumuah".tr
          : "dhuhr".tr;
      currentWaktTime.value = apiwaktTime.zuhrStart!;
    } else if (asr != null && finalCurrentTime.isBefore(asr)) {
      currentWaqtName.value = "asr".tr;
      currentWaktTime.value = apiwaktTime.asrStart!;
    } else if (maghrib != null && finalCurrentTime.isBefore(maghrib)) {
      currentWaqtName.value = "magrib".tr;
      currentWaktTime.value = apiwaktTime.maghribStart!;
    } else if (isha != null && finalCurrentTime.isBefore(isha)) {
      currentWaqtName.value = "isha".tr;
      currentWaktTime.value = apiwaktTime.ishaStart!;
    } else if (fajr != null) {
      currentWaqtName.value = "fajr".tr;
      currentWaktTime.value = apiwaktTime.fajrStart!;
    }
  }

  RxBool isCityListLoading = false.obs;

  RxList<CitySuggestionModel> citySuggestions = <CitySuggestionModel>[].obs;
  Timer? _citySearchDebounce;
  int _citySearchGeneration = 0;

  @override
  void onClose() {
    _citySearchDebounce?.cancel();
    _citySearchGeneration++;
    citySearchController.dispose();
    super.onClose();
  }

  /// Debounced entry point called from the search field.
  void onCitySearchChanged(String query) {
    search.value = query;
    _citySearchDebounce?.cancel();
    final generation = ++_citySearchGeneration;
    if (query.trim().length < 2) {
      citySuggestions.clear();
      isCityListLoading(false);
      return;
    }
    _citySearchDebounce = Timer(
      const Duration(milliseconds: 150),
      () => unawaited(_searchCities(query.trim(), generation)),
    );
  }

  /// The cities shipped with the app answer at once, without a connection.
  /// Only a place they do not have is searched online.
  Future<void> _searchCities(String query, int generation) async {
    bool current() => !isClosed && generation == _citySearchGeneration;
    try {
      isCityListLoading(citySuggestions.isEmpty);
      final cities = await CityLibrary.search(
        query,
        language: Get.locale?.languageCode ?? 'en',
      );
      if (!current()) return;
      citySuggestions.value = cities;
      if (cities.isNotEmpty) return;
      isCityListLoading(true);
      // Wait for a pause in typing before asking OpenStreetMap.
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (!current()) return;
      final places = await _searchPlacesOnline(query);
      if (current()) citySuggestions.value = places;
    } catch (error) {
      if (kDebugMode) debugPrint('City search unavailable: $error');
    } finally {
      if (current()) isCityListLoading(false);
    }
  }

  /// Villages and other small places, from Nominatim (OpenStreetMap).
  Future<List<CitySuggestionModel>> _searchPlacesOnline(String query) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': query,
      'format': 'jsonv2',
      'limit': '8',
      'addressdetails': '1',
      'accept-language': Get.locale?.languageCode ?? 'en',
    });
    final response = await appHttpClient
        .get(
          uri,
          headers: const {'User-Agent': 'SalaTime/1.0 (contact@salatime.net)'},
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) return const [];
    return (jsonDecode(response.body) as List)
        .whereType<Map<String, dynamic>>()
        .map(CitySuggestionModel.fromJson)
        .where((city) => city.name.isNotEmpty)
        .toList();
  }

  // 12 or 24 hour format

  RxBool is24HourFormat = true.obs;

  Future<void> loadSwitchValue() async {
    final prefs = await SharedPreferences.getInstance();
    is24HourFormat.value = prefs.getBool('is24HrFormat') ?? true;
  }

  Future<void> updateSwitchValue(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('is24HrFormat', value);
    is24HourFormat.value = value;
  }
}
