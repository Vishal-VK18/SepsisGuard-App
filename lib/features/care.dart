part of 'home.dart';

extension _Care on _HomeState {
  List<Widget> patientHome() => [
    tile(
      m.watch!.state,
      '${age(m.latest)} • ${m.pending} pending\nCare sharing ${profile['sharing'] == true ? 'enabled' : 'off'}',
      pic: 'Guardy_Phone',
      tap: () => go('Connections'),
    ),
    panel(
      Row(
        children: [
          Expanded(
            child: stack([
              sub(m.streaming ? '● LIVE SESSION' : 'WATCH MONITORING'),
              title(
                m.streaming
                    ? 'Monitoring active'
                    : m.watch!.connected
                    ? 'Waiting for readings'
                    : 'Let’s connect your watch',
                21,
              ),
              sub(
                'Cloud receipt • ${stamp(m.lastCloud == 0 ? null : m.lastCloud)}',
              ),
              action(
                m.watch!.connected ? 'View details' : 'Find my watch',
                () => go(m.watch!.connected ? 'Monitor' : 'My Watch'),
              ),
            ], gap: 6),
          ),
          Motion(art(m.streaming ? 'Guardy_Wave' : 'Guardy_Search', 106)),
        ],
      ),
      color: jade,
    ),
    Row(
      children: [
        Expanded(child: title('Live vitals')),
        TextButton(
          onPressed: () => go('Monitor'),
          child: const Text('View all'),
        ),
      ],
    ),
    ...grid(),
    position(),
    title('Recent warnings', 19),
    ...alertTiles(m.allAlerts.take(3)),
    sub('Prototype • Use your usual emergency contact pathway.'),
  ];
  Widget position() => tile(
    'Body position',
    m.streaming ? (m.current?['position'] ?? 'Unavailable') : '—',
    pic: picPosition(m.current),
    tap: () => go('Position'),
  );
  String picPosition(Json? r) =>
      ((enums['position']!.contains(r?['position'])
                  ? r!['position']
                  : 'Unknown')
              as String)
          .replaceAll(' ', '_');
  List<Widget> grid() => [
    for (int i = 0; i < 4; i += 2)
      if (MediaQuery.textScalerOf(context).scale(16) > 20 ||
          MediaQuery.sizeOf(context).width < 350) ...[
        card(i),
        card(i + 1),
      ] else
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Expanded(child: card(i)),
              Expanded(child: card(i + 1)),
            ],
          ),
        ),
  ];
  Widget card(int i, {bool big = false}) {
    final value = m.streaming ? (m.current?[keys[i]]) : null;
    return enter(
      panel(
        stack([
          title(labels[i], big ? 20 : 14),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              AnimatedSwitcher(
                duration: fast,
                child: Text(
                  '${value ?? '—'}',
                  key: ValueKey(value),
                  style: TextStyle(
                    fontSize: big ? 36 : 26,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(units[i], style: const TextStyle(fontSize: 11)),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: big
                    ? sub(age(m.current))
                    : Align(
                        alignment: Alignment.centerLeft,
                        child: CircleAvatar(
                          radius: 14,
                          backgroundColor: white,
                          child: art('icons/Open_Detail', 17),
                        ),
                      ),
              ),
              Flexible(
                flex: 2,
                child: Motion(
                  art(pics[i], big ? 106 : 54),
                  mode: pics[i],
                  active: value != null,
                ),
              ),
            ],
          ),
        ], gap: 5),
        pad: 13,
        color: [lilac, jade, sun, lemon][i],
        tap: big
            ? null
            : () {
                vital = i;
                go('Vital');
              },
      ),
      i,
    );
  }

  int priority(String id) =>
      m.alerts[id]
          ?.where((a) => a['status'] == 'active')
          .fold<int>(0, (n, a) => n + (a['event'] == 'DANGER' ? 1000 : 1)) ??
      0;
  List<Widget> nurseHome() {
    final active = m.allAlerts.where(
      (a) => ['active', 'acknowledged'].contains(a['status']),
    );
    final count = m.live.values
        .where((r) => fresh(r) && r['connected'] == true)
        .length;
    return [
      tile(
        profile['hospital'] ?? 'Care team',
        'Ward ${profile['ward'] ?? '—'} • ${m.online ? 'Server confirmed' : 'Offline'}\nLast update ${stamp(m.lastRemote == 0 ? null : m.lastRemote)}',
        pic: 'Guardy_Review',
        color: jade,
      ),
      for (final pair in [
        [
          ('Assigned', m.people.length, jade, 'Patient'),
          ('Transmitting', count, sun, 'Guardy_Phone'),
        ],
        [
          ('Open alerts', active.length, lilac, 'Guardy_Shield'),
          (
            'Unacknowledged',
            active.where((a) => a['status'] == 'active').length,
            lemon,
            'Guardy_Mail',
          ),
        ],
      ])
        Row(
          spacing: 10,
          children: [
            for (final (name, n, color, pic) in pair)
              Expanded(
                child: panel(
                  stack([
                    title(name, 14),
                    Row(
                      children: [
                        Expanded(child: title('$n', 30)),
                        Flexible(child: art(pic, 55)),
                      ],
                    ),
                  ]),
                  color: color,
                  tap: () => go(
                    name == 'Assigned' || name == 'Transmitting'
                        ? 'Patients'
                        : 'Alerts',
                  ),
                ),
              ),
          ],
        ),
      sub('${m.people.length - count} without a fresh transmission'),
      title('Recent alerts'),
      ...alertTiles(m.allAlerts.take(3)),
      tile('Assigned patients', 'View all', tap: () => go('Patients')),
      ...m.people.keys.take(5).map(person),
    ];
  }

  Widget person(String id) {
    final p = m.people[id]!, r = m.live[id], n = priority(id);
    return tile(
      p['name'],
      '$id • Ward ${p['ward']} • Bed ${p['bed']}\n${transmission(r)} • ${fresh(r) ? summary(r!) : '—'}\n${age(r)} • ${n > 0 ? 'Unacknowledged alert' : '${m.alerts[id]?.where((a) => ['active', 'acknowledged'].contains(a['status'])).length ?? 0} open'}',
      color: n > 0 ? warning : white,
      pic: 'Patient',
      tap: () => select(id),
    );
  }

  List<Widget> patients() {
    final q = field('Search').text.toLowerCase();
    final ids = m.people.keys.where((id) {
      final p = m.people[id]!, r = m.live[id];
      return '${p['name']} $id'.toLowerCase().contains(q) &&
          (ward == '' || p['ward'] == ward) &&
          (status == 'All' ||
              status == 'Alerts' && priority(id) > 0 ||
              status == 'Monitoring' && fresh(r) ||
              status == 'Offline' && !fresh(r));
    }).toList();
    ids.sort(
      (a, b) => sort == 'Priority' && priority(a) != priority(b)
          ? priority(b).compareTo(priority(a))
          : ((m.live[b]?['received'] ?? 0) as int).compareTo(
              m.live[a]?['received'] ?? 0,
            ),
    );
    return [
      TextField(
        controller: field('Search'),
        decoration: const InputDecoration(labelText: 'Search by name or ID'),
        onChanged: (_) => refresh(),
      ),
      choices(['All', 'Monitoring', 'Offline', 'Alerts'], status, (v) {
        status = v;
        refresh();
      }),
      choices(
        [
          'All wards',
          ...m.people.values.map((p) => p['ward'] as String).toSet(),
        ],
        ward == '' ? 'All wards' : ward,
        (v) {
          ward = v == 'All wards' ? '' : v;
          refresh();
        },
      ),
      choices(['Priority', 'Recent'], sort, (v) {
        sort = v;
        refresh();
      }),
      if (ids.isEmpty) ...[
        art('Guardy_Review', 160),
        title(
          m.people.isEmpty
              ? 'No patients assigned yet.'
              : 'No matching patients',
        ),
        sub(
          'Ask a hospital administrator to check assignments and sharing permissions.',
        ),
      ],
      ...ids.map(person),
    ];
  }

  Widget choices(
    List<String> values,
    String current,
    void Function(String) select,
  ) => Wrap(
    spacing: 6,
    children: [
      for (final s in values)
        ChoiceChip(
          showCheckmark: false,
          selectedColor: sun,
          label: Text(s),
          selected: s == current,
          onSelected: (_) => select(s),
        ),
    ],
  );
  List<Json> get trends {
    final byTime = <int, Json>{
      for (final r in rows) r['received']: r,
      if (nurse &&
          m.current?['received'] != null &&
          m.current?['technical'] == null)
        m.current!['received']: m.current!
      else if (!nurse)
        for (final r in m.recent) r['received']: r,
    };
    return byTime.values
        .where((r) => r['received'] >= now - minutes * 60000)
        .toList()
      ..sort((a, b) => a['received'].compareTo(b['received']));
  }

  List<Widget> monitoring() {
    final id = m.patient, r = m.current;
    final head = <Widget>[
      if (nurse)
        tile(
          m.people[id]!['name'],
          '$id • Ward ${m.people[id]!['ward']} • Bed ${m.people[id]!['bed']}',
          pic: 'Patient',
          tap: () => go('Patients'),
        ),
      if (fetching) const LinearProgressIndicator(),
      if (historyError != null) tile(historyError!, 'Retry', tap: load),
    ];
    if (screen == 'Notes') {
      return [
        ...head,
        TextField(
          controller: field('Note'),
          maxLength: 1000,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Care team note'),
        ),
        Busy('Save note', () async {
          final note = field('Note').text.trim();
          if (note.isEmpty) {
            throw Notice('Enter a note.');
          }
          await Cloud(widget.uid)
              .staffAction({'patient': id, 'action': 'note', 'text': note});
          field('Note').clear();
        }),
        for (final n in m.notes[id] ?? <Json>[])
          tile(n['text'], '${n['actor']} • ${stamp(n['received'])}'),
      ];
    }
    if (screen == 'Position') {
      return [
        ...head,
        position(),
        title('Position timeline'),
        for (final a in rows.where((e) => e['position'] != null).take(50))
          tile(a['position'], stamp(a['received']), pic: picPosition(a)),
        sub('Only device-reported positions appear here.'),
      ];
    }
    if (screen == 'History' || screen == 'Report') {
      final events = m.allAlerts
          .where(
            (a) =>
                a['patient'] == id &&
                a['received'] >= from &&
                a['received'] <= until,
          )
          .toList();
      final patient = nurse ? m.people[id]!['name'] : profile['name'];
      return [
        ...head,
        if (screen == 'History')
          choices(
            ['Day', 'Week', 'Month', 'Custom'],
            range != null
                ? 'Custom'
                : {1: 'Day', 7: 'Week', 30: 'Month'}[days]!,
            (v) async {
              if (v == 'Custom') {
                final d = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now(),
                );
                if (d == null) {
                  return;
                }
                range = d;
              } else {
                range = null;
                days = {'Day': 1, 'Week': 7, 'Month': 30}[v]!;
              }
              load();
            },
          ),
        tile(
          '${stamp(from).split(' ').first} – ${stamp(until).split(' ').first}',
          '${rows.length} readings • ${rows.map((r) => r['session']).toSet().length} sessions\n${rows.length >= 2000 ? '2,000 samples in this batch. Charts and reports use this batch.' : 'Missing values are excluded.'}',
          pic: 'Report',
          color: cream,
        ),
        if (screen == 'History' &&
            !fetching &&
            (earlier.isNotEmpty || rows.length >= 2000))
          Wrap(
            spacing: 8,
            children: [
              if (earlier.isNotEmpty)
                OutlinedButton(
                  onPressed: () {
                    pageEnd = earlier.removeLast();
                    load(paging: true);
                  },
                  child: const Text('Newer samples'),
                ),
              if (rows.length >= 2000)
                OutlinedButton(
                  onPressed: () {
                    earlier.add(until);
                    pageEnd = rows.last['received'] - 1;
                    load(paging: true);
                  },
                  child: const Text('Older samples'),
                ),
            ],
          ),
        if (rows.isEmpty && !fetching)
          tile(
            'No readings in this range',
            'Try another period.',
            pic: 'Guardy_Chart',
          ),
        if (rows.isNotEmpty) ...[
          if (screen == 'History')
            action('Preview report', () => go('Report'))
          else
            ExportPanel(
              rows: rows,
              events: events,
              identity: '$patient • $id',
              from: from,
              until: until,
              allowed: () =>
                  mounted &&
                  !locked &&
                  m.patient == id &&
                  (!nurse || m.people.containsKey(id)),
            ),
          for (int i = 0; i < 4; i++) trend(rows.reversed.toList(), i),
        ],
        title('Recorded warnings'),
        ...alertTiles(events.take(20)),
        if (screen == 'History') ...[
          title('Individual readings'),
          if (rows.length > 50)
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous readings',
                  onPressed: recordPage == 0
                      ? null
                      : () {
                          recordPage--;
                          refresh();
                        },
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    'Page ${recordPage + 1} of ${(rows.length / 50).ceil()}',
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  tooltip: 'Next readings',
                  onPressed: (recordPage + 1) * 50 >= rows.length
                      ? null
                      : () {
                          recordPage++;
                          refresh();
                        },
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          for (final a in rows.skip(recordPage * 50).take(50))
            ExpansionTile(
              title: Text(stamp(a['received'])),
              subtitle: Text(summary(a)),
              children: [SelectableText(details(a))],
            ),
        ],
      ];
    }
    if (screen == 'Vital' || screen == 'Chart') {
      return [
        ...head,
        card(vital, big: true),
        choices(
          ['1 min', '5 min', '15 min', '1 hour'],
          minutes == 60 ? '1 hour' : '$minutes min',
          (v) {
            minutes = v == '1 hour' ? 60 : int.parse(v.split(' ').first);
            refresh();
          },
        ),
        trend(trends, vital, large: screen == 'Chart'),
        action(
          screen == 'Chart' ? 'Close chart' : 'Expand chart',
          screen == 'Chart' ? back : () => go('Chart'),
        ),
        sub(details(r ?? {})),
      ];
    }
    return [
      ...head,
      tile(
        !nurse && m.watch?.connected != true
            ? 'Disconnected'
            : !nurse && r?['session'] != m.watch?.session
            ? 'Waiting for data'
            : transmission(r),
        '${age(r)} • ${stamp(r?['received'])}\nWatch ${r?['device'] ?? '—'}\nSession ${r?['session'] ?? '—'}\nSignal ${r?['signal'] ?? '—'}',
        pic: m.streaming ? 'Guardy_Chart' : 'Guardy_Wait',
        color: jade,
      ),
      if (nurse && m.streaming && r?['sessionStarted'] is int)
        sub(
          'Session duration • ${(now - r!['sessionStarted']) ~/ 1000} seconds',
        ),
      if (nurse && m.people[id]?['team'] is List)
        tile(
          'Care team',
          (m.people[id]!['team'] as List).join(' • '),
          pic: 'Nurse',
        ),
      if (!nurse && m.started > 0 && m.streaming)
        sub('Session duration • ${(now - m.started) ~/ 1000} seconds'),
      ...grid(),
      position(),
      tile('Reporting sensors', details(r ?? {}), pic: 'Guardy_Repair'),
      trend(trends, 0),
      tile(
        'History & reports',
        'Review available records',
        tap: () => go('History'),
      ),
      if (nurse) ...[
        tile('Care team notes', 'Review or add a note', tap: () => go('Notes')),
        tile(
          'Watch setup assistance',
          'Guide the patient through pairing on their own phone.',
          tap: () => go('Help'),
        ),
      ],
      title('Device warnings'),
      ...alertTiles(m.allAlerts.where((a) => a['patient'] == id).take(5)),
    ];
  }

  String summary(Json r) => [
    for (int i = 0; i < 4; i++)
      '${r[keys[i]] ?? '—'} ${units[i]}${i == 3 ? ' est.' : ''}',
  ].join(' • ');
  String details(Json r) => [
    'TMP117 ${r['tmp'] ?? '—'} • MAX30102 ${r['max'] ?? '—'} • MPU6050 ${r['mpu'] ?? '—'}',
    'Capture ${stamp(r['capture'])}',
    if (r['saved'] != null) 'Saved ${stamp(r['saved'])}',
    if ((r['cloud'] ?? 0) > 0) 'Cloud ${stamp(r['cloud'])}',
    if ((r['desktop'] ?? 0) > 0) 'Desktop ${stamp(r['desktop'])}',
    'Received ${stamp(r['received'])}',
    'Position ${r['position'] ?? '—'} • Angle ${r['angle'] ?? '—'}°',
    for (final k in [
      'ax',
      'ay',
      'az',
      'gx',
      'gy',
      'gz',
      'ir',
      'red',
      'battery',
      'firmware',
      'session',
      'seq',
      'signal',
      'buzzer',
    ])
      if (r[k] != null) '$k • ${r[k]}',
  ].join('\n');
  List<Widget> alertTiles(Iterable<Json> list) => [
    if (list.isEmpty)
      tile(
        'No warnings to display',
        'Only received events appear here.',
        pic: 'Guardy_Shield',
        color: foam,
      ),
    for (final a in list)
      tile(
        '${a['event']} • ${a['status']}',
        '${nurse ? (m.people[a['patient']]?['name'] ?? '') : ''} ${stamp(a['received'])}\n${a['technical'] == null && ['WARNING', 'DANGER'].contains(a['event']) ? 'Device warning' : 'Technical event'}',
        color: a['event'] == 'DANGER' ? rose : cream,
        tap: () => openAlert(alertKey(a)),
      ),
  ];
  List<Widget> warnings() {
    if (screen == 'Alert details') {
      final a = authorizedAlert(m.allAlerts, eventId, nurse);
      if (a == null) {
        return [
          tile(
            'Alert unavailable',
            'Waiting for authorized records. Review the alert center.',
            tap: () => go('Alerts'),
          ),
        ];
      }
      final id = a['patient'];
      return [
        panel(
          Text(
            a['event'] == 'DANGER' ? 'Critical device alert' : a['event'],
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.bold,
              color: a['event'] == 'DANGER' ? white : ink,
            ),
          ),
          color: a['event'] == 'DANGER' ? critical : warning,
        ),
        title(a['status']),
        Text(stamp(a['received'])),
        tile(summary(a), details(a)),
        if (a['ackBy'] != null)
          sub('Acknowledged by ${a['ackBy']} • ${stamp(a['ackAt'])}'),
        if (a['resolvedBy'] != null)
          sub('Resolved by ${a['resolvedBy']} • ${stamp(a['resolvedAt'])}'),
        if (nurse && ['active', 'acknowledged'].contains(a['status']))
          Busy(
            a['status'] == 'active' ? 'Acknowledge alert' : 'Resolve alert',
            () async {
              await Cloud(widget.uid).staffAction({
                'patient': id,
                'id': a['id'],
                'action': a['status'] == 'active' ? 'ack' : 'resolve',
              });
            },
          ),
        action('View readings', () => nurse ? select(id) : go('Monitor')),
      ];
    }
    return [
      if (screen == 'Notifications')
        tile(
          'Notification preferences',
          'Review permissions and privacy',
          tap: () => go('Settings'),
        ),
      if (screen == 'Notifications' && !nurse) ...[
        title('Device activity', 18),
        for (final n in m.notificationsLog.take(15))
          tile(
            n['event'],
            '${stamp(n['received'])} • ${n['enabled'] == true ? 'Notifications enabled' : 'Notifications off'}',
          ),
        title('Alert center', 18),
      ],
      choices(
        ['All', 'active', 'acknowledged', 'resolved', 'historical'],
        filter,
        (v) {
          filter = v;
          refresh();
        },
      ),
      ...alertTiles(
        m.allAlerts.where((a) => filter == 'All' || a['status'] == filter),
      ),
    ];
  }
}
