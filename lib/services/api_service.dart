import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

class ApiService {
  static const String baseUrl = "http://127.0.0.1:8002";

  Future<Map<String, dynamic>> login(Uint8List imageBytes) async {
    try {
      var request = http.MultipartRequest('POST', Uri.parse("$baseUrl/login"));
      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          imageBytes,
          filename: 'webcam-frame.png',
          contentType: MediaType('image', 'png'),
        ),
      );

      var streamedResponse = await request.send();
      var response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200 || response.statusCode == 201) {
        return json.decode(response.body);
      } else {
        final error = json.decode(response.body);
        return {'error': error['error'] ?? 'Login failed'};
      }
    } catch (e) {
      return {'error': 'Connection error: $e'};
    }
  }

  Future<Map<String, dynamic>> logout(Uint8List imageBytes) async {
    try {
      var request = http.MultipartRequest('POST', Uri.parse("$baseUrl/logout"));
      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          imageBytes,
          filename: 'webcam-frame.png',
          contentType: MediaType('image', 'png'),
        ),
      );

      var streamedResponse = await request.send();
      var response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        return json.decode(response.body);
      } else {
        final error = json.decode(response.body);
        return {'error': error['error'] ?? 'Logout failed'};
      }
    } catch (e) {
      return {'error': 'Connection error: $e'};
    }
  }

  Future<Map<String, dynamic>> register(
    String username,
    Uint8List imageBytes,
  ) async {
    try {
      var request = http.MultipartRequest(
        'POST',
        Uri.parse(
          "$baseUrl/register_new_user",
        ).replace(queryParameters: {'text': username}),
      );
      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          imageBytes,
          filename: 'webcam-frame.png',
          contentType: MediaType('image', 'png'),
        ),
      );

      var streamedResponse = await request.send();
      var response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        return json.decode(response.body);
      } else {
        final error = json.decode(response.body);
        return {'error': error['error'] ?? 'Registration failed'};
      }
    } catch (e) {
      return {'error': 'Connection error: $e'};
    }
  }

  String getAttendanceLogsUrl() {
    return "$baseUrl/get_attendance_logs";
  }
}
