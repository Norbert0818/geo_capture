import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:geo_capture/features/field_work/work_gallery.dart';
import 'package:geo_capture/features/field_work/work_photo_archive_io.dart';
import 'package:geo_capture/features/field_work/work_models.dart';
import 'package:geo_capture/features/field_work/work_storage.dart';
import 'modern_work_test_support.dart';
import 'work_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'archive keeps both images and metadata after the upload draft is removed',
        () async {
      final root = await Directory.systemTemp.createTemp('geo archive ');
      addTearDown(() => root.delete(recursive: true));
      final photo = modernPhoto();
      await archiveWorkPhoto(photo, directory: () async => root);
      final folder = '${root.path}/photo_archive/${photo.id}';
      expect(await File('$folder/original.png').readAsBytes(), photo.original);
      expect(await File('$folder/stamped.jpg').readAsBytes(), photo.stamped);
      final metadata =
      jsonDecode(await File('$folder/metadata.json').readAsString()) as Map;
      expect(metadata['locality'], photo.locality);
      expect(photo.overlayText, contains('2026-11-27'));
      final next = photo.withBytes(
        photo.original!,
        Uint8List.fromList([1, 2, 3]),
      );
      await archiveWorkPhoto(next, directory: () async => root);
      expect(await File('$folder/original.png').readAsBytes(), photo.original);
      expect(await File('$folder/stamped.jpg').readAsBytes(), [1, 2, 3]);
    },
  );
  test(
    'local database restores updated stamp bytes under the same photo id',
        () async {
      final db = await databaseFactoryMemory.openDatabase('offline-restamp');
      addTearDown(db.close);
      final storage = SembastWorkStorage(
        server: 'https://api.example',
        openDatabase: () async => db,
      );
      final store = storage.forUser('worker');
      final photo = modernPhoto();
      var draft = WorkDraft(
        id: workId,
        document: modernDocument().copyWith(photos: [photo]),
      );
      draft = draft.copyWith(localRevision: await store.write(draft));
      draft = draft.copyWith(
        document: draft.document.copyWith(
          photos: [
            photo.withBytes(photo.original!, Uint8List.fromList([4, 5, 6])),
          ],
        ),
      );
      await store.write(draft);
      final reopened = SembastWorkStorage(
        server: 'https://api.example',
        openDatabase: () async => db,
      ).forUser('worker');
      expect((await reopened.readAll()).single.document.photos.single.stamped, [
        4,
        5,
        6,
      ]);
      expect(await storage.forUser('other-worker').readAll(), isEmpty);
    },
  );
  test(
    'archiving succeeds before a rejected gallery write and can be retried',
        () async {
      var archived = 0;
      const channel = MethodChannel('geocapture/gallery');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (calls.length == 1) {
          throw PlatformException(code: 'gallery_save_failed');
        }
        return null;
      });
      addTearDown(
            () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final photo = modernPhoto();
      await expectLater(
        saveWorkPhotoToGallery(
          photo,
          saveArchive: (_) async {
            archived++;
          },
        ),
        throwsA(isA<PlatformException>()),
      );
      expect(archived, 1);
      await saveWorkPhotoToGallery(
        photo,
        saveArchive: (_) async {
          archived++;
        },
      );
      expect(calls.last.method, 'savePair');
      expect((calls.last.arguments as Map)['photoId'], photo.id);
      expect((calls.last.arguments as Map)['stamped'], photo.stamped);
    },
  );
}