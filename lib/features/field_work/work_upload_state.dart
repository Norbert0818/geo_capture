import 'dart:math' as math;

import '../../core/api/api_client.dart';

typedef WorkSendProgress = void Function(int sent, int total);

enum WorkUploadPhase {
  local,
  preparing,
  sending,
  confirming,
  waiting,
  failed,
  uploaded,
}

class WorkUploadState {
  const WorkUploadState({
    this.phase = WorkUploadPhase.local,
    this.sent = 0,
    this.total = 0,
    this.attempt = 0,
    this.retryAt,
    this.serverConfirmed = false,
  });
  final WorkUploadPhase phase;
  final int sent, total, attempt;
  final DateTime? retryAt;
  final bool serverConfirmed;
  double? get fraction => phase == WorkUploadPhase.uploaded
      ? 1
      : total <= 0
      ? null
      : (sent / total).clamp(0, .99);
  int? get percent => fraction == null ? null : (fraction! * 100).floor();
}

class WorkRetryPolicy {
  const WorkRetryPolicy({
    this.firstDelay = const Duration(seconds: 5),
    this.maxDelay = const Duration(seconds: 30),
  });
  final Duration firstDelay, maxDelay;
  bool transient(Object? error) {
    if (error is! ApiException) return false;
    final status = error.statusCode;
    return (status == null && error.code == 'service_unavailable') ||
        status == 408 ||
        status == 429 ||
        (status != null && status >= 500 && status <= 599);
  }

  Duration delay(int attempt) => Duration(
    milliseconds: math
        .min(
      maxDelay.inMilliseconds,
      firstDelay.inMilliseconds * math.pow(2, (attempt - 1).clamp(0, 20)),
    )
        .toInt(),
  );
}