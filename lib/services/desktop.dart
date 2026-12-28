import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:uuid/uuid.dart';

import '../data/store.dart';
import '../data/packet.dart';

bool localAddress(InternetAddress a) {
  final b = a.rawAddress;
  return b.length == 4 &&
      (b[0] == 10 ||
          b[0] == 192 && b[1] == 168 ||
          b[0] == 172 && b[1] >= 16 && b[1] <= 31);
}

bool validHost(String host) =>
    RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9.-]{0,251}[a-zA-Z0-9]$').hasMatch(host) &&
    !host.contains('..');

class Desktop {
  Desktop(this.store, this.changed);
  final Store store;
  final void Function() changed;
  String state = 'Desktop offline', host = '', code = '';
  int port = 8443, last = 0, epoch = 0;
  bool verified = false, sharing = false, closed = false;
  WebSocket? socket;
  Timer? heartbeat;
  String? waiting;
  Future<void> load() async {
    final s = await secure.read(key: 'desktop.${store.uid}');
    if (s != null) {
      final d = jsonDecode(s);
      host = d['host'];
      port = d['port'];
      code = d['code'];
      sharing = d['sharing'];
      last = d['last'];
    }
  }

  Future<void> save() => secure.write(
    key: 'desktop.${store.uid}',
    value: jsonEncode({
      'host': host,
      'code': code,
      'port': port,
      'sharing': sharing,
      'last': last,
    }),
  );
  Future<void> connect(String name, int p, String secret) async {
    if (!validHost(name) ||
        p < 1 ||
        p > 65535 ||
        !RegExp(r'^[A-Za-z0-9_-]{22,128}$').hasMatch(secret)) {
      throw const FormatException();
    }
    if (host != '' && (host != name || port != p || code != secret)) {
      throw StateError('Forget the previous desktop first');
    }
    disconnect();
    final g = epoch;
    state = 'Verifying desktop…';
    changed();
    final nonce = const Uuid().v4();
    final hmac = Hmac.sha256(), key = SecretKey(utf8.encode(secret));
    Future<Mac> sign(String s) =>
        hmac.calculateMac(utf8.encode(s), secretKey: key);
    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = const Duration(seconds: 8);
    client.connectionFactory = (uri, proxy, proxyPort) async {
      if (uri.host != name || uri.port != p || proxy != null) {
        throw const FormatException();
      }
      final a = (await InternetAddress.lookup(
        name,
        type: InternetAddressType.IPv4,
      )).first;
      if (!localAddress(a)) {
        throw const FormatException();
      }
      final tcp = await Socket.startConnect(a, p);
      return ConnectionTask.fromSocket(
        tcp.socket.then((s) => SecureSocket.secure(s, host: name)),
        tcp.cancel,
      );
    };
    try {
      final ws = await WebSocket.connect(
        'wss://$name:$p/sg/v1',
        customClient: client,
      ).timeout(const Duration(seconds: 12));
      if (g != epoch || closed) {
        await ws.close();
        return;
      }
      socket = ws;
      ws.pingInterval = const Duration(seconds: 20);
      ws.add(jsonEncode({'v': 1, 'type': 'hello', 'nonce': nonce}));
      heartbeat = Timer(const Duration(seconds: 10), () => fail(g));
      await for (final raw in ws) {
        if (g != epoch || closed) {
          break;
        }
        if (raw is! String || raw.length > 1024) {
          throw const FormatException();
        }
        final m = jsonDecode(raw);
        if (m['v'] != 1) {
          throw const FormatException();
        }
        if (!verified) {
          final challenge = m['nonce'];
          if (m['type'] != 'proof' ||
              challenge is! String ||
              challenge.length < 16 ||
              Mac(base64Decode(m['mac'])) !=
                  await sign('desktop/$nonce/$challenge')) {
            throw const FormatException();
          }
          final proof = await sign('phone/$nonce/$challenge');
          if (g != epoch) {
            break;
          }
          ws.add(
            jsonEncode({
              'type': 'proof',
              'v': 1,
              'mac': base64Encode(proof.bytes),
            }),
          );
          heartbeat?.cancel();
          host = name;
          port = p;
          code = secret;
          verified = true;
          state = 'Connection verified';
          await save();
          changed();
          send();
        } else if (m['type'] == 'ack' &&
            waiting != null &&
            waiting == m['id']) {
          final id = waiting!;
          last = now;
          await store.mark(id, true, last);
          await save();
          if (g != epoch) {
            break;
          }
          waiting = null;
          heartbeat?.cancel();
          changed();
          send();
        }
      }
    } catch (_) {
      fail(g);
    } finally {
      client.close(force: true);
      fail(g);
    }
  }

  void fail(int g) {
    if (g == epoch && !closed) {
      disconnect();
      state = 'Desktop unavailable • check Wi-Fi, certificate and pairing code';
      changed();
    }
  }

  Future<void> send() async {
    if (!verified || !sharing || waiting != null || closed) {
      return;
    }
    final g = epoch;
    waiting = '';
    try {
      final rows = await store.read(
        queue: 'desktop',
        ascending: true,
        limit: 1,
      );
      if (g != epoch || closed) {
        return;
      }
      if (rows.isEmpty || !sharing) {
        waiting = null;
        return;
      }
      final row = rows.first;
      waiting = row['id'];
      socket!.add(jsonEncode({'v': 1, 'type': 'record', 'record': row}));
      heartbeat = Timer(const Duration(seconds: 15), () => fail(g));
    } catch (_) {
      fail(g);
    }
  }

  void disconnect() {
    epoch++;
    socket?.close();
    heartbeat?.cancel();
    verified = false;
    waiting = null;
    state = 'Desktop offline';
    if (!closed) {
      changed();
    }
  }

  Future<void> forget() async {
    if (await store.pending(true) > 0) {
      throw StateError('Queued data');
    }
    disconnect();
    host = '';
    code = '';
    last = 0;
    sharing = false;
    await secure.delete(key: 'desktop.${store.uid}');
  }

  void dispose() {
    closed = true;
    disconnect();
  }
}
