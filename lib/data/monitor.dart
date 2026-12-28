import 'delivery.dart';
import '../design.dart' show Notice;

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:uuid/uuid.dart';

import '../features/access.dart';
import '../services/desktop.dart';
import '../services/watch.dart';
import '../services/push.dart';
import 'packet.dart';
import 'store.dart';

String alertKey(Json a) => "${a['patient']}/${a['id']}";

Json? authorizedAlert(Iterable<Json> visible, String route, bool nurse) {
  final matches = visible.where(
    (a) =>
        alertKey(a) == route ||
        (nurse ? a['route'] == route : a['id'] == route),
  );
  return matches.length == 1 ? matches.first : null;
}

class Monitor {
  Monitor(this.uid, this.nurse, this.refresh);
  final String uid;
  String? hospitalId;
  final bool nurse;
  final void Function() refresh;
  late final db = FirebaseFirestore.instance;
  final people = <String, Json>{},
      live = <String, Json>{},
      alerts = <String, List<Json>>{},
      notes = <String, List<Json>>{};
  final feeds = <String, List<StreamSubscription>>{};
  StreamSubscription? assignments, rotation;
  Store? store;
  Delivery? delivery;
  Watch? watch;
  Desktop? desktop;
  Timer? tick;
  bool disposed = false,
      loading = true,
      uploading = false,
      online = false,
      sync = true,
      interrupted = false;
  String? selected, error, problem, notice;
  int pending = 0, outbox = 0, lastCloud = 0, lastRemote = 0, started = 0;
  Json? latest;
  final recent = <Json>[], localAlerts = <Json>[], notificationsLog = <Json>[];
  Future<void> logNotice(String id, String text, int t) async {
    final row = {'event': text, 'received': t, 'enabled': Push.enabled};
    await store!.save('notification', 'notice_$id', row);
    notificationsLog.insert(0, row);
    if (notificationsLog.length > 100) {
      notificationsLog.removeLast();
    }
    change();
  }

  String? previous;
  Future<void> writes = Future.value();
  String get patient => nurse ? selected ?? '' : uid;
  Json? get current => nurse ? live[selected] : latest;
  bool get streaming =>
      fresh(current) &&
      (nurse
          ? (online && current?['connected'] == true)
          : watch?.connected == true && current?['session'] == watch?.session);
  void change() {
    if (!disposed) {
      refresh();
    }
  }

  List<Json> get allAlerts {
    final map = <String, Json>{
      for (final a in localAlerts) alertKey(a): a,
      for (final entry in alerts.entries)
        if (!nurse || people.containsKey(entry.key))
          for (final a in entry.value) alertKey(a): a,
    };
    return map.values.toList()
      ..sort((a, b) => b['received'].compareTo(a['received']));
  }

  Future<void> init() async {
    try {
      store = await Store.open(uid);
      if (disposed) {
        await store!.db.close();
        return;
      }
      final prefs = (await store!.read(kind: 'prefs')).firstOrNull ?? {};
      sync = prefs['sync'] ?? true;
      Push.enabled = prefs['push'] ?? false;
      if (Push.enabled) {
        notifications(true).catchError((_) {
          notice = 'Check notification permissions';
          change();
        });
      }
      if (nurse) {
        assignments = db
            .collection('users/$uid/assigned')
            .where('active', isEqualTo: true)
            .where('hospitalId', isEqualTo: hospitalId)
            .snapshots(includeMetadataChanges: true)
            .listen(
              (s) {
                if (disposed) {
                  return;
                }
                online = !s.metadata.isFromCache;
                final ids = online
                    ? s.docs.map((d) => d.id).toSet()
                    : <String>{};
                for (final id in {...people.keys, ...feeds.keys}) {
                  if (!ids.contains(id)) {
                    remove(id);
                  }
                }
                if (online) {
                  lastRemote = now;
                  for (final d in s.docs) {
                    if (d.data()['nurseUid'] != uid ||
                        d.data()['patientId'] != d.id) {
                      continue;
                    }
                    subscribe(d.id);
                  }
                }
                loading = false;
                change();
              },
              onError: (_) {
                for (final id in {...people.keys, ...feeds.keys}) {
                  remove(id);
                }
                online = false;
                loading = false;
                notice = 'Assignments unavailable';
                change();
              },
            );
      } else {
        final binding = (await store!.read(kind: 'binding')).firstOrNull;
        latest = (await store!.read(kind: 'reading', limit: 1)).firstOrNull;
        recent.addAll(await store!.read(kind: 'reading'));
        localAlerts.addAll(await store!.read(kind: 'warning', limit: 500));
        notificationsLog.addAll(
          await store!.read(kind: 'notification', limit: 100),
        );
        final feedback = await store!.read(kind: 'ack', limit: 500);
        for (final cached in feedback) {
          final index = localAlerts.indexWhere(
            (e) => e['id'] == cached['eventId'],
          );
          if (index >= 0) {
            localAlerts[index].addAll(
              Map<String, dynamic>.from(cached['feedback']),
            );
          }
        }
        lastCloud = SqTime.from(
          (await store!.db.rawQuery('SELECT MAX(cloud) AS t FROM records'))
              .first['t'],
        );
        delivery = Delivery(store!, Cloud(uid).ingest);
        delivery!.failedCount = await store!.failed();
        desktop = Desktop(store!, () {
          change();
          if (!disposed) {
            counts().catchError((_) {
              notice = 'Unable to read delivery status';
            });
          }
        });
        await desktop!.load();
        if (disposed) {
          return;
        }
        watch =
            Watch(change, receive, (id, serial) async {
                if (disposed) {
                  throw StateError('Session closed');
                }
                if (serial != null) {
                  final owner = await secure.read(key: 'binding.$serial');
                  if (owner != null && owner != uid) {
                    throw StateError('Watch already bound');
                  }
                  await secure.write(key: 'binding.$serial', value: uid);
                } else if (watch!.serial.isNotEmpty) {
                  await secure.delete(key: 'binding.${watch!.serial}');
                }
                await store!.save('binding', 'binding', {
                  'device': id,
                  'serial': serial,
                }, replace: true);
              })
              ..device = binding?['device'] ?? ''
              ..serial = binding?['serial'] ?? ''
              ..auto = prefs['auto'] ?? true;
        subscribe(uid);
        await counts();
        loading = false;
        flush();
      }
      tick = Timer.periodic(const Duration(seconds: 5), (_) {
        if (!nurse) {
          if (watch!.connected &&
              started > 0 &&
              now - started > 30000 &&
              !fresh(latest) &&
              !interrupted) {
            interrupted = true;
            receive({
              'received': now,
              'technical': 'Monitoring interrupted',
              'session': watch!.session,
              'device': watch!.serial,
            });
          }
          flush();
          desktop!.send();
        }
        change();
      });
    } catch (_) {
      error = 'Local storage unavailable. Check free space and device security. Reopen the app to retry.';
    }
    change();
  }

  Future<void> preferences() async {
    await store!.save('prefs', 'prefs', {
      'sync': sync,
      'auto': watch?.auto,
      'push': Push.enabled,
    }, replace: true);
  }

  Future<void> notifications(bool on) async {
    await rotation?.cancel();
    if (on) {
      final f = FirebaseMessaging.instance;
      final settings = await f.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        throw Notice('Enable notifications in system settings.');
      }
      if (disposed) {
        return;
      }
      Push.enabled = true;
      rotation = f.onRegistered.listen((t) {
        Push.register(t, uid).catchError((_) {
          notice = 'Push registration failed';
          change();
        });
      });
      await f.setAutoInitEnabled(true);
      await f.register();
    } else {
      await Push.detach(uid);
      await Push.clear();
    }
    await preferences();
    change();
  }

  void remove(String id) {
    for (final sub in feeds.remove(id) ?? <StreamSubscription>[]) {
      sub.cancel();
    }
    live.remove(id);
    alerts.remove(id);
    notes.remove(id);
    people.remove(id);
    if (selected == id) {
      selected = null;
    }
    change();
  }

  void subscribe(String id) {
    if (feeds.containsKey(id)) {
      return;
    }
    final subs = <StreamSubscription>[];
    feeds[id] = subs;
    bool allowed() => !disposed && identical(feeds[id], subs);
    void denied(dynamic e) {
      if (allowed()) {
        remove(id);
        notice = 'Remote access unavailable or revoked';
        change();
      }
    }

    if (nurse) {
      subs.add(
        db.doc('patients/$id').snapshots(includeMetadataChanges: true).listen((
          s,
        ) {
          if (!allowed()) {
            return;
          }
          if (s.metadata.isFromCache) {
            live.remove(id);
            people.remove(id);
            alerts.remove(id);
            notes.remove(id);
          } else {
            final p = s.data();
            if (p == null || p['hospitalId'] != hospitalId) {
              remove(id);
              return;
            }
            people[id] = {
              'name': p['name'],
              'ward': p['ward'] ?? '—',
              'bed': p['bed'] ?? '—',
              'team': p['team'] ?? [],
            };
            lastRemote = now;
            live[id] = s.data()?['latest'] == null
                ? {}
                : Map<String, dynamic>.from(s.data()!['latest']);
          }
          change();
        }, onError: denied),
      );
    }
    void list(String path, Map<String, List<Json>> dest, int count) {
      subs.add(
        db
            .collection('patients/$id/$path')
            .orderBy('received', descending: true)
            .limit(count)
            .snapshots(includeMetadataChanges: true)
            .listen((s) {
              if (!allowed()) {
                return;
              }
              if (!s.metadata.isFromCache) {
                lastRemote = now;
                dest[id] = [
                  for (final d in s.docs)
                    {
                      ...d.data(),
                      'id': d.id,
                      'patient': id,
                      for (final k in ['ackAt', 'resolvedAt'])
                        if (d.data()[k] is Timestamp)
                          k: (d.data()[k] as Timestamp).millisecondsSinceEpoch,
                    },
                ];
                if (!nurse && path == 'alerts') {
                  for (final change in s.docChanges) {
                    final a = change.doc.data();
                    if (a == null || a['status'] == 'active') {
                      continue;
                    }
                    final index = localAlerts.indexWhere(
                      (e) => e['id'] == change.doc.id,
                    );
                    if (index < 0) {
                      continue;
                    }
                    final feedback = {
                      for (final k in [
                        'status',
                        'ackAt',
                        'ackBy',
                        'resolvedAt',
                        'resolvedBy',
                      ])
                        if (a[k] != null)
                          k: a[k] is Timestamp
                              ? (a[k] as Timestamp).millisecondsSinceEpoch
                              : a[k],
                    };
                    localAlerts[index].addAll(feedback);
                    store!
                        .save('ack', 'ack_${change.doc.id}', {
                          'eventId': change.doc.id,
                          'received': a['received'],
                          'feedback': feedback,
                        }, replace: true)
                        .catchError((_) {
                          notice = 'Cannot cache alert update';
                          return false;
                        });
                  }
                }
              } else if (nurse) {
                dest.remove(id);
              }
              change();
            }, onError: denied),
      );
    }

    list('alerts', alerts, 200);
    if (nurse) {
      list('notes', notes, 50);
    }
  }

  Future<void> counts() async {
    pending = await store!.pending(false);
    outbox = await store!.pending(true);
  }

  void receive(Json p) {
    if (disposed || nurse) {
      return;
    }
    final t = p['received'] as int, technical = p['technical'] != null;
    if (!technical) {
      if (latest?['session'] != p['session']) {
        lastQueued = 0;
        previous = null;
        started = t;
      }
      latest = p;
      interrupted = false;
    }
    final warning = issue(p);
    final event = warning != null && warning != previous;
    previous = warning;
    final id = technical
        ? const Uuid().v4()
        : "${p['device']}_${p['boot']}_${p['seq']}";
    final row = <String, dynamic>{
      ...p,
      'patient': uid,
      'id': id,
      'event': event ? warning : null,
      'status':
          p['technical'] == 'Monitoring ended' ||
              (p['capture'] != null && t - p['capture'] > 60000)
          ? 'historical'
          : 'active',
      'connected': !technical,
      if (!technical) 'sessionStarted': started,
    };
    if (!technical) {
      recent.insert(0, row);
      if (recent.length > 300) {
        recent.removeLast();
      }
    }
    if (event) {
      localAlerts.insert(0, row);
      if (row["status"] == "active") {
        Push.notify(id).catchError((_) {
          notice = 'Local notification unavailable';
          change();
        });
      }
    }
    change();
    final share = desktop!.sharing;
    final saveCloud =
        event ||
        technical ||
        lastQueued == 0 ||
        t - lastQueued >=
            const int.fromEnvironment('LIVE_SECONDS', defaultValue: 10) * 1000;
    if (saveCloud) {
      lastQueued = t;
    }
    writes = writes
        .then((_) async {
          final saved = await store!.save(
            event ? 'warning' : 'reading',
            id,
            row,
            cloud: saveCloud,
            desktop: share,
          );
          if (!saved) {
            return;
          }

          if (event) {
            await logNotice(id, warning, t);
          }
          await counts();
          change();
          desktop?.send();
          if (saveCloud) {
            flush(force: event);
          }
        })
        .catchError((_) {
          error = 'Reading could not be saved. Check available storage immediately.';
          change();
        });
  }

  int lastQueued = 0;
  int get failed => delivery?.failedCount ?? 0;
  int get done => delivery?.completed ?? 0;
  Future<void> flush({bool force = false}) async {
    final q = delivery;
    if (nurse ||
        uploading ||
        !sync ||
        disposed ||
        q == null ||
        !force && !q.due(now)) {
      return;
    }
    if (pending == 0 && !force) {
      return;
    }
    uploading = true;
    if (pending > 0) {
      change();
    }
    try {
      while (!disposed && sync) {
        final at = await q.batch(force: force);
        if (at == null) {
          break;
        }
        lastCloud = at;
        problem = null;
        await counts();
        change();
      }
    } catch (_) {
      if (problem == null && !disposed) {
        Push.notify('sync_$uid').catchError((_) {});
        try {
          await logNotice('sync_$now', 'Synchronization interrupted', now);
        } catch (_) {
          notice = 'Cannot save notification history';
        }
      }
      problem = 'Cloud delivery interrupted • records queued';
    } finally {
      uploading = false;
      change();
    }
  }

  Future<List<Json>> history(String id, int start, int end) async {
    if (nurse) {
      if (!people.containsKey(id)) {
        return [];
      }
      final query = db
          .collection('patients/$id/readings')
          .where('received', isGreaterThanOrEqualTo: start)
          .where('received', isLessThanOrEqualTo: end)
          .orderBy('received', descending: true)
          .limit(2000);
      final snap = await query.get(const GetOptions(source: Source.server));
      return people.containsKey(id)
          ? snap.docs.map((d) => d.data()).toList()
          : [];
    }
    if (id != uid) {
      return [];
    }
    return (await store!.read(
      kind: 'reading',
      start: start,
      end: end,
      limit: 2000,
    )).where((r) => r['technical'] == null).toList();
  }

  Future<void> shutdown() async {
    if (disposed) {
      return;
    }
    disposed = true;
    Push.enabled = false;
    Push.route.value = null;
    Push.seen.clear();
    tick?.cancel();
    assignments?.cancel();
    rotation?.cancel();
    for (final id in feeds.keys.toList()) {
      remove(id);
    }
    watch?.dispose();
    desktop?.dispose();
    await writes;
    await store?.db.close();
  }
}

class SqTime {
  static int from(dynamic n) => n is int && n > 0 ? n : 0;
}
