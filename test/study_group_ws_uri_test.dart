import 'package:dita_app/providers/study_group_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('buildStudyGroupWsUri', () {
    test('derives wss URI from production https API base URL', () {
      final uri = buildStudyGroupWsUri('https://api.dita.co.ke/api', 7, 'abc.def+1');
      expect(uri.scheme, 'wss');
      expect(uri.host, 'api.dita.co.ke');
      expect(uri.hasPort, isFalse);
      expect(uri.path, '/ws/chat/7/');
      expect(uri.queryParameters['token'], 'abc.def+1');
    });

    test('derives ws URI with port from local http API base URL', () {
      final uri = buildStudyGroupWsUri('http://10.0.2.2:8000/api', 12, 'tok');
      expect(uri.toString(), 'ws://10.0.2.2:8000/ws/chat/12/?token=tok');
    });

    test('falls back to api.dita.co.ke when base URL is invalid', () {
      final uri = buildStudyGroupWsUri('', 3, 'tok');
      expect(uri.toString(), 'wss://api.dita.co.ke/ws/chat/3/?token=tok');
    });
  });
}
