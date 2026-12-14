import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:syncwatch/features/room/data/room_client.dart';

void main() {
  test('RoomClient defaults keepaliveInterval to 4 minutes', () {
    final client = RoomClient(
      serverBaseUrl: 'https://syncwatch.example.com',
      httpClient: MockClient((_) async => http.Response('{"status":"ok"}', 200)),
    );
    expect(client.keepaliveInterval, const Duration(minutes: 4));
    expect(client.isKeepaliveActive, isFalse);
  });

  test('RoomClient pings /health periodically and stops on disconnect', () async {
    final paths = <String>[];
    final mockHttp = MockClient((req) async {
      paths.add(req.url.path);
      return http.Response('{"status":"ok"}', 200);
    });

    final client = RoomClient(
      serverBaseUrl: 'https://syncwatch.example.com',
      httpClient: mockHttp,
      keepaliveInterval: const Duration(milliseconds: 25),
    );

    client.startKeepaliveForTest();
    expect(client.isKeepaliveActive, isTrue);

    await Future<void>.delayed(const Duration(milliseconds: 85));
    expect(paths, isNotEmpty);
    expect(paths.every((p) => p == '/health'), isTrue);

    await client.disconnect();
    expect(client.isKeepaliveActive, isFalse);
    final countAtDisconnect = paths.length;

    await Future<void>.delayed(const Duration(milliseconds: 70));
    expect(paths.length, countAtDisconnect);

    await client.dispose();
  });

  test('RoomClient keepalive swallows transient HTTP errors', () async {
    var calls = 0;
    final mockHttp = MockClient((_) async {
      calls++;
      throw http.ClientException('network unreachable');
    });

    final client = RoomClient(
      serverBaseUrl: 'https://syncwatch.example.com',
      httpClient: mockHttp,
      keepaliveInterval: const Duration(milliseconds: 20),
    );

    client.startKeepaliveForTest();
    await Future<void>.delayed(const Duration(milliseconds: 55));
    expect(calls, greaterThanOrEqualTo(1));
    expect(client.isKeepaliveActive, isTrue);

    await client.dispose();
  });
}
