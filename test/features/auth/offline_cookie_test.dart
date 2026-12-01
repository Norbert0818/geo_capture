import 'dart:io';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_capture/core/api/api_client.dart';
import 'package:geo_capture/core/api/api_transport_io.dart' as native;
import '../../core/auth_api_test.dart' show FakeAdapter, jsonResponse;

void main() {
  test(
    'native authentication survives a new API client and explicit logout clears it',
        () async {
      final folder = await Directory.systemTemp.createTemp('geo session ');
      addTearDown(() => folder.delete(recursive: true));
      PersistCookieJar jar() => PersistCookieJar(
        storage: FileStorage('${folder.path}/cookies/'),
        persistSession: true,
        ignoreExpires: false,
      );
      final first = native.createDio(
        BaseOptions(baseUrl: 'https://api.example.test'),
        sessionJar: Future.value(jar()),
      );
      first.httpClientAdapter = FakeAdapter((request) {
        final response = jsonResponse({'ok': true});
        response.headers['set-cookie'] = [
          'GeoSession=server-signed-token; Path=/; Secure; HttpOnly; Max-Age=3600',
        ];
        return response;
      });
      await ApiClient.fromDio(first).get('/issue-session');
      first.close();
      final second = native.createDio(
        BaseOptions(baseUrl: 'https://api.example.test'),
        sessionJar: Future.value(jar()),
      );
      final adapter = FakeAdapter((request) => jsonResponse({'ok': true}));
      second.httpClientAdapter = adapter;
      final api = ApiClient.fromDio(second);
      await api.get('/api/auth/me');
      expect(
        adapter.requests.single.headers[HttpHeaders.cookieHeader].toString(),
        contains('GeoSession=server-signed-token'),
      );
      await api.clearLocalSession();
      await api.get('/api/auth/me');
      expect(adapter.requests.last.headers[HttpHeaders.cookieHeader], null);
      api.close();
    },
  );
}