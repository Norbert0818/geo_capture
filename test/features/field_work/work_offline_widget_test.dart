import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_capture/app.dart';
import 'package:geo_capture/core/api/api_client.dart';
import 'package:geo_capture/features/auth/offline_auth_repository.dart';
import 'package:geo_capture/features/field_work/work_home_page.dart';
import 'package:geo_capture/features/field_work/work_models.dart';
import 'package:geo_capture/features/field_work/work_stamp_service.dart';
import 'package:geo_capture/features/field_work/work_storage.dart';
import 'package:geo_capture/features/field_work/work_task_page.dart';
import 'package:sembast/sembast_memory.dart';
import '../auth/offline_auth_test.dart'
    show MemorySession, RemoteSession, profile;
import 'modern_work_test_support.dart';
import 'serial_confirmation_test.dart' show serialTap;
import 'work_test_support.dart';

class UnreachableWorkRepository extends FakeWorkRepository {
  @override
  Future<WorkSettings> settings() async =>
      throw const ApiException('service_unavailable');
}

void main() {
  testWidgets(
    'a restarted offline app can open and create work without reaching the server',
        (tester) async {
      final cache = MemorySession()..value = profile();
      final remote = RemoteSession()
        ..failure = const ApiException('service_unavailable');
      final auth = OfflineAuthRepository(
        remote,
        cache,
        clearCookies: () async {},
      );
      final db = await databaseFactoryMemory.openDatabase('offline-ui');
      addTearDown(db.close);
      await tester.pumpWidget(
        GeoCaptureApp(
          authRepository: auth,
          fieldWork: FieldWorkServices(
            repository: UnreachableWorkRepository(),
            storage: SembastWorkStorage(
              server: 'https://api.example',
              openDatabase: () async => db,
            ),
            taskServices: WorkTaskServices(
              places: () async => smallCatalogue(),
              reader: FakeSerialReader(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Offline: photos are saved on this device.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('openFieldWork')));
      await tester.pumpAndSettle();
      await serialTap(tester, 'newWork:pit');
      expect(find.byKey(const ValueKey('takeTaskPhoto:pit')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'accepted capture is durable before gallery export, and failed export is retryable',
        (tester) async {
      final store = MemoryWorkStore();
      var attempts = 0;
      await tester.pumpWidget(
        modernShell(
          WorkTaskPage(
            draft: WorkDraft(
              id: workId,
              document: WorkDocument(
                kind: WorkKind.pit,
                schemaVersion: 2,
                progress: 'in_progress',
              ),
            ),
            store: store,
            repository: FakeWorkRepository(),
            allowGeneration: false,
            services: WorkTaskServices(
              places: () async => smallCatalogue(),
              reader: FakeSerialReader(),
              lookup: (_) async => const WorkPlace('Sâncraiu', 'Cluj'),
              capture: (_, _) async => captureDraft(photoId),
              stamp: (photo, original) async =>
                  photo.withBytes(original, original),
              saveGallery: (photo) async {
                expect(
                  store.drafts[workId]!.document.photos.single.id,
                  photo.id,
                );
                if (++attempts == 1) throw StateError('gallery unavailable');
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await serialTap(tester, 'takeTaskPhoto:pit');
      expect(store.drafts[workId]!.document.photos.single.isLocal, true);
      expect(attempts, 1);
      await tester.tap(find.byKey(const ValueKey('saveTaskGallery')));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
}