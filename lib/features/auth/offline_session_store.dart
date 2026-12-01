import 'package:path_provider/path_provider.dart';
import 'package:sembast/sembast_io.dart';

import '../../core/models/session_user.dart';
import 'offline_auth_repository.dart';

class DeviceOfflineSessionStore implements OfflineSessionStore {
  DeviceOfflineSessionStore(String server) : _key = Uri.parse(server).origin;
  final String _key;
  static Future<Database>? _opening;
  static Future<Database> _database() => _opening ??= _open();
  static Future<Database> _open() async {
    try {
      final folder = await getApplicationSupportDirectory();
      await folder.create(recursive: true);
      return await databaseFactoryIo.openDatabase(
        '${folder.path}/offline_identity_v1.db',
      );
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  final _store = stringMapStoreFactory.store('last_online_identity');
  @override
  Future<SessionUser?> read() async {
    final data = await _store.record(_key).get(await _database());
    if (data == null) return null;
    // Deliberately never persist passwords or roles here.
    return SessionUser.fromJson({
      ...data,
      'mustChangePassword': false,
      'roles': <String>[],
    });
  }

  @override
  Future<void> write(SessionUser? user) async {
    final db = await _database();
    if (user == null) {
      await _store.record(_key).delete(db);
    } else {
      await _store.record(_key).put(db, {
        'id': user.id,
        'username': user.username,
      });
    }
  }
}