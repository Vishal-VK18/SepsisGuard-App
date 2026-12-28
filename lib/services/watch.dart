import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:uuid/uuid.dart' as ids;

import '../data/packet.dart';
import 'push.dart';

int retrySeconds(int n) => 1 << n.clamp(0, 5);

class Watch {
  Watch(this.changed, this.accept, this.bind);
  final void Function() changed;
  final void Function(RowData) accept;
  final Future<void> Function(String?, String?) bind;
  late final ble = FlutterReactiveBle();
  static final service = UuidBle.parse('c3ea0100-57a4-4a81-8959-889ce360c001');
  final devices = <String, DiscoveredDevice>{};
  StreamSubscription? scanSub, connection, packets, status;
  Timer? timer;
  String state = 'Waiting for watch', session = '', device = '', serial = '';
  bool connected = false, scanning = false, auto = true, disposed = false;
  int generation = 0, attempt = 0;
  Decoder decoder = Decoder();
  void set(String s) {
    state = s;
    if (!disposed) {
      changed();
    }
  }

  Future<bool> permission() async {
    if (Platform.isAndroid) {
      final sdk = (await DeviceInfoPlugin().androidInfo).version.sdkInt;
      final result =
          await (sdk >= 31
                  ? [Permission.bluetoothScan, Permission.bluetoothConnect]
                  : [Permission.locationWhenInUse])
              .request();
      if (result.values.any((p) => !p.isGranted)) {
        set('Nearby device permission denied • Review app settings');
        return false;
      }
    }
    status ??= ble.statusStream.listen((s) {
      if (s != BleStatus.ready && s != BleStatus.unknown) {
        set('Bluetooth • ${s.name}');
      }
    });
    await ble.initialize();
    return !disposed;
  }

  Future<void> scan() async {
    if (!await permission()) {
      return;
    }
    await scanSub?.cancel();
    timer?.cancel();
    devices.clear();
    scanning = true;
    set('Searching nearby…');
    scanSub = ble
        .scanForDevices(withServices: [service], scanMode: ScanMode.lowLatency)
        .listen(
          (d) {
            devices[d.id] = d;
            changed();
          },
          onError: (_) {
            scanning = false;
            set('Scan failed • ${ble.status.name}');
          },
        );
    timer = Timer(const Duration(seconds: 12), () {
      if (!scanning || disposed) {
        return;
      }
      scanSub?.cancel();
      scanning = false;
      set(
        devices.isEmpty
            ? 'No watches found • ${ble.status.name}'
            : 'Choose your watch',
      );
    });
  }

  Future<void> connect(String id, {bool retry = false}) async {
    final g = ++generation;
    timer?.cancel();
    await scanSub?.cancel();
    scanning = false;
    await packets?.cancel();
    await connection?.cancel();
    if (disposed || g != generation || !await permission()) {
      return;
    }
    if (!retry) {
      connected = false;
      attempt = 0;
    }
    set('Pairing • confirm the watch passkey');
    try {
      await Push.foreground(true);
    } catch (_) {
      set('Background service unavailable • keep the app open');
    }
    if (g != generation || disposed) {
      return;
    }
    connection = ble
        .connectToDevice(
          id: id,
          servicesWithCharacteristicsToDiscover: {
            service: [identity, stream],
          },
          connectionTimeout: const Duration(seconds: 18),
        )
        .listen(
          (s) async {
            if (g != generation) {
              return;
            }
            if (s.connectionState == DeviceConnectionState.disconnected) {
              lost(g, id);
              return;
            }
            if (s.connectionState != DeviceConnectionState.connected) {
              return;
            }
            QualifiedCharacteristic characteristic(UuidBle type) =>
                QualifiedCharacteristic(
                  serviceId: service,
                  characteristicId: type,
                  deviceId: id,
                );
            try {
              await ble.discoverAllServices(id);
              final value = ascii.decode(
                await ble
                    .readCharacteristic(characteristic(identity))
                    .timeout(const Duration(seconds: 45)),
              );
              if (g != generation) {
                return;
              }
              if (!RegExp(r'^SG-[0-9A-F]{12}$').hasMatch(value) ||
                  (serial.isNotEmpty && serial != value)) {
                await stop();
                set('Watch identity mismatch');
                return;
              }
              await bind(id, value);
              if (g != generation) {
                return;
              }
              device = id;
              serial = value;
              session = const ids.Uuid().v4();
              decoder = Decoder();
              connected = true;
              set('Watch connected');
              packets = ble
                  .subscribeToCharacteristic(characteristic(stream))
                  .listen(
                    (bytes) {
                      if (g != generation) {
                        return;
                      }
                      for (final p in decoder.feed(bytes)) {
                        attempt = 0;
                        accept({
                          ...p,
                          'device': serial,
                          'session': session,
                          'received': now,
                        });
                      }
                    },
                    onDone: () => lost(g, id),
                    onError: (_) => lost(g, id),
                  );
            } catch (_) {
              lost(g, id);
            }
          },
          onDone: () => lost(g, id),
          onError: (_) => lost(g, id),
        );
  }

  static final identity = UuidBle.parse('c3ea0101-57a4-4a81-8959-889ce360c001'),
      stream = UuidBle.parse('c3ea0102-57a4-4a81-8959-889ce360c001');
  void lost(int g, String id) {
    if (disposed || generation != g) {
      return;
    }
    generation++;
    packets?.cancel();
    connection?.cancel();
    if (connected) {
      accept({
        'device': serial,
        'session': session,
        'technical': 'Watch disconnected',
        'received': now,
      });
    }
    connected = false;
    if (auto && attempt < 6 && device == id) {
      final delay = retrySeconds(attempt++);
      set('Reconnecting in ${delay}s');
      timer = Timer(Duration(seconds: delay), () => connect(id, retry: true));
    } else {
      set('Connection lost or pairing failed • ${ble.status.name}');
      Push.foreground(false).catchError((_) {});
    }
  }

  Future<void> stop({bool forget = false}) async {
    generation++;
    timer?.cancel();
    scanning = false;
    connected = false;
    await scanSub?.cancel();
    await packets?.cancel();
    await connection?.cancel();
    try {
      await Push.foreground(false);
    } catch (_) {}
    if (forget) {
      await bind(null, null);
      device = '';
      serial = '';
    }
    set('Watch offline');
  }

  void dispose() {
    disposed = true;
    status?.cancel();
    stop();
  }
}

typedef UuidBle = Uuid;
