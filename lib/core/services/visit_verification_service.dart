import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:geoclue/geoclue.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

class CapturedGpsData {
  const CapturedGpsData({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.capturedAt,
    required this.address,
  });

  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime capturedAt;
  final String address;
}

class VisitCaptureException implements Exception {
  VisitCaptureException(this.message, {this.isPermissionDenied = false});

  final String message;
  final bool isPermissionDenied;

  @override
  String toString() => message;
}

abstract class LocationCaptureAdapter {
  Future<CapturedGpsData> captureCurrentLocation();
}

abstract class SelfieCaptureAdapter {
  Future<Uint8List?> captureFrontCameraSelfie();
}

class GeolocatorAdapter implements LocationCaptureAdapter {
  @override
  Future<CapturedGpsData> captureCurrentLocation() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS) {
      throw VisitCaptureException(
        'Location verification is unavailable in this desktop app. Open SmartMeet in a supported browser or on a mobile device to check in.',
      );
    }
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw VisitCaptureException(
        !kIsWeb && defaultTargetPlatform == TargetPlatform.linux
            ? 'Location is off. Enable Location Services in your desktop privacy settings, then retry.'
            : 'Location services are disabled. Enable GPS to verify your visit.',
      );
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux) {
      return _captureLinuxLocation();
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw VisitCaptureException(
        'Foreground location permission is required to record visit coordinates.',
        isPermissionDenied: true,
      );
    }

    Position position;
    try {
      position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
    } on TimeoutException {
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 10),
          ),
        );
      } on TimeoutException {
        final lastKnown = kIsWeb
            ? null
            : await Geolocator.getLastKnownPosition();
        if (lastKnown == null) rethrow;
        position = lastKnown;
      }
    }

    var address = '';
    if (!kIsWeb && defaultTargetPlatform != TargetPlatform.linux) {
      try {
        final placemarks = await Geocoding().placemarkFromCoordinates(
          position.latitude,
          position.longitude,
        );
        if (placemarks.isNotEmpty) {
          final p = placemarks.first;
          address = [
            p.street,
            p.subLocality,
            p.locality,
            p.administrativeArea,
          ].whereType<String>().where((e) => e.trim().isNotEmpty).join(', ');
        }
      } catch (_) {}
    }

    return CapturedGpsData(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracyMeters: position.accuracy,
      capturedAt: DateTime.now(),
      address: address,
    );
  }

  Future<CapturedGpsData> _captureLinuxLocation() async {
    final manager = GeoClueManager();
    GeoClueClient? client;
    try {
      await manager.connect().timeout(const Duration(seconds: 10));
      client = await manager.getClient().timeout(const Duration(seconds: 10));
      await client.setDesktopId('my_own_follow');
      await client.setRequestedAccuracyLevel(GeoClueAccuracyLevel.exact);
      await client.start().timeout(const Duration(seconds: 20));
      final location = client.location ??
          await client.locationUpdated.first.timeout(const Duration(seconds: 30));
      final measuredAt = location.timestamp;
      if (measuredAt == null ||
          DateTime.now().difference(measuredAt).abs() > const Duration(minutes: 5) ||
          !location.accuracy.isFinite || location.accuracy < 0) {
        throw VisitCaptureException('A fresh location is unavailable. Check location access and retry.');
      }
      return CapturedGpsData(
        latitude: location.latitude,
        longitude: location.longitude,
        accuracyMeters: location.accuracy,
        capturedAt: measuredAt,
        address: '',
      );
    } on TimeoutException {
      throw VisitCaptureException('Location timed out. Allow location access and check that your desktop location service has a working location source, then retry.');
    } on VisitCaptureException {
      rethrow;
    } catch (_) {
      throw VisitCaptureException('Unable to get desktop location. Allow SmartMeet location access in system settings and retry.');
    } finally {
      try { await client?.stop(); } catch (_) {}
      await manager.close();
    }
  }
}

class ImagePickerSelfieAdapter implements SelfieCaptureAdapter {
  final ImagePicker _picker = ImagePicker();
  bool _isPicking = false;

  @override
  Future<Uint8List?> captureFrontCameraSelfie() async {
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.macOS)) {
      throw VisitCaptureException(
        'Live camera capture is unavailable in this desktop app. Use a mobile device to check in.',
      );
    }
    if (_isPicking) return null;
    _isPicking = true;
    try {
      // Strictly use live camera capture with front camera; never gallery.
      final photo = await _picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.front,
        imageQuality: 75,
        maxWidth: 960,
        maxHeight: 960,
      );
      if (photo == null) {
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
          final lost = await _picker.retrieveLostData();
          if (!lost.isEmpty && lost.file != null) {
            final bytes = await lost.file!.readAsBytes();
            return bytes.isEmpty ? null : bytes;
          }
        }
        return null;
      }
      final bytes = await photo.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('permission') || msg.contains('denied')) {
        throw VisitCaptureException(
          'Camera permission was denied. Enable camera access to take a live check-in selfie.',
          isPermissionDenied: true,
        );
      }
      throw VisitCaptureException('Unable to capture selfie: $e');
    } finally {
      _isPicking = false;
    }
  }
}

class VisitVerificationService {
  VisitVerificationService({
    LocationCaptureAdapter? locationAdapter,
    SelfieCaptureAdapter? selfieAdapter,
  }) : _locationAdapter = locationAdapter ?? GeolocatorAdapter(),
       _selfieAdapter = selfieAdapter ?? ImagePickerSelfieAdapter(),
       hasCustomSelfieAdapter = selfieAdapter != null;

  final LocationCaptureAdapter _locationAdapter;
  final SelfieCaptureAdapter _selfieAdapter;
  final bool hasCustomSelfieAdapter;

  Future<CapturedGpsData> captureForegroundLocation() {
    return _locationAdapter.captureCurrentLocation();
  }

  Future<Uint8List?> captureLiveSelfie() {
    return _selfieAdapter.captureFrontCameraSelfie();
  }

  /// Compresses selfie image bytes off the main UI thread (on native) to prevent
  /// UI freezes or memory spikes during high-resolution captures.
  Future<Uint8List> compressSelfieBytes(Uint8List rawBytes) async {
    if (rawBytes.isEmpty) return rawBytes;
    try {
      final inTest = WidgetsBinding.instance.runtimeType
          .toString()
          .contains('TestWidgetsFlutterBinding');
      if (kIsWeb || inTest) {
        return _compressSelfieSync(rawBytes);
      }
      return await Isolate.run(() => _compressSelfieSync(rawBytes));
    } catch (_) {
      return rawBytes;
    }
  }

  static Uint8List _compressSelfieSync(Uint8List rawBytes) {
    try {
      final decoded = img.decodeImage(rawBytes);
      if (decoded == null) return rawBytes;
      final oriented = img.bakeOrientation(decoded);
      final resized = oriented.width > 960
          ? img.copyResize(oriented, width: 960)
          : oriented;
      return Uint8List.fromList(img.encodeJpg(resized, quality: 75));
    } catch (_) {
      return rawBytes;
    }
  }

  static Future<bool> openInGoogleMaps({
    required double latitude,
    required double longitude,
  }) async {
    final uri = Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=$latitude,$longitude',
    );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
