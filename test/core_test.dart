import 'package:sepsisguard_mobile/data/delivery.dart';
import 'package:sepsisguard_mobile/data/monitor.dart';
import 'package:sepsisguard_mobile/data/cloud.dart' show cloudSample;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sepsisguard_mobile/data/packet.dart';
import 'package:sepsisguard_mobile/data/store.dart';
import 'package:sepsisguard_mobile/features/access.dart';
import 'package:sepsisguard_mobile/features/reports.dart';
import 'package:sepsisguard_mobile/services/desktop.dart';
import 'package:sepsisguard_mobile/services/watch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('empty, disconnected, unavailable and stale server records', () {
    expect(age({}), 'Waiting for first reading');
    expect(transmission({}), 'Waiting for data');
    expect(transmission({'received': now, 'connected': false}), 'Disconnected');
    expect(
      transmission({'received': now, 'max': 'ERROR'}),
      'Sensor unavailable',
    );
    expect(
      transmission({'received': now, 'capture': now - 50000}),
      'Stale reading',
    );
    final sample = cloudSample({
      'received': now,
      'cloud': 1,
      'hr': null,
      'desktop': 2,
    });
    expect(sample.keys, unorderedEquals(['received', 'connected']));
  });
  test(
    'notification routing fails closed after revocation or ambiguous IDs',
    () {
      final a = {'id': 'x', 'patient': 'first', 'route': 'one'};
      final b = {'id': 'x', 'patient': 'second', 'route': 'two'};
      expect(authorizedAlert([a, b], 'two', true), b);
      expect(authorizedAlert([a, b], alertKey(a), true), a);
      expect(authorizedAlert([a, b], 'x', true), isNull);
      expect(authorizedAlert([a], 'two', true), isNull);
      expect(authorizedAlert([a], 'x', false), a);
    },
  );
  final row = <String, dynamic>{
    'v': 1,
    'seq': 2,
    'boot': 'boot1234',
    'hr': 71,
    'alert': 'DANGER',
  };
  List<int> line(RowData r) => utf8.encode('${jsonEncode(r)}\n');
  test('auth, dates and verified role gate', () {
    expect(validate('Work email', 'bad'), isNotNull);
    expect(validate('Password', '123'), isNotNull);
    expect(validate('Confirm password', 'x', 'y'), isNotNull);
    expect(validate('Date of birth', '2010-02-31'), isNotNull);
    expect(routeFor(false, {'role': 'nurse'}), 'verify');
    expect(routeFor(true, {'request': 'Nurse'}), 'pending');
    expect(routeFor(true, {'role': 'patient'}), 'patient');
    expect(routeFor(true, {'role': 'nurse'}), 'nurse');
  });
  test('fragmentation, concatenation, duplicates and sequence gaps', () {
    final d = Decoder(), b = line(row);
    expect(d.feed(b.take(8).toList()), isEmpty);
    final values = d.feed([
      ...b.skip(8),
      ...b,
      ...line({...row, 'seq': 4}),
    ]).toList();
    expect(values.length, 2);
    expect(d.gaps, 1);
    expect(issue(values.first), 'DANGER');
  });
  test('malformed and missing sensor values', () {
    for (final v in [-1, 101, '90']) {
      expect(validatePacket({...row, 'spo2': v}), isNull);
    }
    expect(validatePacket({...row, 'max': 'ERROR'})!['hr'], isNull);
    expect(validatePacket({...row, 'hr': null})!['hr'], isNull);
    final d = Decoder();
    expect(
      d.feed([255, 10, ...List.filled(2100, 42), 10, ...line(row)]).length,
      1,
    );
    expect(d.rejected, 2);
  });
  test('freshness and bounded disconnect recovery', () {
    expect(fresh({'received': 100}, 200), isTrue);
    expect(fresh({'received': 100}, 30100), isFalse);
    expect(
      fresh({'received': 100, 'technical': 'Watch disconnected'}, 101),
      isFalse,
    );
    expect(retrySeconds(0), 1);
    expect(retrySeconds(30), 32);
  });
  test('desktop restricts public hosts and user info', () {
    expect(localAddress(InternetAddress('10.0.1.3')), isTrue);
    expect(localAddress(InternetAddress('8.8.8.8')), isFalse);
    expect(validHost('a@evil.org'), isFalse);
  });
  test('v1 upgrade, encrypted durable queues, duplicates, cleanup and account isolation', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('sg_test');
    final path = '${dir.path}/records.db', factory = databaseFactoryFfi;
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, v) => Store.migrate(db, 0, v),
      ),
    );
    await db.close();
    final key = await Store.aes.newSecretKey();
    Future<Store> open(String name) =>
        Store.open(name, path: path, factory: factory, testKey: key);
    var s = await open('alice');
    expect(
      await s.save(
        'warning',
        'a',
        {...row, 'received': 100},
        cloud: true,
        desktop: true,
      ),
      isTrue,
    );
    expect(await s.save('warning', 'a', row), isFalse);
    await s.prune(1);
    await s.db.close();
    s = await open('alice');
    expect((await s.read(queue: 'cloud')).single['hr'], 71);
    await s.mark('a', false, 200);
    expect(await s.pending(false), 0);
    expect(await s.pending(true), 1);
    await s.db.close();
    s = await open('bob');
    await expectLater(s.read(), throwsA(anything));
    await s.db.close();
    s = await open('alice');
    await s.mark('a', true, 300);
    await s.prune(1);
    expect(await s.read(), isEmpty);
    await s.db.close();
    await dir.delete(recursive: true);
  });
  test('PDF, CSV, gaps and valid statistics', () async {
    final rows = [
      {...row, 'received': 200000, 'session': 'abc', 'patient': '=bad'},
      {...row, 'received': 10, 'hr': null},
    ];
    expect(stats(rows, 0), contains('1 of 2'));
    expect(csv(rows), contains("'=bad"));
    expect(csv(rows), contains('estimated_rr'));
    final bytes = await report(rows, [], 'Test person', 0, 210000);
    expect(ascii.decode(bytes.take(4).toList()), '%PDF');
  });
  test('failed batch backs off, recovers and preserves desktop debt', () async {
    sqfliteFfiInit();
    final key = await Store.aes.newSecretKey();
    final s = await Store.open(
      'case',
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
      testKey: key,
    );
    await s.save(
      'reading',
      'early',
      {'received': 1},
      cloud: true,
      desktop: true,
    );
    await s.save('warning', 'new', {
      'received': 3,
      'alert': 'DANGER',
    }, cloud: true);
    var calls = 0;
    final delivery = Delivery(s, (batch) async {
      expect(batch.first['id'], 'new');
      if (++calls == 1) {
        throw const SocketException('offline');
      }
      return 500;
    });
    await expectLater(delivery.batch(), throwsA(isA<SocketException>()));
    expect(await delivery.batch(), isNull);
    expect(await s.failed(), 2);
    expect(await delivery.batch(force: true), 500);
    expect(await s.pending(false), 0);
    expect(await s.pending(true), 1);
    expect(await s.failed(), 0);
    expect((await s.read(kind: 'reading')).length, 2);
    await s.db.close();
  });
  test('watch loss terminates stream once and invalidates old callbacks', () {
    final events = <RowData>[];
    final w = Watch(() {}, events.add, (_, _) async {})
      ..connected = true
      ..device = 'test'
      ..session = 'testsession';
    w.lost(0, 'test');
    w.lost(0, 'test');
    expect(w.connected, isFalse);
    expect(w.attempt, 1);
    expect(events.single['technical'], 'Watch disconnected');
    w.timer?.cancel();
  });
}
