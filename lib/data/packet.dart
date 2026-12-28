import 'dart:convert';

typedef RowData = Map<String, dynamic>;
int get now => DateTime.now().millisecondsSinceEpoch;
bool fresh(RowData? r, [int? at]) {
  if (r == null || r['received'] is! int || r['technical'] != null) {
    return false;
  }
  final age = (at ?? now) - (r['received'] as int);
  final capture = r['capture'];
  return age >= 0 &&
      age < 30000 &&
      (capture == null ||
          capture is int &&
              (at ?? now) - capture < 30000 &&
              capture <= (at ?? now) + 5000);
}

const keys = ['hr', 'spo2', 'temp', 'rr'],
    labels = [
      'Heart rate',
      'Blood oxygen',
      'TMP117 temperature',
      'Respiratory rate • Estimated',
    ],
    units = ['BPM', '%', '°C', 'breaths/min'],
    pics = ['Heart', 'Oxygen', 'Thermometer', 'Lungs'];
const bounds = {
  'hr': (1, 300),
  'spo2': (0, 100),
  'temp': (-50, 150),
  'rr': (1, 300),
  'battery': (0, 100),
  'angle': (-360, 360),
  'ir': (0, 10000000),
  'red': (0, 10000000),
  'voltage': (0, 10),
  'ax': (-200, 200),
  'ay': (-200, 200),
  'az': (-200, 200),
  'gx': (-100, 100),
  'gy': (-100, 100),
  'gz': (-100, 100),
};
const enums = {
  'position': [
    'Sitting',
    'Standing',
    'Supine',
    'Left side',
    'Right side',
    'Resting',
    'Unknown',
  ],
  'alert': ['NORMAL', 'DANGER', 'WARNING'],
  'max': ['OK', 'ERROR', 'NO FINGER', 'NOT FOUND'],
  'tmp': ['OK', 'ERROR', 'NOT FOUND'],
  'mpu': ['OK', 'ERROR', 'NOT FOUND'],
  'signal': ['poor', 'good'],
  'buzzer': ['ON', 'OFF'],
};
RowData? validatePacket(dynamic data) {
  if (data is! RowData ||
      data['v'] != 1 ||
      data['seq'] is! int ||
      data['seq'] < 0 ||
      data['seq'] > 4294967295 ||
      data['boot'] is! String ||
      !RegExp(r'^[a-zA-Z0-9_-]{8,40}$').hasMatch(data['boot'])) {
    return null;
  }
  for (final e in data.entries) {
    final k = e.key, v = e.value;
    if (['v', 'boot', 'seq'].contains(k)) {
      continue;
    }
    if (bounds.containsKey(k)) {
      final (lo, hi) = bounds[k]!;
      if (v != null && (v is! num || !v.isFinite || v < lo || v > hi)) {
        return null;
      }
    } else if (enums.containsKey(k)) {
      if (!enums[k]!.contains(v)) {
        return null;
      }
    } else if (k == 'capture') {
      if (v is! int || v <= 0 || v > now + 5000) {
        return null;
      }
    } else if (k == 'firmware') {
      if (v is! String || v.isEmpty || v.length > 40) {
        return null;
      }
    } else if (k == 'lowBattery') {
      if (v is! bool) {
        return null;
      }
    } else {
      return null;
    }
  }
  for (final e in {
    'tmp': ['temp'],
    'max': ['hr', 'spo2'],
    'mpu': ['rr', 'position', 'angle', 'ax', 'ay', 'az', 'gx', 'gy', 'gz'],
  }.entries) {
    if (data[e.key] != null && data[e.key] != 'OK') {
      for (final field in e.value) {
        data.remove(field);
      }
    }
  }
  return data.length > 3 ? data : null;
}

class Decoder {
  final buffer = <int>[];
  bool discard = false;
  int rejected = 0, gaps = 0;
  final last = <String, int>{};
  Iterable<RowData> feed(List<int> bytes) sync* {
    for (final b in bytes) {
      if (b != 10) {
        if (buffer.length >= 2048) {
          discard = true;
        } else {
          buffer.add(b);
        }
        continue;
      }
      final line = buffer.toList();
      buffer.clear();
      if (discard) {
        discard = false;
        rejected++;
        continue;
      }
      RowData? packet;
      try {
        packet = validatePacket(jsonDecode(utf8.decode(line)));
      } on FormatException {
        packet = null;
      }
      if (packet == null) {
        rejected++;
        continue;
      }
      final String boot = packet['boot'];
      final int seq = packet['seq'];
      final old = last[boot];
      if (old != null && seq <= old) {
        continue;
      }
      if (old != null) {
        gaps += seq - old - 1;
      }
      last[boot] = seq;
      yield packet;
    }
  }
}

String? issue(RowData p) {
  if (p['alert'] == 'DANGER' || p['alert'] == 'WARNING') {
    return p['alert'];
  }
  if (p['technical'] != null) {
    return p['technical'];
  }
  if (p['lowBattery'] == true) {
    return 'Low battery';
  }
  if (p['signal'] == 'poor') {
    return 'Poor signal';
  }
  for (final k in ['max', 'tmp', 'mpu']) {
    if (p[k] != null && p[k] != 'OK') {
      return '$k • ${p[k]}';
    }
  }
  return null;
}

String stamp(dynamic ms) => ms is int
    ? DateTime.fromMillisecondsSinceEpoch(ms).toString().substring(0, 19)
    : '—';
String transmission(RowData? r) {
  if (r == null || r['received'] is! int) return 'Waiting for data';
  if (r['connected'] == false || r['technical'] != null) return 'Disconnected';
  if (!fresh(r)) return 'Stale reading';
  if (!keys.any((k) => r[k] != null)) return 'Sensor unavailable';
  return 'Live';
}

String age(RowData? r) {
  if (r == null || r['received'] is! int) {
    return 'Waiting for first reading';
  }
  final seconds = (now - (r['received'] as int)) ~/ 1000;
  return seconds < 0
      ? 'Check device clock'
      : seconds < 60
      ? '${seconds}s ago'
      : '${seconds ~/ 60} min ago';
}
