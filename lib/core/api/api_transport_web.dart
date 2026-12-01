import 'package:dio/browser.dart';
import 'package:dio/dio.dart';

Dio createDio(BaseOptions options) {
  return Dio(options)
    ..httpClientAdapter = BrowserHttpClientAdapter(withCredentials: true);
}

Future<void> clearLocalSession(Dio dio) async {}