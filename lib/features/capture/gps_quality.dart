import '../../core/models/photo_location.dart';

// Accuracy is a quality indicator, not a requirement to stand still.
// Always use a recent measurement, never an older "best" fix from another pole.
const captureGpsPolicy = GpsQualityPolicy(
  targetAccuracyMeters: 5,
  requiredGoodFixes: 1,
  maxFixAgeSeconds: 10,
  firstFixTimeoutSeconds: 30,
);

class GpsQualityPolicy {
  const GpsQualityPolicy({
    this.targetAccuracyMeters = 5,
    this.requiredGoodFixes = 1,
    this.maxFixAgeSeconds = 10,
    this.firstFixTimeoutSeconds = 30,
    this.futureToleranceSeconds = 1,
    this.requireTargetAccuracy = false,
  }) : assert(
  targetAccuracyMeters > 0 && targetAccuracyMeters < double.infinity,
  ),
        assert(requiredGoodFixes > 0),
        assert(maxFixAgeSeconds > 0),
        assert(firstFixTimeoutSeconds > 0),
        assert(futureToleranceSeconds >= 0);

  final double targetAccuracyMeters;
  final int requiredGoodFixes;
  final int maxFixAgeSeconds;
  final int firstFixTimeoutSeconds;
  final int futureToleranceSeconds;
  final bool requireTargetAccuracy;

  Duration get maxAge => Duration(seconds: maxFixAgeSeconds);

  bool isFresh(PhotoLocation location, DateTime now) =>
      now.toUtc().difference(location.measuredAtUtc) <= maxAge &&
          location.measuredAtUtc.difference(now.toUtc()) <=
              Duration(seconds: futureToleranceSeconds);

  bool meetsTarget(PhotoLocation location, DateTime now) =>
      isFresh(location, now) &&
          location.accuracyMeters > 0 &&
          location.accuracyMeters <= targetAccuracyMeters;

  bool accepts(PhotoLocation location, DateTime now) =>
      isFresh(location, now) &&
          location.accuracyMeters > 0 &&
          (!requireTargetAccuracy ||
              location.accuracyMeters <= targetAccuracyMeters);
}

enum GpsStatus {
  stopped,
  searching,
  stabilizing,
  ready,
  weak,
  stale,
  approximate,
  denied,
  disabled,
  unavailable,
}