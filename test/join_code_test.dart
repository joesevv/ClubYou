import 'package:clubyou/util/join_code.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseJoinCode', () {
    test('accepts a bare 8-character code', () {
      expect(parseJoinCode('ABCD1234'), 'ABCD1234');
    });

    test('uppercases a lowercase code', () {
      expect(parseJoinCode('abcd1234'), 'ABCD1234');
    });

    test('trims surrounding whitespace', () {
      expect(parseJoinCode('  ABCD1234 \n'), 'ABCD1234');
    });

    test('accepts the QR URI payload', () {
      expect(parseJoinCode('classchat://join?code=ABCD1234'), 'ABCD1234');
    });

    test('accepts a lowercase URI payload', () {
      expect(parseJoinCode('classchat://join?code=abcd1234'), 'ABCD1234');
    });

    test('rejects a URI whose code is the wrong length', () {
      expect(parseJoinCode('classchat://join?code=ABC'), isNull);
    });

    test('rejects a URI with no code parameter', () {
      expect(parseJoinCode('classchat://join'), isNull);
    });

    test('rejects garbage', () {
      expect(parseJoinCode('hello there'), isNull);
      expect(parseJoinCode(''), isNull);
      expect(parseJoinCode('ABCD-123'), isNull);
      expect(parseJoinCode('ABCD12345'), isNull);
      expect(parseJoinCode('https://example.com'), isNull);
    });
  });

  test('joinCodeUri builds the payload the QR encodes', () {
    expect(joinCodeUri('ABCD1234'), 'classchat://join?code=ABCD1234');
    expect(parseJoinCode(joinCodeUri('ZZ99YY88')), 'ZZ99YY88');
  });
}
