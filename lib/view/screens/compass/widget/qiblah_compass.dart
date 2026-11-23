// ignore_for_file: library_private_types_in_public_api, deprecated_member_use

import 'package:flutter/material.dart';
import 'qibla_dial_view.dart';
import 'package:flutter_compass_v2/flutter_compass_v2.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:salatime/helper/location_helper.dart';
import 'package:salatime/helper/qiblah_helper.dart';
import 'package:salatime/shimmer/all_shimmer_loder.dart';

class QiblahCompassWidget extends StatefulWidget {
  final bool isActive;

  const QiblahCompassWidget({super.key, this.isActive = true});

  @override
  State<QiblahCompassWidget> createState() => _QiblahCompassWidgetState();
}

class _QiblahCompassWidgetState extends State<QiblahCompassWidget> {
  double _previousDevice = 0;
  double _previousQiblah = 0;

  Stream<_QiblahReading>? _qiblahStream;
  int _streamRevision = 0;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _qiblahStream = _createQiblahStream(++_streamRevision);
    }
  }

  @override
  void didUpdateWidget(covariant QiblahCompassWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive == widget.isActive) return;
    final revision = ++_streamRevision;
    _qiblahStream = widget.isActive ? _createQiblahStream(revision) : null;
  }

  @override
  void dispose() {
    _streamRevision++;
    super.dispose();
  }

  bool _isCurrentStream(int revision) =>
      mounted && widget.isActive && revision == _streamRevision;

  /// The flutter_qiblah singleton stream can get stuck forever (created once
  /// in an error state, or the underlying
  /// [Geolocator.getPositionStream] never emits on some devices). Build our own
  /// stream instead: one position fix + live compass events.
  Stream<_QiblahReading> _createQiblahStream(int revision) async* {
    if (!isGeolocatorSupported) {
      throw StateError('location_not_available');
    }

    late final Position position;
    try {
      position = await _getBestAvailablePosition();
    } catch (_) {
      // An async generator can forward a failed await to its zone after its
      // listener is cancelled. Preserve errors for the current screen only.
      if (!_isCurrentStream(revision)) return;
      rethrow;
    }
    if (!_isCurrentStream(revision)) return;
    final qiblahBearing = QiblahHelper.bearingFromTrueNorth(
      position.latitude,
      position.longitude,
    );
    final declination = await QiblahHelper.magneticDeclination(
      latitude: position.latitude,
      longitude: position.longitude,
      altitude: position.altitude,
      measuredAt: position.timestamp,
    );
    if (!_isCurrentStream(revision)) return;

    final events = FlutterCompass.events;
    if (events == null) {
      throw StateError('compass_not_available');
    }

    DateTime? lastEmission;
    double? lastHeading;
    await for (final event in events) {
      final magneticHeading = event.heading;
      if (magneticHeading == null || !magneticHeading.isFinite) continue;

      final trueHeading = QiblahHelper.normalizeDegrees(
        magneticHeading + declination,
      );
      final now = DateTime.now();
      final elapsed = lastEmission == null
          ? const Duration(days: 1)
          : now.difference(lastEmission);
      final delta = lastHeading == null
          ? 360.0
          : (((trueHeading - lastHeading + 540) % 360) - 180).abs();

      // Android can emit around 30 readings/second. Limiting UI updates keeps
      // the compass responsive without rebuilding the full widget every tick.
      if (elapsed < const Duration(milliseconds: 50) ||
          (delta < 0.5 && elapsed < const Duration(milliseconds: 200))) {
        continue;
      }

      lastEmission = now;
      lastHeading = trueHeading;
      yield _QiblahReading(
        trueHeading: trueHeading,
        qiblahBearing: qiblahBearing,
        clockwiseAngle: QiblahHelper.clockwiseAngleToQiblah(
          trueHeading: trueHeading,
          qiblahBearing: qiblahBearing,
        ),
      );
    }
  }

  Future<Position> _getBestAvailablePosition() async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
    } catch (_) {
      final lastKnownPosition = await Geolocator.getLastKnownPosition();
      if (lastKnownPosition != null) return lastKnownPosition;
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<_QiblahReading>(
      stream: _qiblahStream,
      builder: (_, snapshot) {
        if (snapshot.hasError) {
          final error = snapshot.error;
          final messageKey =
              error is StateError && error.message == 'compass_not_available'
              ? 'our_compass_not_support_in_your_device'
              : 'travel_location_error';
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              child: Text(messageKey.tr, textAlign: TextAlign.center),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const QuiblaeShimmerScreen();
        }

        final qiblahDirection = snapshot.data!;
        double deviceAngle = _normalizeAngle(
          qiblahDirection.trueHeading,
          _previousDevice,
        );
        double qiblahAngle = _normalizeAngle(
          qiblahDirection.clockwiseAngle,
          _previousQiblah,
        );

        _previousDevice = deviceAngle;
        _previousQiblah = qiblahAngle;

        return QiblaDialView(
          heading: qiblahDirection.trueHeading,
          bearing: qiblahDirection.qiblahBearing,
          deviceAngle: deviceAngle,
          needleAngle: qiblahAngle,
        );
      },
    );
  }

  double _normalizeAngle(double current, double previous) {
    return previous + (current - previous + 540) % 360 - 180;
  }
}

class _QiblahReading {
  final double trueHeading;
  final double qiblahBearing;
  final double clockwiseAngle;

  const _QiblahReading({
    required this.trueHeading,
    required this.qiblahBearing,
    required this.clockwiseAngle,
  });
}
