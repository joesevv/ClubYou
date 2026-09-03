import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../class_model.dart';
import '../models/member.dart';
import '../models/message.dart';
import '../models/user.dart';
import 'class_chat_api.dart';

/// The real REST client. One `http.Client` for the app; the bearer token is
/// attached to every request once [token] is set.
class HttpClassChatApi implements ClassChatApi {
  final http.Client _client;
  final Uri _base;

  String? _token;

  HttpClassChatApi({http.Client? client, String baseUrl = kApiBaseUrl})
    : _client = client ?? http.Client(),
      _base = Uri.parse(baseUrl);

  @override
  set token(String? value) => _token = value;

  String? get token => _token;

  // ---------------------------------------------------------------- plumbing

  Uri _uri(String path, [Map<String, String>? query]) {
    final String prefix = _base.path.replaceAll(RegExp(r'/+$'), '');
    return _base.replace(
      path: '$prefix$path',
      queryParameters: (query == null || query.isEmpty) ? null : query,
    );
  }

  Map<String, String> _headers({bool json = false}) => <String, String>{
    if (_token != null) 'Authorization': 'Bearer $_token',
    if (json) 'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    try {
      return await request();
    } on ApiException {
      rethrow;
    } catch (error) {
      // Keep the underlying failure in the message — "connection refused" and
      // "cleartext not permitted" need very different fixes.
      throw ApiException(
        'NETWORK',
        0,
        "Can't reach the ClubYou server at ${_base.origin}: $error",
      );
    }
  }

  /// Decodes a success body, or converts the contract's error envelope into an
  /// [ApiException].
  Map<String, dynamic> _decode(http.Response response) {
    final Map<String, dynamic> body = response.body.isEmpty
        ? <String, dynamic>{}
        : (jsonDecode(response.body) as Map).cast<String, dynamic>();
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return body;
    }
    throw _errorFrom(response, body);
  }

  void _expectNoContent(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return;
    }
    Map<String, dynamic> body = <String, dynamic>{};
    try {
      if (response.body.isNotEmpty) {
        body = (jsonDecode(response.body) as Map).cast<String, dynamic>();
      }
    } catch (_) {
      // Non-JSON error body (a proxy, say) — fall through with the status.
    }
    throw _errorFrom(response, body);
  }

  ApiException _errorFrom(http.Response response, Map<String, dynamic> body) {
    final Object? error = body['error'];
    if (error is Map) {
      return ApiException(
        error['code'] as String? ?? 'INTERNAL',
        response.statusCode,
        error['message'] as String? ?? 'Request failed.',
      );
    }
    return ApiException(
      'INTERNAL',
      response.statusCode,
      'Request failed (HTTP ${response.statusCode}).',
    );
  }

  Future<Map<String, dynamic>> _get(String path, [Map<String, String>? query]) async {
    final http.Response response = await _send(
      () => _client.get(_uri(path, query), headers: _headers()),
    );
    return _decode(response);
  }

  Future<Map<String, dynamic>> _post(String path, Object? payload) async {
    final http.Response response = await _send(
      () => _client.post(
        _uri(path),
        headers: _headers(json: true),
        body: payload == null ? null : jsonEncode(payload),
      ),
    );
    return _decode(response);
  }

  Future<Map<String, dynamic>> _patch(String path, Object? payload) async {
    final http.Response response = await _send(
      () => _client.patch(
        _uri(path),
        headers: _headers(json: true),
        body: payload == null ? null : jsonEncode(payload),
      ),
    );
    return _decode(response);
  }

  // ------------------------------------------------------------------ routes

  @override
  Future<HealthInfo> health() async =>
      HealthInfo.fromJson(await _get('/health'));

  @override
  Future<AuthResult> authGoogle(String idToken) async => AuthResult.fromJson(
    await _post('/auth/google', <String, dynamic>{'idToken': idToken}),
  );

  @override
  Future<AuthResult> authDev({
    required String email,
    required String name,
    required String role,
  }) async => AuthResult.fromJson(
    await _post('/auth/dev', <String, dynamic>{
      'email': email,
      'name': name,
      'role': role,
    }),
  );

  @override
  Future<void> logout() async {
    final http.Response response = await _send(
      () => _client.post(_uri('/auth/logout'), headers: _headers(json: true)),
    );
    _expectNoContent(response);
  }

  @override
  Future<User> me() async => User.fromJson(await _get('/me'));

  @override
  Future<List<ClassModel>> listClasses() async {
    final Map<String, dynamic> body = await _get('/classes');
    return (body['classes'] as List)
        .map(
          (Object? e) => ClassModel.fromJson((e as Map).cast<String, dynamic>()),
        )
        .toList();
  }

  @override
  Future<ClassModel> createClass({
    required String name,
    String? section,
    String? description,
    String? color,
  }) async => ClassModel.fromJson(
    await _post('/classes', <String, dynamic>{
      'name': name,
      if (section != null && section.isNotEmpty) 'section': section,
      if (description != null && description.isNotEmpty)
        'description': description,
      'color': ?color,
    }),
  );

  @override
  Future<ClassModel> joinClass(String code) async => ClassModel.fromJson(
    await _post('/classes/join', <String, dynamic>{'code': code}),
  );

  @override
  Future<ClassModel> getClass(String classId) async =>
      ClassModel.fromJson(await _get('/classes/$classId'));

  @override
  Future<ClassModel> updateClass(
    String classId, {
    String? chatMode,
    String? name,
    String? section,
    String? description,
    String? color,
  }) async => ClassModel.fromJson(
    await _patch('/classes/$classId', <String, dynamic>{
      'chatMode': ?chatMode,
      'name': ?name,
      'section': ?section,
      'description': ?description,
      'color': ?color,
    }),
  );

  @override
  Future<ClassModel> rotateJoinCode(String classId) async =>
      ClassModel.fromJson(await _post('/classes/$classId/join-code/rotate', null));

  @override
  Future<List<Member>> listMembers(String classId) async {
    final Map<String, dynamic> body = await _get('/classes/$classId/members');
    return (body['members'] as List)
        .map((Object? e) => Member.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
  }

  @override
  Future<MessagePage> listMessages(
    String classId, {
    int limit = 50,
    DateTime? before,
  }) async => MessagePage.fromJson(
    await _get('/classes/$classId/messages', <String, String>{
      'limit': '$limit',
      if (before != null)
        'before': before.toUtc().toIso8601String(),
    }),
  );

  @override
  Future<Message> postMessage(
    String classId, {
    required String body,
    String? parentId,
    String? kind,
  }) async => Message.fromJson(
    await _post('/classes/$classId/messages', <String, dynamic>{
      'body': body,
      'parentId': ?parentId,
      'kind': ?kind,
    }),
  );

  @override
  Future<void> deleteMessage(String messageId) async {
    final http.Response response = await _send(
      () => _client.delete(_uri('/messages/$messageId'), headers: _headers()),
    );
    _expectNoContent(response);
  }

  @override
  Future<VoteResult> vote(String messageId, int value) async {
    final http.Response response = await _send(
      () => _client.put(
        _uri('/messages/$messageId/vote'),
        headers: _headers(json: true),
        body: jsonEncode(<String, dynamic>{'value': value}),
      ),
    );
    return VoteResult.fromJson(_decode(response));
  }
}
