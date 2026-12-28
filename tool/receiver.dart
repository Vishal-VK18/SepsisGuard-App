// Isolated development receiver. Use fictional records only.
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:uuid/uuid.dart';

class Receiver {
  Receiver(this.secret, this.directory);
  final String secret;
  final Directory directory;
  final hmac = Hmac.sha256();
  Future<Mac> sign(String s) => hmac.calculateMac(
    utf8.encode(s),
    secretKey: SecretKey(utf8.encode(secret)),
  );
  Future<void> handle(WebSocket socket) async {
    final challenge = const Uuid().v4();
    String? phone;
    bool paired = false;
    try {
      await for (final raw in socket.timeout(const Duration(seconds: 90))) {
        if (raw is! String || raw.length > 16384) {
          break;
        }
        final m = jsonDecode(raw);
        if (m['v'] != 1) {
          break;
        }
        if (phone == null) {
          if (m['type'] != 'hello' || m['nonce'] is! String) {
            break;
          }
          phone = m['nonce'];
          final mac = await sign('desktop/$phone/$challenge');
          socket.add(
            jsonEncode({
              'type': 'proof',
              'nonce': challenge,
              'v': 1,
              'mac': base64Encode(mac.bytes),
            }),
          );
        } else if (!paired) {
          if (m['type'] != 'proof' ||
              Mac(base64Decode(m['mac'])) !=
                  await sign('phone/$phone/$challenge')) {
            break;
          }
          paired = true;
        } else {
          if (m['type'] != 'record') {
            break;
          }
          final r = m['record'];
          for (final field in ['id', 'device', 'patient', 'session']) {
            if (r[field] is! String ||
                !RegExp(r'^[a-zA-Z0-9_-]{1,160}$').hasMatch(r[field])) {
              throw const FormatException();
            }
          }
          if (r['received'] is! int) {
            break;
          }
          final digest = await sign('file/${r['patient']}/${r['id']}');
          final path = '${directory.path}/${base64UrlEncode(digest.bytes)}.box';
          if (!await File(path).exists()) {
            final key = SecretKey((await sign('storage/v1')).bytes);
            final box = await AesGcm.with256bits().encrypt(
              utf8.encode(jsonEncode(r)),
              secretKey: key,
            );
            final tmp = File('$path.${const Uuid().v4()}.partial');
            await tmp.writeAsBytes(box.concatenation(), flush: true);
            await tmp.rename(path);
          }
          socket.add(jsonEncode({'v': 1, 'type': 'ack', 'id': r['id']}));
        }
      }
    } catch (_) {
      await socket.close(WebSocketStatus.policyViolation);
      return;
    }
    await socket.close();
  }
}

Future<void> main(List<String> args) async {
  final code = Platform.environment['SG_PAIR_CODE'] ?? '';
  if (args.length != 5 || !RegExp(r'^[a-zA-Z0-9_-]{22,128}$').hasMatch(code)) {
    stderr.writeln(
      'Set SG_PAIR_CODE and supply address port chain.pem key.pem isolated-directory',
    );
    exitCode = 64;
    return;
  }
  final context = SecurityContext()
    ..useCertificateChain(args[2])
    ..usePrivateKey(args[3]);
  final receiver = Receiver(
    code,
    await Directory(args[4]).create(recursive: true),
  );
  final server = await HttpServer.bindSecure(
    args[0],
    int.parse(args[1]),
    context,
  );
  await for (final request in server) {
    if (request.uri.path != '/sg/v1' ||
        !WebSocketTransformer.isUpgradeRequest(request)) {
      request.response.statusCode = 403;
      await request.response.close();
      continue;
    }
    try {
      final socket = await WebSocketTransformer.upgrade(request);
      await receiver.handle(socket);
    } catch (_) {
      continue;
    }
  }
}
