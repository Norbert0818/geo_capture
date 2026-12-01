import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'work_models.dart';

Future<void> archiveWorkPhoto(
    WorkPhoto photo, {
      Future<Directory> Function()? directory,
    }) async {
  if (!RegExp(r'^[a-fA-F0-9-]{36}$').hasMatch(photo.id) || !photo.isLocal) {
    throw StateError('work_archive_invalid');
  }
  final root = await (directory ?? getApplicationSupportDirectory)();
  final folder = Directory('${root.path}/photo_archive/${photo.id}');
  await folder.create(recursive: true);
  Future<void> put(String name, List<int> bytes) async {
    final temporary = File('${folder.path}/$name.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    await temporary.rename('${folder.path}/$name');
  }

  final originalName = photo.originalMimeType == 'image/png'
      ? 'original.png'
      : 'original.jpg';
  // Preserve the source even if processing, gallery access or upload fails.
  if (!await File('${folder.path}/$originalName').exists()) {
    await put(originalName, photo.original!);
  }
  await put('stamped.jpg', photo.stamped!);
  await put(
    'metadata.json',
    Uint8List.fromList(utf8.encode(jsonEncode(photo.toJson()))),
  );
}