import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'work_models.dart';
import 'work_photo_archive_stub.dart'
if (dart.library.io) 'work_photo_archive_io.dart'
as archive;

const _gallery = MethodChannel('geocapture/gallery');

/// Runs only after both originals and stamped bytes are saved in the app DB.
/// Stable photo IDs make retrying an export safe after process interruption.
Future<void> saveWorkPhotoToGallery(
    WorkPhoto photo, {
      Future<void> Function(WorkPhoto)? saveArchive,
    }) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  if (!photo.isLocal) throw StateError('work_gallery_missing_bytes');
  await (saveArchive ?? archive.archiveWorkPhoto)(photo);
  await _gallery.invokeMethod<void>('savePair', {
    'photoId': photo.id,
    'capturedAt': photo.capturedAtUtc.millisecondsSinceEpoch,
    'original': photo.original,
    'originalMimeType': photo.originalMimeType,
    'stamped': photo.stamped,
  });
}