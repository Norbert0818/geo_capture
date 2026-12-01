import 'dart:async';

import '../../core/api/api_client.dart';
import '../../core/models/session_user.dart';
import 'auth_repository.dart';

abstract interface class OfflineSessionStore {
  Future<SessionUser?> read();
  Future<void> write(SessionUser? user);
}

/// Cached identities grant access to local drafts only. Every API still
/// authenticates its own requests; cached roles never grant admin access.
class OfflineAuthRepository implements AuthRepository {
  OfflineAuthRepository(
      this.remote,
      this.store, {
        required this.clearCookies,
        this.restoreTimeout = const Duration(seconds: 2),
      });
  final AuthRepository remote;
  final OfflineSessionStore store;
  final Future<void> Function() clearCookies;
  final Duration restoreTimeout;
  bool offline = false;

  @override
  Future<SessionUser?> restoreSession() async {
    final cached = await store.read();
    offline = false;
    try {
      final user = cached == null
          ? await remote.restoreSession()
          : await remote.restoreSession().timeout(restoreTimeout);
      await store.write(user?.mustChangePassword == false ? user : null);
      return user;
    } catch (error) {
      final unavailable =
          error is TimeoutException ||
              error is ApiException && error.code == 'service_unavailable';
      if (!unavailable) {
        await store.write(null);
        await clearCookies();
        rethrow;
      }
      if (cached == null) rethrow;
      offline = true;
      return SessionUser(
        id: cached.id,
        username: cached.username,
        mustChangePassword: false,
        roles: const [],
      );
    }
  }

  Future<SessionUser> _remember(Future<SessionUser> action) async {
    final user = await action;
    await store.write(user.mustChangePassword ? null : user);
    offline = false;
    return user;
  }

  @override
  Future<SessionUser> signIn(String username, String password) =>
      _remember(remote.signIn(username, password));
  @override
  Future<SessionUser> changePassword(String newPassword) =>
      _remember(remote.changePassword(newPassword));

  @override
  Future<void> signOut() async {
    await store.write(null);
    try {
      await remote.signOut();
    } on ApiException catch (error) {
      if (error.code != 'service_unavailable' &&
          error.code != 'session_expired') {
        rethrow;
      }
    } finally {
      await clearCookies();
      offline = false;
    }
  }

  @override
  void dispose() => remote.dispose();
}