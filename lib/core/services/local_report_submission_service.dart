import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../config/city_runtime.dart';

const localSubmissionEnabled = CityRuntime.localSubmissionEnabled;
const localReportEndpoint = 'http://127.0.0.1:8000/reports/';

class LocalReportSubmissionService {
  final http.Client client;
  LocalReportSubmissionService(this.client);

  Future<String> submit({
    required String token,
    required String category,
    required String description,
    required double latitude,
    required double longitude,
    required Uint8List image,
  }) async {
    if (token.isEmpty ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180 ||
        image.isEmpty ||
        image.length > 5 * 1024 * 1024 ||
        description.length > 2000 ||
        !const {
          'pothole',
          'garbage',
          'street_light',
          'water_leak',
        }.contains(category)) {
      throw const FormatException('Invalid report submission data.');
    }
    final request =
        http.MultipartRequest('POST', Uri.parse(localReportEndpoint))
          ..headers['Authorization'] = 'Bearer $token'
          ..fields.addAll({
            'category': category,
            'description': description,
            'latitude': latitude.toString(),
            'longitude': longitude.toString(),
          })
          ..files.add(
            http.MultipartFile.fromBytes(
              'image',
              image,
              filename: 'demo.png',
              contentType: MediaType('image', 'png'),
            ),
          );
    final response = await client
        .send(request)
        .timeout(const Duration(seconds: 30));
    final body = await http.Response.fromStream(response)
        .timeout(const Duration(seconds: 30));
    if (body.statusCode != 200) {
      throw StateError('Submission failed (HTTP ${body.statusCode}).');
    }
    final result = jsonDecode(body.body);
    if (result is! Map ||
        result['success'] != true ||
        result['reportId'] is! String ||
        !RegExp(r'^[A-Za-z0-9]+$').hasMatch(result['reportId'] as String)) {
      throw const FormatException('Invalid backend response.');
    }
    return result['reportId'] as String;
  }
}
