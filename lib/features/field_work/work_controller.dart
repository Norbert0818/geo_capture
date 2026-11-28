import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/api/api_client.dart';

import 'work_models.dart';
import 'work_repository.dart';
import 'work_storage.dart';
import 'work_upload_state.dart';

class WorkController extends ChangeNotifier {
  WorkController({
    required WorkDraft draft,
    required this.store,
    required this.repository,
    String Function()? newId,
    DateTime Function()? clock,
    Timer Function(Duration, void Function())? schedule,
    this.retryPolicy = const WorkRetryPolicy(),
  }) : _draft = draft,
        _newId = newId ?? const Uuid().v4,
        _clock = clock ?? DateTime.now,
        _schedule = schedule ?? ((delay, action) => Timer(delay, action));
  final WorkDraftStore store;
  final WorkRepository repository;
  final String Function() _newId;
  final DateTime Function() _clock;
  final Timer Function(Duration, void Function()) _schedule;
  final WorkRetryPolicy retryPolicy;
  Timer? _retry;
  bool _automatic = false, _foreground = true;
  int _attempt = 0;
  Object? lastFailure;
  WorkDetails? _acknowledged;
  WorkDetails? uploaded;
  WorkUploadState progress = const WorkUploadState();
  WorkDraft _draft;
  WorkDraft get draft => _draft;
  bool busy = false, saving = false, _disposed = false;
  String? error;
  Future<void> _writes = Future<void>.value();
  int _pendingWrites = 0;
  bool _localFailure = false;
  bool get locked => busy || draft.pendingChangeId != null;

  void automaticRetry(bool enabled) {
    _automatic = enabled;
    _retry?.cancel();
    if (enabled) _planRetry(immediate: true);
  }

  void foreground(bool value) {
    _foreground = value;
    _retry?.cancel();
    if (value) _planRetry(immediate: true);
  }

  void _planRetry({bool immediate = false}) {
    _retry?.cancel();
    if (!_automatic ||
        _disposed ||
        busy ||
        uploaded != null ||
        _localFailure ||
        _draft.pendingChangeId == null ||
        (lastFailure != null && !retryPolicy.transient(lastFailure))) {
      return;
    }
    final delay = immediate ? Duration.zero : retryPolicy.delay(_attempt);
    progress = WorkUploadState(
      phase: WorkUploadPhase.waiting,
      attempt: _attempt,
      retryAt: _foreground ? _clock().add(delay) : null,
    );
    _notify();
    if (_foreground) {
      _retry = _schedule(delay, () {
        unawaited(upload());
      });
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> update(WorkDocument document, {String? reason}) {
    if (locked || _disposed) return Future.value();
    _draft = _draft.copyWith(document: document, reason: reason);
    return persist();
  }

  Future<void> persist() {
    final snapshot = _draft;
    _pendingWrites++;
    saving = true;
    _notify();
    _writes = _writes.then((_) async {
      if (_disposed) return;
      try {
        final revision = await store.write(
          snapshot.copyWith(localRevision: _draft.localRevision),
        );
        _draft = _draft.copyWith(localRevision: revision);
        _localFailure = false;
        error = null;
      } catch (failure) {
        _localFailure = true;
        error = failure.toString().contains('work_local_conflict')
            ? 'work_local_conflict'
            : 'work_local_save_failed';
      } finally {
        _pendingWrites--;
        saving = _pendingWrites > 0;
        _notify();
      }
    });
    return _writes;
  }

  Future<WorkDetails?> upload() async {
    if (uploaded != null) return uploaded;
    if (busy || _disposed) return null;
    _retry?.cancel();
    busy = true;
    _attempt++;
    progress = WorkUploadState(
      phase: WorkUploadPhase.preparing,
      attempt: _attempt,
      serverConfirmed: _acknowledged != null,
    );
    _notify();
    try {
      await _writes;
      if (_acknowledged == null &&
          (_localFailure ||
              !_draft.document.readyToSave ||
              (_draft.expectedVersion != null &&
                  _draft.reason.trim().length < 3))) {
        error ??= 'work_invalid_manifest';
        progress = WorkUploadState(
          phase: WorkUploadPhase.failed,
          attempt: _attempt,
        );
        return null;
      }
      error = null;
      lastFailure = null;
      if (_draft.pendingChangeId == null) {
        _draft = _draft.copyWith(pendingChangeId: _newId());
        try {
          final revision = await store.write(_draft);
          _draft = _draft.copyWith(localRevision: revision);
        } catch (_) {
          _localFailure = true;
          error = 'work_local_save_failed';
          progress = WorkUploadState(
            phase: WorkUploadPhase.failed,
            attempt: _attempt,
          );
          return null;
        }
      }
      final frozen = _draft;
      final sendAttempt = _attempt;
      void sent(int bytes, int total) {
        if (_disposed ||
            !busy ||
            sendAttempt != _attempt ||
            _acknowledged != null) {
          return;
        }
        final normalized = bytes < 0 ? 0 : bytes;
        final previous = progress.sent;
        final current = normalized < previous ? previous : normalized;
        progress = WorkUploadState(
          phase: total > 0 && current >= total
              ? WorkUploadPhase.confirming
              : WorkUploadPhase.sending,
          sent: total > 0 ? current.clamp(0, total).toInt() : current,
          total: total > 0 ? total : 0,
          attempt: _attempt,
        );
        _notify();
      }

      final transport = repository;
      final result =
          _acknowledged ??
              (transport is ProgressWorkRepository
                  ? await transport.saveWithProgress(frozen, sent)
                  : await repository.save(frozen));
      if (result.id != frozen.id ||
          result.version.isEmpty ||
          result.revision < 1 ||
          jsonEncode(result.document.toJson()) !=
              jsonEncode(frozen.document.toJson())) {
        throw StateError('work_invalid_acknowledgement');
      }
      _acknowledged = result;
      progress = WorkUploadState(
        phase: WorkUploadPhase.confirming,
        attempt: _attempt,
        serverConfirmed: true,
        sent: progress.sent,
        total: progress.total,
      );
      _notify();
      await store.remove(_draft);
      uploaded = result;
      progress = WorkUploadState(
        phase: WorkUploadPhase.uploaded,
        attempt: _attempt,
        serverConfirmed: true,
        sent: progress.total,
        total: progress.total,
      );
      return result;
    } catch (failure) {
      lastFailure = failure;
      error = _acknowledged != null
          ? 'work_local_cleanup_failed'
          : failure.toString();
      progress = WorkUploadState(
        phase: WorkUploadPhase.failed,
        attempt: _attempt,
        sent: progress.sent,
        total: progress.total,
        serverConfirmed: _acknowledged != null,
      );
      if (failure is ApiException &&
          failure.code.startsWith('work_') &&
          (failure.statusCode == 400 || failure.statusCode == 413)) {
        // A definite validation rejection did not commit a revision; editing is safe.
        _draft = WorkDraft(
          id: _draft.id,
          document: _draft.document,
          expectedVersion: _draft.expectedVersion,
          reason: _draft.reason,
          localRevision: _draft.localRevision,
        );
        try {
          _draft = _draft.copyWith(localRevision: await store.write(_draft));
        } catch (_) {
          _localFailure = true;
          error = 'work_local_save_failed';
        }
      }
      return null;
    } finally {
      busy = false;
      _notify();
      _planRetry();
    }
  }

  Future<bool> reloadSaved() async {
    await _writes;
    final latest = (await store.readAll()).where(
          (value) => value.id == _draft.id,
    );
    if (latest.isEmpty) return false;
    _draft = latest.first;
    _localFailure = false;
    error = null;
    lastFailure = null;
    _acknowledged = null;
    progress = const WorkUploadState();
    _notify();
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    super.dispose();
  }
}