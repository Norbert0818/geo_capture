import 'dart:io';
import 'dart:convert';

import 'package:path_provider/path_provider.dart';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter/foundation.dart';

import 'native_tls_context.dart';

final _sessionJars = Expando<Future<CookieJar>>();

Future<void> clearLocalSession(Dio dio) async {
  final jar = _sessionJars[dio];
  if (jar != null) await (await jar).deleteAll();
}

Dio createDio(BaseOptions options, {Future<CookieJar>? sessionJar}) {
  final context = createApiSecurityContext(
    apiUri: Uri.parse(options.baseUrl),
    isDebug: kDebugMode,
    developmentCertificateBase64: const String.fromEnvironment(
      'DEV_HTTPS_CERT_BASE64',
    ),
  );

  final dio = Dio(options)
    ..httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () => HttpClient(context: context),
    );
  final jar =
      sessionJar ??
          (() async {
            final directory = await getApplicationSupportDirectory();
            final scope = base64Url.encode(
              utf8.encode(Uri.parse(options.baseUrl).origin),
            );
            return PersistCookieJar(
              persistSession: true,
              ignoreExpires: false,
              storage: FileStorage('${directory.path}/api_sessions/$scope/'),
            );
          })();
  _sessionJars[dio] = jar;
  final manager = jar.then(CookieManager.new);
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) async {
        try {
          await (await manager).onRequest(options, handler);
        } catch (error) {
          handler.reject(DioException(requestOptions: options, error: error));
        }
      },
      onResponse: (response, handler) async {
        try {
          await (await manager).onResponse(response, handler);
        } catch (error) {
          handler.reject(
            DioException(requestOptions: response.requestOptions, error: error),
          );
        }
      },
      onError: (error, handler) async {
        try {
          await (await manager).onError(error, handler);
        } catch (_) {
          handler.next(error);
        }
      },
    ),
  );
  return dio;
}