import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart' show PdfPoint;
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/packet.dart';
import '../design.dart';

String stats(List<RowData> rows, int i) {
  final values = rows.map((r) => r[keys[i]]).whereType<num>().toList();
  if (values.isEmpty) {
    return 'No valid samples';
  }
  return 'Min ${values.reduce(math.min)}  •  Avg ${(values.reduce((a, b) => a + b) / values.length).toStringAsFixed(1)}  •  Max ${values.reduce(math.max)} ${units[i]}\n${values.length} of ${rows.length} samples available';
}

List<List<Offset>> points(List<RowData> data, int i) {
  final key = keys[i], values = data.map((r) => r[key]).whereType<num>();
  if (values.isEmpty) {
    return [];
  }
  final low = values.reduce(math.min), high = values.reduce(math.max);
  final first = data.first['received'] as int,
      span = math.max(1, (data.last['received'] as int) - first);
  final lines = <List<Offset>>[];
  RowData? prev;
  for (final r in data) {
    final v = r[key];
    if (v == null) {
      prev = null;
      continue;
    }
    if (prev == null ||
        prev['session'] != r['session'] ||
        r['received'] - prev['received'] > 90000) {
      lines.add([]);
    }
    lines.last.add(
      Offset(
        (r['received'] - first) / span,
        high == low ? 0.5 : 0.94 - .88 * (v - low) / (high - low),
      ),
    );
    prev = r;
  }
  return lines;
}

class Trace extends CustomPainter {
  Trace(this.lines);
  final List<List<Offset>> lines;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..strokeWidth = 1
      ..color = foam;
    for (int i = 0; i <= 4; i++) {
      canvas.drawLine(
        Offset(0, size.height * i / 4),
        Offset(size.width, size.height * i / 4),
        p,
      );
    }
    p
      ..strokeWidth = 2
      ..color = forest
      ..strokeCap = StrokeCap.round;
    for (final line in lines) {
      Offset? last;
      for (final v in line) {
        final o = Offset(v.dx * size.width, v.dy * size.height);
        if (last != null) {
          canvas.drawLine(last, o, p);
        } else {
          canvas.drawCircle(o, 2, p);
        }
        last = o;
      }
    }
  }

  @override
  bool shouldRepaint(Trace old) => old.lines != lines;
}

Widget trend(List<RowData> data, int i, {bool large = false}) {
  final lines = points(data, i);
  return panel(
    stack([
      title('${labels[i]} • ${units[i]}', 16),
      if (lines.isNotEmpty) ...[
        AnimatedSize(
          duration: fast,
          child: SizedBox(
            height: large ? 320 : 125,
            width: double.infinity,
            child: CustomPaint(painter: Trace(lines)),
          ),
        ),
        sub(
          '${stamp(data.first['received'])} – ${stamp(data.last['received'])}',
        ),
      ],
      sub(stats(data, i)),
    ]),
  );
}

String csv(List<RowData> rows) {
  final columns = [
    'patient',
    'session',
    'device',
    'seq',
    'capture',
    'received',
    'saved',
    'cloud',
    'desktop',
    'hr',
    'spo2',
    'temp',
    'rr',
    'position',
    'signal',
    'tmp',
    'max',
    'mpu',
    'alert',
    'event',
  ];
  String escape(dynamic v) {
    var s = v?.toString() ?? '';
    if (v is String && RegExp(r'^[\s=+@-]').hasMatch(s)) {
      s = "'$s";
    }
    return '"${s.replaceAll('"', '""')}"';
  }

  return [
    columns.join(',').replaceFirst(',rr,', ',estimated_rr,'),
    for (final r in rows)
      columns
          .map(
            (k) => escape(
              (k == 'cloud' || k == 'desktop') && r[k] == -1 ? null : r[k],
            ),
          )
          .join(','),
  ].join('\r\n');
}

Future<Uint8List> report(
  List<RowData> rows,
  List<RowData> events,
  String identity,
  int from,
  int until,
) async {
  final doc = pw.Document();
  final font = pw.Font.ttf(await rootBundle.load('assets/fonts/Jakarta.ttf'));
  final sorted = rows.reversed.toList();
  int elapsed = 0;
  final gaps = <String>[];
  for (int i = 1; i < sorted.length; i++) {
    final a = sorted[i - 1], b = sorted[i];
    final int dt = b['received'] - a['received'];
    if (dt > 90000 || a['session'] != b['session']) {
      gaps.add('${stamp(a['received'])} to ${stamp(b['received'])}');
    } else {
      elapsed += dt;
    }
  }
  doc.addPage(
    pw.MultiPage(
      maxPages: 240,
      theme: pw.ThemeData.withFont(base: font),
      build: (_) => [
        pw.Text(
          'SepsisGuard   /   Monitoring summary',
          style: const pw.TextStyle(fontSize: 21),
        ),
        pw.Text(identity),
        pw.Text('${stamp(from)} to ${stamp(until)} • local time'),
        pw.Text(
          '${rows.length} samples • ${elapsed ~/ 1000} s observed between samples within sessions (gaps over 90 s excluded). Poor signal flags: ${rows.where((r) => r['signal'] == 'poor').length}.',
        ),
        pw.Text(
          'Prototype. Latest 2,000 samples and loaded warning history only. No diagnosis.',
        ),
        for (int i = 0; i < 4; i++)
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(height: 14),
              pw.Text(labels[i], style: const pw.TextStyle(fontSize: 15)),
              pw.Text(stats(rows, i)),
              pw.CustomPaint(
                size: const PdfPoint(420, 56),
                painter: (canvas, size) {
                  for (final line in points(sorted, i)) {
                    final start = line.first;
                    canvas.moveTo(420 * start.dx, 56 * (1 - start.dy));
                    for (final o in line) {
                      canvas.lineTo(420 * o.dx, 56 * (1 - o.dy));
                    }
                    canvas.strokePath();
                  }
                },
              ),
            ],
          ),
        pw.Text(
          'Session breaks and intervals over 90 seconds • ${gaps.length}',
        ),
        for (final gap in gaps) pw.Text(gap),
        pw.Text('Recorded warnings • ${events.length}'),
        for (final e in events)
          pw.Text("${stamp(e['received'])} • ${e['event']} • ${e['status']}"),
      ],
    ),
  );
  return doc.save();
}

class ExportPanel extends StatelessWidget {
  const ExportPanel({
    super.key,
    required this.rows,
    required this.events,
    required this.identity,
    required this.from,
    required this.until,
    required this.allowed,
  });
  final List<RowData> rows, events;
  final String identity;
  final int from, until;
  final bool Function() allowed;
  @override
  Widget build(BuildContext context) {
    Future<void> share(bool pdf) async {
      if (!await confirm(
        context,
        'Confirm secure export',
        'This file contains private health information. Share only with an approved recipient.',
      )) {
        return;
      }
      final dir = await (await getTemporaryDirectory()).createTemp('sg-');
      try {
        final file = File('${dir.path}/SepsisGuard.${pdf ? 'pdf' : 'csv'}');
        if (pdf) {
          await file.writeAsBytes(
            await report(rows, events, identity, from, until),
          );
        } else {
          await file.writeAsString(csv(rows));
        }
        if (!context.mounted || !allowed()) {
          return;
        }
        final box = context.findRenderObject() as RenderBox;
        final result = await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path)],
            sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
          ),
        );
        if (result.status == ShareResultStatus.success && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('File handed to sharing service')),
          );
        }
      } finally {
        await dir.delete(recursive: true);
      }
    }

    return stack([
      title(identity, 18),
      SizedBox(
        height: 370,
        child: PdfPreview(
          build: (_) => report(rows, events, identity, from, until),
          allowPrinting: false,
          allowSharing: false,
          useActions: false,
          canDebug: false,
        ),
      ),
      Busy('Share PDF', () => share(true)),
      Busy('Export CSV', () => share(false)),
    ]);
  }
}
