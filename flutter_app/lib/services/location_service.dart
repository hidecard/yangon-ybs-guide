import 'package:geolocator/geolocator.dart';

import '../util/app_log.dart' show logError;

/// Thin wrapper over geolocator for one-shot and streaming positions.
class LocationService {
  LocationService._();
  static final LocationService instance = LocationService._();

  /// Whether the device location (GPS) toggle is on.
  Future<bool> isServiceEnabled() async {
    try {
      return await Geolocator.isLocationServiceEnabled();
    } catch (e, st) {
      logError('LocationService.isServiceEnabled', e, st);
      return false;
    }
  }

  /// Opens the system location settings so the user can turn GPS on.
  /// Android does not allow apps to toggle GPS directly.
  Future<bool> openLocationSettings() async {
    try {
      return await Geolocator.openLocationSettings();
    } catch (e, st) {
      logError('LocationService.openLocationSettings', e, st);
      return false;
    }
  }

  Future<bool> ensurePermission() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return false;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return false;
      }
      return true;
    } catch (e, st) {
      logError('LocationService.ensurePermission', e, st);
      // Permission APIs can fail on emulators and restricted devices. Location
      // is optional, so callers should receive a safe denial instead of a
      // platform exception that can take down the screen.
      return false;
    }
  }

  Future<Position?> currentPosition() async {
    if (!await ensurePermission()) return null;
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
    } catch (e, st) {
      logError('LocationService.currentPosition', e, st);
      return null;
    }
  }

  Stream<Position> watchPosition() {
    return Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
      ),
    );
  }
}
