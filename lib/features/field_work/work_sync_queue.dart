import 'dart:async';

import 'package:flutter/foundation.dart';

import 'work_controller.dart';
import 'work_repository.dart';
import 'work_storage.dart';
import 'work_upload_state.dart';

/// Only frozen, previously approved uploads are eligible. Unsent drafts stay local.
class WorkSyncQueue extends ChangeNotifier {
  WorkSyncQueue({
    required this.store,
    required this.repository,
    this.policy = const WorkRetryPolicy(),
    DateTime Function()? clock,
    Timer Function(Duration, void Function())? schedule,
  }) : _clock = clock ?? DateTime.now,
        _schedule = schedule ?? ((delay, callback) => Timer(delay, callback));
  final WorkDraftStore store;
  final WorkRepository repository;
  final WorkRetryPolicy policy;
  final DateTime Function() _clock;
  final Timer Function(Duration, void Function()) _schedule;
  final _reserved = <String>{}, _blocked = <String>{};
  final _retryAt = <String, DateTime>{};
  final _attempts = <String, int>{};
  final states = <String, WorkUploadState>{};
  final errors = <String, String>{};
  Timer? _wake;
  Future<void>? _work;
  bool _disposed = false, _foreground = true, _again = false;
  String? activeId;
  int completed = 0, revision = 0;

  bool reserve(String id) {
    if (_disposed || activeId == id) return false;
    _reserved.add(id);
    return true;
  }

  void release(String id) {
    _reserved.remove(id);
    _blocked.remove(id);
    unawaited(refresh());
  }

  void foreground(bool value) {
    _foreground = value;
    _wake?.cancel();
    if (value) unawaited(refresh());
  }

  void retryNow(String id) {
    _blocked.remove(id);
    _retryAt.remove(id);
    unawaited(refresh());
  }

  Future<void> refresh() {
    if (_disposed || !_foreground) return Future.value();
    _again = true;
    return _work ??= _drain().whenComplete(() => _work = null);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _drain() async {
    _wake?.cancel();
    try {
      do {
        _again = false;
        final drafts = await store.readAll();
        if (_disposed || !_foreground) return;
        final pending = drafts
            .where(
              (draft) =>
          draft.pendingChangeId != null &&
              !_reserved.contains(draft.id) &&
              !_blocked.contains(draft.id),
        )
            .toList();
        final now = _clock();
        final eligible = pending
            .where((draft) => !(_retryAt[draft.id]?.isAfter(now) ?? false))
            .toList();
        if (eligible.isEmpty) {
          if (_again) continue;
          final dates =
          pending.map((d) => _retryAt[d.id]).whereType<DateTime>().toList()
            ..sort();
          if (dates.isNotEmpty) {
            final wait = dates.first.difference(now);
            _wake = _schedule(wait.isNegative ? Duration.zero : wait, () {
              unawaited(refresh());
            });
          }
          return;
        }
        final draft = eligible.first;
        activeId = draft.id;
        final attempt = (_attempts[draft.id] ?? 0) + 1;
        _attempts[draft.id] = attempt;
        final controller = WorkController(
          draft: draft,
          store: store,
          repository: repository,
        );
        void changed() {
          final p = controller.progress;
          states[draft.id] = WorkUploadState(
            phase: p.phase,
            sent: p.sent,
            total: p.total,
            attempt: attempt,
            serverConfirmed: p.serverConfirmed,
          );
          if (controller.error != null) errors[draft.id] = controller.error!;
          _notify();
        }

        controller.addListener(changed);
        errors.remove(draft.id);
        try {
          final result = await controller.upload();
          if (result != null) {
            completed++;
            _retryAt.remove(draft.id);
            errors.remove(draft.id);
          } else if (policy.transient(controller.lastFailure)) {
            final at = _clock().add(policy.delay(attempt));
            _retryAt[draft.id] = at;
            states[draft.id] = WorkUploadState(
              phase: WorkUploadPhase.waiting,
              attempt: attempt,
              retryAt: at,
            );
          } else {
            _blocked.add(draft.id);
          }
        } finally {
          controller.removeListener(changed);
          controller.dispose();
          activeId = null;
          revision++;
          _notify();
        }
        _again = true;
      } while (_again && !_disposed && _foreground);
    } catch (_) {
      // A storage failure never authorizes sending an unverified local snapshot.
      activeId = null;
      revision++;
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _wake?.cancel();
    super.dispose();
  }
}