import 'package:dio/dio.dart';

/// Do not keep a cached private resource visible after access is denied.
/// GitHub can also mask a private resource as missing.
bool accessLost(Object error) => switch (error) {
  DioException(response: Response(statusCode: 401 || 403 || 404 || 410)) =>
    true,
  _ => false,
};
