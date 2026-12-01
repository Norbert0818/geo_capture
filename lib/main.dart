import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'features/field_work/work_home_page.dart';
import 'features/field_work/work_task_page.dart';
import 'features/field_work/work_gallery.dart';
import 'features/field_work/work_repository.dart';
import 'features/field_work/work_storage.dart';
import 'core/api/api_client.dart';
import 'features/auth/auth_repository.dart';
import 'features/auth/offline_auth_repository.dart';
import 'features/auth/offline_session_store.dart';
import 'features/drafts/sembast_draft_storage.dart';
import 'features/uploads/upload_repository.dart';
import 'features/uploads/upload_history_repository.dart';
import 'features/admin/admin_accounts_repository.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final baseUrl = kIsWeb
      ? Uri.base.origin
      : const String.fromEnvironment('API_BASE_URL');
  final uri = Uri.tryParse(baseUrl);

  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    throw StateError(
      'Web: open the app from https://localhost:7043. '
          'Native: set --dart-define=API_BASE_URL=https://YOUR_API_HOST.',
    );
  }

  final api = ApiClient(baseUrl);

  runApp(
    GeoCaptureApp(
      authRepository: kIsWeb
          ? HttpAuthRepository(api)
          : OfflineAuthRepository(
        HttpAuthRepository(api),
        DeviceOfflineSessionStore(baseUrl),
        clearCookies: api.clearLocalSession,
      ),
      fieldWork: FieldWorkServices(
        repository: HttpWorkRepository(api),
        storage: SembastWorkStorage(server: baseUrl),
        taskServices: WorkTaskServices(
          saveGallery: kIsWeb ? null : saveWorkPhotoToGallery,
        ),
      ),
      uploadRepository: HttpUploadRepository(api),
      historyRepository: HttpUploadHistoryRepository(api),
      accountsRepository: HttpAdminAccountsRepository(api),
      draftStorage: SembastDraftStorage(server: baseUrl),
    ),
  );
}