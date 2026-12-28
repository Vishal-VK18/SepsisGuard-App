import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:cryptography/cryptography.dart';

import '../tool/receiver.dart';

void main() {
  test('loopback receiver requires pairing, encrypts and acknowledges replay once per record', () async {
    final dir = await Directory.systemTemp.createTemp('sg_receiver_test');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    const secret = 'test_only_abcdefghijklmnopqrstuvwxyz';
    final receiver = Receiver(secret, dir);
    server.listen((req) async {
      await receiver.handle(await WebSocketTransformer.upgrade(req));
    });
    final url = 'ws://127.0.0.1:${server.port}';
    final rejected = await WebSocket.connect(url);
    rejected.add(jsonEncode({'type': 'record', 'v': 1}));
    expect(await rejected.toList(), isEmpty);
    final client = await WebSocket.connect(url);
    const nonce = 'testing';
    client.add(jsonEncode({'type': 'hello', 'nonce': nonce, 'v': 1}));
    final mac = Hmac.sha256();
    final key = SecretKey(utf8.encode(secret));
    Future<String> signature(String s) async => base64Encode(
      (await mac.calculateMac(utf8.encode(s), secretKey: key)).bytes,
    );
    var count = 0;
    await for (final raw in client.timeout(const Duration(seconds: 10))) {
      final m = jsonDecode(raw);
      if (m['type'] == 'proof') {
        expect(m['mac'], await signature('desktop/$nonce/${m['nonce']}'));
        client.add(
          jsonEncode({
            'type': 'proof',
            'v': 1,
            'mac': await signature('phone/$nonce/${m['nonce']}'),
          }),
        );
        for (int i = 0; i < 2; i++) {
          client.add(
            jsonEncode({
              'type': 'record',
              'v': 1,
              'record': {
                'id': 'test',
                'session': 'test',
                'device': 'test',
                'patient': 'fictional',
                'received': 1,
              },
            }),
          );
        }
      } else {
        expect(m['type'], 'ack');
        expect(m['id'], 'test');
        if (++count == 2) {
          await client.close();
          break;
        }
      }
    }
    expect(count, 2);
    final file = (await dir.list().toList()).single as File;
    expect(
      latin1.decode(await file.readAsBytes()),
      isNot(contains('fictional')),
    );
    await server.close(force: true);
    await dir.delete(recursive: true);
  });
}
