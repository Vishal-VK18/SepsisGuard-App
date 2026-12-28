import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite/sqflite.dart';

import 'packet.dart';

const secure = FlutterSecureStorage();

class Store {
  Store(this.db, this.uid, this.key);
  final Database db;
  final String uid;
  final SecretKey key;
  static final aes = AesGcm.with256bits();
  static Future<Store> open(
    String uid, {
    DatabaseFactory? factory,
    String? path,
    SecretKey? testKey,
  }) async {
    SecretKey? key = testKey;
    if (key == null) {
      final saved = await secure.read(key: 'db.$uid');
      if (saved == null) {
        key = await aes.newSecretKey();
        await secure.write(
          key: 'db.$uid',
          value: base64Encode(await key.extractBytes()),
        );
      } else {
        key = SecretKey(base64Decode(saved));
      }
    }
    final db = await (factory ?? databaseFactory).openDatabase(
      path ?? '${await getDatabasesPath()}/guard_$uid.db',
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (d, v) => migrate(d, 0, v),
        onUpgrade: migrate,
      ),
    );
    return Store(db, uid, key);
  }

  static Future<void> migrate(Database d, int from, int to) async {
    if (from < 1) {
      await d.execute(
        'CREATE TABLE records(id TEXT PRIMARY KEY, kind TEXT NOT NULL, t INTEGER NOT NULL, saved INTEGER NOT NULL, payload BLOB NOT NULL, cloud INTEGER, desktop INTEGER)',
      );
    }
    if (from < 2 && to >= 2) {
      await d.execute('CREATE INDEX timeline ON records(kind,t DESC)');
      await d.execute('CREATE INDEX pending ON records(cloud,t)');
      await d.execute('CREATE INDEX delivery ON records(desktop,t)');
    }
    if (from < 3 && to >= 3) {
      await d.execute(
        "ALTER TABLE records ADD COLUMN attempts INTEGER NOT NULL DEFAULT 0",
      );
      await d.execute(
        "ALTER TABLE records ADD COLUMN sample INTEGER NOT NULL DEFAULT 0",
      );
      await d.execute("UPDATE records SET sample=1 WHERE kind='reading'");
      await d.execute("CREATE INDEX samples ON records(sample,t DESC)");
    }
  }

  Future<int> failed() async => Sqflite.firstIntValue(
    await db.rawQuery(
      "SELECT COUNT(*) FROM records WHERE cloud IS NULL AND attempts>0",
    ),
  )!;
  Future<void> delivery(List<String> ids, int? at) async {
    final placeholders = List.filled(ids.length, '?').join(',');
    await db.rawUpdate(
      "UPDATE records SET attempts=attempts+1, cloud=? WHERE cloud IS NULL AND id IN ($placeholders)",
      [at, ...ids],
    );
  }

  Future<bool> save(
    String kind,
    String id,
    RowData value, {
    bool cloud = false,
    bool desktop = false,
    bool replace = false,
  }) async {
    final encrypted = await aes.encrypt(
      utf8.encode(jsonEncode(value)),
      secretKey: key,
      aad: utf8.encode('$uid/$kind/$id'),
    );
    final row = {
      'kind': kind,
      'sample':
          kind == 'reading' || kind == 'warning' && value['technical'] == null
          ? 1
          : 0,
      'id': id,
      'payload': encrypted.concatenation(),
      't': value['received'] ?? now,
      'saved': now,
      'cloud': cloud ? null : -1,
      'desktop': desktop ? null : -1,
    };
    return db.transaction((tx) async {
      await tx.insert(
        'records',
        row,
        conflictAlgorithm: replace
            ? ConflictAlgorithm.replace
            : ConflictAlgorithm.ignore,
      );
      return Sqflite.firstIntValue(await tx.rawQuery('SELECT changes()')) == 1;
    });
  }

  Future<List<RowData>> read({
    String? kind,
    String? queue,
    int start = 0,
    int? end,
    int offset = 0,
    int limit = 200,
    bool ascending = false,
  }) async {
    final sample = kind == 'reading';
    final rows = await db.query(
      'records',
      where:
          't BETWEEN ? AND ? ${sample
              ? 'AND sample=1'
              : kind == null
              ? ''
              : 'AND kind=?'} ${queue == 'desktop'
              ? 'AND desktop IS NULL'
              : queue == 'cloud'
              ? 'AND cloud IS NULL'
              : ''}',
      whereArgs: [
        start,
        end ?? 9007199254740991,
        if (!sample && kind != null) kind,
      ],
      orderBy: queue == 'cloud'
          ? "(kind='warning') DESC,attempts ASC,t DESC"
          : ascending
          ? 't ASC'
          : 't DESC',
      limit: limit,
      offset: offset,
    );
    return Future.wait(
      rows.map((r) async {
        final box = SecretBox.fromConcatenation(
          r['payload'] as List<int>,
          nonceLength: 12,
          macLength: 16,
        );
        final data = await aes.decrypt(
          box,
          secretKey: key,
          aad: utf8.encode("$uid/${r['kind']}/${r['id']}"),
        );
        return <String, dynamic>{
          ...jsonDecode(utf8.decode(data)) as RowData,
          'id': r['id'],
          'saved': r['saved'],
          'cloud': r['cloud'],
          'desktop': r['desktop'],
          'kind': r['kind'],
        };
      }),
    );
  }

  Future<void> mark(String id, bool desktop, int at) => db.update(
    'records',
    {desktop ? 'desktop' : 'cloud': at},
    where: 'id=?',
    whereArgs: [id],
  );
  Future<int> pending(bool desktop) async => Sqflite.firstIntValue(
    await db.rawQuery(
      "SELECT COUNT(*) FROM records WHERE ${desktop ? 'desktop' : 'cloud'} IS NULL",
    ),
  )!;
  Future<void> prune(int days) => db.delete(
    'records',
    where: "kind IN ('reading','warning','notification','ack') AND cloud IS NOT NULL AND desktop IS NOT NULL AND t < ?",
    whereArgs: [now - days * 86400000],
  );
}
