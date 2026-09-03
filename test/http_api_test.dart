import 'dart:convert';

import 'package:clubyou/class_model.dart';
import 'package:clubyou/models/message.dart';
import 'package:clubyou/services/class_chat_api.dart';
import 'package:clubyou/services/http_class_chat_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const String _base = 'http://10.0.2.2:8080';

Map<String, dynamic> _classJson({
  String chatMode = 'open',
  String? joinCode = 'ABCD1234',
}) => <String, dynamic>{
  'id': 'c1',
  'name': 'Algebra II',
  'section': 'Period 3',
  'description': null,
  'color': '#1A73E8',
  'ownerId': 'u1',
  'ownerName': 'Ms. Rivera',
  'chatMode': chatMode,
  'memberCount': 24,
  'myRole': 'teacher',
  'joinCode': ?joinCode,
  'createdAt': '2026-01-05T12:00:00.000Z',
};

Map<String, dynamic> _messageJson({String id = 'm1', String? parentId}) =>
    <String, dynamic>{
      'id': id,
      'classId': 'c1',
      'parentId': parentId,
      'kind': 'message',
      'body': 'Hello',
      'createdAt': '2026-01-07T10:00:00.000Z',
      'deletedAt': null,
      'author': <String, dynamic>{
        'id': 'u2',
        'name': 'Alex Chen',
        'pictureUrl': null,
        'roleInClass': 'student',
      },
      'upvotes': 0,
      'downvotes': 0,
      'score': 0,
      'myVote': 0,
      'replies': <Map<String, dynamic>>[],
    };

void main() {
  late List<http.Request> seen;

  /// A MockClient that records every request and replies with [respond].
  HttpClassChatApi apiThat(
    http.Response Function(http.Request request) respond, {
    String? token = 'tok-123',
  }) {
    final MockClient client = MockClient((http.Request request) async {
      seen.add(request);
      return respond(request);
    });
    final HttpClassChatApi api = HttpClassChatApi(
      client: client,
      baseUrl: _base,
    );
    api.token = token;
    return api;
  }

  http.Response json(Object body, {int status = 200}) => http.Response(
    jsonEncode(body),
    status,
    headers: <String, String>{'content-type': 'application/json'},
  );

  setUp(() => seen = <http.Request>[]);

  test('every authenticated call carries the bearer header', () async {
    final HttpClassChatApi api = apiThat(
      (_) => json(<String, dynamic>{'classes': <Object>[]}),
    );
    await api.listClasses();
    expect(seen.single.headers['Authorization'], 'Bearer tok-123');
    expect(seen.single.method, 'GET');
    expect(seen.single.url.path, '/classes');
  });

  test('health needs no token and reads devLogin', () async {
    final HttpClassChatApi api = apiThat(
      (_) => json(<String, dynamic>{
        'ok': true,
        'devLogin': true,
        'version': '1.2.3',
      }),
      token: null,
    );
    final HealthInfo health = await api.health();
    expect(health.ok, isTrue);
    expect(health.devLogin, isTrue);
    expect(health.version, '1.2.3');
    expect(seen.single.headers.containsKey('Authorization'), isFalse);
    expect(seen.single.url.path, '/health');
  });

  test('createClass POSTs name/section/description/color', () async {
    final HttpClassChatApi api = apiThat((_) => json(_classJson(), status: 201));
    final ClassModel created = await api.createClass(
      name: 'Algebra II',
      section: 'Period 3',
      description: 'Quadratics',
      color: '#B31412',
    );
    expect(created.id, 'c1');
    expect(seen.single.method, 'POST');
    expect(seen.single.url.path, '/classes');
    expect(jsonDecode(seen.single.body), <String, dynamic>{
      'name': 'Algebra II',
      'section': 'Period 3',
      'description': 'Quadratics',
      'color': '#B31412',
    });
  });

  test('joinClass POSTs the code to /classes/join', () async {
    final HttpClassChatApi api = apiThat(
      (_) => json(_classJson(joinCode: null)),
    );
    await api.joinClass('ABCD1234');
    expect(seen.single.method, 'POST');
    expect(seen.single.url.path, '/classes/join');
    expect(jsonDecode(seen.single.body), <String, dynamic>{
      'code': 'ABCD1234',
    });
  });

  test('postMessage sends body, parentId and kind', () async {
    final HttpClassChatApi api = apiThat(
      (_) => json(_messageJson(id: 'm9', parentId: 'm1'), status: 201),
    );
    final Message created = await api.postMessage(
      'c1',
      body: 'Good question',
      parentId: 'm1',
      kind: 'message',
    );
    expect(created.id, 'm9');
    expect(seen.single.method, 'POST');
    expect(seen.single.url.path, '/classes/c1/messages');
    expect(jsonDecode(seen.single.body), <String, dynamic>{
      'body': 'Good question',
      'parentId': 'm1',
      'kind': 'message',
    });
  });

  test('postMessage omits parentId and kind when not given', () async {
    final HttpClassChatApi api = apiThat(
      (_) => json(_messageJson(), status: 201),
    );
    await api.postMessage('c1', body: 'Hi');
    expect(jsonDecode(seen.single.body), <String, dynamic>{'body': 'Hi'});
  });

  test('vote PUTs the value and parses the tally', () async {
    final HttpClassChatApi api = apiThat(
      (_) => json(<String, dynamic>{
        'messageId': 'm1',
        'upvotes': 4,
        'downvotes': 1,
        'score': 3,
        'myVote': 1,
      }),
    );
    final VoteResult result = await api.vote('m1', 1);
    expect(result.score, 3);
    expect(result.myVote, 1);
    expect(seen.single.method, 'PUT');
    expect(seen.single.url.path, '/messages/m1/vote');
    expect(jsonDecode(seen.single.body), <String, dynamic>{'value': 1});
  });

  test('updateClass PATCHes only the fields supplied', () async {
    final HttpClassChatApi api = apiThat(
      (_) => json(_classJson(chatMode: 'react_only')),
    );
    final ClassModel updated = await api.updateClass(
      'c1',
      chatMode: 'react_only',
    );
    expect(updated.chatMode, 'react_only');
    expect(seen.single.method, 'PATCH');
    expect(seen.single.url.path, '/classes/c1');
    expect(jsonDecode(seen.single.body), <String, dynamic>{
      'chatMode': 'react_only',
    });
  });

  test('listMessages puts limit and before on the query string', () async {
    final HttpClassChatApi api = apiThat(
      (_) => json(<String, dynamic>{
        'messages': <Map<String, dynamic>>[_messageJson()],
        'hasMore': true,
      }),
    );
    final MessagePage page = await api.listMessages(
      'c1',
      limit: 20,
      before: DateTime.utc(2026, 1, 7, 10),
    );
    expect(page.hasMore, isTrue);
    expect(page.messages.single.id, 'm1');
    expect(seen.single.url.path, '/classes/c1/messages');
    expect(seen.single.url.queryParameters['limit'], '20');
    expect(
      seen.single.url.queryParameters['before'],
      '2026-01-07T10:00:00.000Z',
    );
  });

  test('403 CHAT_REACT_ONLY becomes an ApiException with the code', () async {
    final HttpClassChatApi api = apiThat(
      (_) => json(<String, dynamic>{
        'error': <String, dynamic>{
          'code': 'CHAT_REACT_ONLY',
          'message': 'Chat is limited to reactions.',
        },
      }, status: 403),
    );
    await expectLater(
      api.postMessage('c1', body: 'hi'),
      throwsA(
        isA<ApiException>()
            .having((ApiException e) => e.code, 'code', 'CHAT_REACT_ONLY')
            .having((ApiException e) => e.status, 'status', 403)
            .having(
              (ApiException e) => e.message,
              'message',
              'Chat is limited to reactions.',
            ),
      ),
    );
  });

  test('404 INVALID_JOIN_CODE keeps its code', () async {
    final HttpClassChatApi api = apiThat(
      (_) => json(<String, dynamic>{
        'error': <String, dynamic>{
          'code': 'INVALID_JOIN_CODE',
          'message': 'No such code.',
        },
      }, status: 404),
    );
    await expectLater(
      api.joinClass('ZZZZZZZZ'),
      throwsA(
        isA<ApiException>().having(
          (ApiException e) => e.code,
          'code',
          'INVALID_JOIN_CODE',
        ),
      ),
    );
  });

  test('logout accepts an empty 204 body', () async {
    final HttpClassChatApi api = apiThat((_) => http.Response('', 204));
    await api.logout();
    expect(seen.single.method, 'POST');
    expect(seen.single.url.path, '/auth/logout');
  });

  test('deleteMessage accepts an empty 204 body', () async {
    final HttpClassChatApi api = apiThat((_) => http.Response('', 204));
    await api.deleteMessage('m1');
    expect(seen.single.method, 'DELETE');
    expect(seen.single.url.path, '/messages/m1');
  });

  test('a transport failure surfaces as a NETWORK ApiException', () async {
    final MockClient client = MockClient(
      (http.Request request) async => throw const _Offline(),
    );
    final HttpClassChatApi api = HttpClassChatApi(
      client: client,
      baseUrl: _base,
    );
    await expectLater(
      api.health(),
      throwsA(
        isA<ApiException>()
            .having((ApiException e) => e.code, 'code', 'NETWORK')
            .having((ApiException e) => e.isNetworkFailure, 'isNetwork', true),
      ),
    );
  });
}

class _Offline implements Exception {
  const _Offline();
}
