import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:uuid/uuid.dart';

import 'packet.dart';

typedef Json = Map<String, dynamic>;
typedef Ref = DocumentReference<Json>;

/// Only the logged-in UID can create records. Administrative relationships
/// live outside the client's writable fields.
class Cloud {
  Cloud(this.uid);
  final String uid;
  FirebaseFirestore get db => FirebaseFirestore.instance;
  Ref get user => db.doc('users/$uid');
  Ref get patient => db.doc('patients/$uid');
  FieldValue get serverTime => FieldValue.serverTimestamp();
  void check() {
    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      throw StateError('Session changed');
    }
  }

  Future<void> register(Json d) async {
    check();
    final nurse = d['request'] == 'Nurse';
    final batch = db.batch();
    batch.set(user, {
      'uid': uid,
      'email': FirebaseAuth.instance.currentUser!.email,
      'name': d['name'],
      'hospital': d['hospital'],
      'requestedRole': d['request'],
      'role': nurse ? 'pending' : 'patient',
      'sharing': false,
      'team': <String, String>{},
      'epoch': 0,
      'createdAt': serverTime,
      'updatedAt': serverTime,
      'consented': serverTime,
      if (nurse)
        'staff': d['staff']
      else ...{
        'dob': d['dob'],
        'contact': d['contact'],
        'patientId': uid,
      },
    });
    if (nurse) {
      batch.set(db.doc('nurseRequests/$uid'), {
        'nurseUid': uid,
        'requestedHospital': d['hospital'],
        'staffId': d['staff'],
        'status': 'pending',
        'requestedAt': serverTime,
      });
    } else {
      batch.set(patient, {
        'ownerUid': uid,
        'patientId': uid,
        'name': d['name'],
        'createdAt': serverTime,
        'updatedAt': serverTime,
      });
    }
    await batch.commit().timeout(const Duration(seconds: 18));
  }

  Future<void> profile(Json data) async {
    check();
    if (data['deletion'] == true) {
      await db.doc('deletionRequests/$uid').set({'requestedAt': serverTime});
      return;
    }
    final batch = db.batch();
    if (data['name'] != null) {
      batch.update(user, {
        'name': data['name'],
        'updatedAt': serverTime,
        if (data.containsKey('contact')) 'contact': data['contact'],
      });
      if (data.containsKey('contact')) {
        batch.update(patient, {'name': data['name'], 'updatedAt': serverTime});
      }
    } else {
      batch.update(user, {
        'sharing': data['sharing'],
        'updatedAt': serverTime,
        if (data['sharing'] == false) ...{
          'epoch': FieldValue.increment(1),
          'team': <String, String>{},
        },
      });
    }
    await batch.commit();
  }

  Future<void> token(String installation, String? token) async {
    check();
    final ref = user.collection('tokens').doc(installation);
    if (token == null) {
      await ref.delete();
      return;
    }
    await ref.set({
      'ownerUid': uid,
      'platform': Platform.operatingSystem,
      'token': token,
      'updatedAt': serverTime,
    });
  }

  Future<void> staffAction(Json data) async {
    check();
    final root = db.doc("patients/${data['patient']}");
    if (data['action'] == 'note') {
      await root.collection('notes').add({
        'actor': uid,
        'text': data['text'],
        'received': now,
        'createdAt': serverTime,
      });
      return;
    }
    final ref = root.collection('alerts').doc(data['id']);
    final ack = data['action'] == 'ack';
    await db.runTransaction((tx) async {
      check();
      final alert = (await tx.get(ref)).data();
      if (alert?['status'] != (ack ? 'active' : 'acknowledged')) {
        throw StateError('Alert already updated');
      }
      tx.update(
        ref,
        ack
            ? {'status': 'acknowledged', 'ackBy': uid, 'ackAt': serverTime}
            : {
                'status': 'resolved',
                'resolvedBy': uid,
                'resolvedAt': serverTime,
              },
      );
      tx.set(ref.collection('events').doc(ack ? 'ack' : 'resolve'), {
        'actor': uid,
        'action': data['action'],
        'at': serverTime,
      });
    });
  }

  Future<int> ingest(List<Json> rows) async {
    check();
    if (rows.isEmpty || rows.any((r) => r['patient'] != uid)) {
      throw StateError('Invalid queue');
    }
    final sorted = [...rows]
      ..sort((a, b) => a['received'].compareTo(b['received']));
    await db.runTransaction((tx) async {
      check();
      final root = (await tx.get(patient)).data()!;
      final prior = root['latest']?['received'] ?? 0;
      final updates = <Ref, Json>{};
      const seconds = int.fromEnvironment('HISTORY_SECONDS', defaultValue: 60);
      for (final raw in sorted) {
        final r = cloudSample(raw);
        final id = r['id'] as String;
        final t = r['received'] as int;
        final warning = r['event'] != null;
        if (r['technical'] == null) {
          final bucket = warning ? id : 'sample_${t ~/ (seconds * 1000)}';
          updates[patient.collection('readings').doc(bucket)] = r;
        }
        if (warning) {
          final historical =
              now - (r['capture'] ?? t) > 60000 ||
              t < prior ||
              r['technical'] == 'Monitoring ended';
          updates[patient.collection('alerts').doc(id)] = {
            ...r,
            'status': historical ? 'historical' : 'active',
            'route': const Uuid().v4(),
            'source': r['technical'] == null ? 'watch' : 'gateway',
            'severity': r['event'] == 'DANGER'
                ? 'critical'
                : r['event'] == 'WARNING'
                ? 'warning'
                : 'technical',
          };
        }
        final ended =
            r['technical'] == 'Monitoring ended' ||
            r['technical'] == 'Watch disconnected';
        updates[patient.collection('sessions').doc(r['session'])] = {
          'patient': uid,
          'device': r['device'],
          'session': r['session'],
          'received': t,
          'connected': r['connected'],
          if (r['sessionStarted'] != null) 'startedAt': r['sessionStarted'],
          if (ended) 'endedAt': t,
        };
        updates[patient.collection('devices').doc(r['device'])] = {
          'patient': uid,
          'device': r['device'],
          'received': t,
          'connected': r['connected'],
          if (r['firmware'] != null) 'firmware': r['firmware'],
        };
      }
      final writes = <Ref, Json>{};
      for (final entry in updates.entries) {
        final existing = (await tx.get(entry.key)).data();
        if (existing != null &&
            (entry.key.parent.id == 'alerts' ||
                existing['received'] >= entry.value['received'])) {
          continue;
        }
        writes[entry.key] = {...entry.value, 'uploadedAt': serverTime};
      }
      final newest = sorted.last;
      if (newest['received'] > prior) {
        tx.update(patient, {
          'latest': cloudSample(newest),
          'updatedAt': serverTime,
        });
      }
      for (final e in writes.entries) {
        tx.set(
          e.key,
          e.value,
          SetOptions(merge: ['devices', 'sessions'].contains(e.key.parent.id)),
        );
        if (e.key.parent.id == 'alerts') {
          tx.set(e.key.collection('events').doc('created'), {
            'action': 'created',
            'actor': uid,
            'at': serverTime,
          });
        }
      }
    }, timeout: const Duration(seconds: 25));
    // The awaited transaction is the server acknowledgement, never cache latency.
    return now;
  }
}

Json cloudSample(Json raw) => {
  for (final k in [
    'patient',
    'device',
    'session',
    'id',
    'received',
    'seq',
    'capture',
    'sessionStarted',
    'technical',
    'event',
    'firmware',
    'signal',
    'lowBattery',
    'position',
    'max',
    'tmp',
    'mpu',
    'alert',
    'buzzer',
    ...bounds.keys,
  ])
    if (raw[k] != null) k: raw[k],
  'connected': raw['technical'] == null,
};
