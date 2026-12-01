import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_capture/core/api/api_client.dart';
import 'package:geo_capture/core/models/session_user.dart';
import 'package:geo_capture/features/auth/auth_repository.dart';
import 'package:geo_capture/features/auth/offline_auth_repository.dart';

SessionUser profile({bool initial = false}) => SessionUser(
  id: 'worker-id',
  username: 'worker',
  mustChangePassword: initial,
  roles: ['Admin'],
);

class MemorySession implements OfflineSessionStore {
  SessionUser? value;
  @override
  Future<SessionUser?> read() async => value;
  @override
  Future<void> write(SessionUser? user) async {
    value = user;
  }
}

class RemoteSession implements AuthRepository {
  Object? failure;
  SessionUser? value = profile();
  Future<SessionUser?> Function()? restore;
  @override
  Future<SessionUser?> restoreSession() async {
    if (failure != null) throw failure!;
    return restore == null ? value : await restore!();
  }

  @override
  Future<SessionUser> signIn(String u, String p) async => value!;
  @override
  Future<SessionUser> changePassword(String p) async => value!;
  @override
  Future<void> signOut() async {
    if (failure != null) throw failure!;
  }

  @override
  void dispose() {}
}

void main() {
  late MemorySession cache;
  late RemoteSession remote;
  late OfflineAuthRepository auth;
  late int cleared;
  setUp(() {
    cache = MemorySession();
    remote = RemoteSession();
    cleared = 0;
    auth = OfflineAuthRepository(
      remote,
      cache,
      clearCookies: () async {
        cleared++;
      },
    );
  });
  test(
    'a completed online login authorizes later offline capture without cached admin powers',
        () async {
      await auth.signIn('worker', 'password');
      remote.failure = const ApiException('service_unavailable');
      final user = await auth.restoreSession();
      expect(user!.id, 'worker-id');
      expect(user.isAdmin, false);
      expect(auth.offline, true);
    },
  );
  test('first login must be online', () async {
    remote.failure = const ApiException('service_unavailable');
    await expectLater(auth.restoreSession(), throwsA(isA<ApiException>()));
  });
  test(
    'the first password change cannot be bypassed using offline capture',
        () async {
      remote.value = profile(initial: true);
      await auth.signIn('worker', 'password');
      expect(cache.value, null);
      remote.value = profile();
      await auth.changePassword('new password');
      expect(cache.value!.mustChangePassword, false);
    },
  );
  test(
    'an expired or revoked server session clears the offline identity',
        () async {
      cache.value = profile();
      remote.value = null;
      expect(await auth.restoreSession(), null);
      expect(cache.value, null);
    },
  );
  test(
    'a forbidden response cannot silently authorize offline access',
        () async {
      cache.value = profile();
      remote.failure = const ApiException('forbidden', statusCode: 403);
      await expectLater(auth.restoreSession(), throwsA(isA<ApiException>()));
      expect(auth.offline, false);
    },
  );
  test('slow restore falls back to local work within a bounded time', () async {
    cache.value = profile();
    remote.restore = () => Completer<SessionUser?>().future;
    auth = OfflineAuthRepository(
      remote,
      cache,
      clearCookies: () async {},
      restoreTimeout: const Duration(milliseconds: 1),
    );
    expect((await auth.restoreSession())!.id, 'worker-id');
    expect(auth.offline, true);
  });
  test(
    'offline sign-out removes the profile and local authentication cookies',
        () async {
      cache.value = profile();
      remote.failure = const ApiException('service_unavailable');
      await auth.signOut();
      expect(cache.value, null);
      expect(cleared, 1);
      await expectLater(auth.restoreSession(), throwsA(isA<ApiException>()));
    },
  );
  test('reconnecting restores the server-verified role', () async {
    cache.value = profile();
    remote.failure = const ApiException('service_unavailable');
    await auth.restoreSession();
    remote.failure = null;
    expect((await auth.restoreSession())!.isAdmin, true);
    expect(auth.offline, false);
  });
}