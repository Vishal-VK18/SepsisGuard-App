part of 'home.dart';

extension _Connections on _HomeState {
  List<Widget> connections() {
    final w = m.watch!, d = m.desktop!;
    final r = m.latest?['device'] == w.serial ? m.latest : null;
    if (screen == 'First-time setup') {
      return [
        panel(art('Guardy_Bluetooth', 155), color: jade),
        title('Set up this phone', 28),
        tile(
          'Connect your watch',
          'Allow Nearby devices when scanning.',
          pic: 'Guardy_Search',
          tap: () => go('My Watch'),
          color: sun,
        ),
        Busy('Enable monitoring notifications', () => m.notifications(true)),
        tile(
          'Connect your desktop',
          'Optional • requires the paired receiver',
          pic: 'Desktop',
          tap: () => go('Desktop'),
        ),
        sub(
          'Keep Bluetooth on. Android uses a persistent service. Background activity can stop if your phone suspends or closes the app.',
        ),
        Busy('Continue to home', () async {
          await secure.write(key: 'setup.${widget.uid}', value: 'done');
          go('Home');
        }),
      ];
    }
    if (screen == 'Connections') {
      return [
        panel(art('scenes/Scene_Device_Flow', 163), color: jade),
        tile(
          'My Watch',
          w.state,
          pic: 'Guardy_Bluetooth',
          tap: () => go('My Watch'),
        ),
        tile('Desktop', d.state, pic: 'Desktop', tap: () => go('Desktop')),
        tile(
          'Synchronization',
          '${m.pending} cloud • ${m.outbox} desktop pending',
          pic: 'Guardy_Send',
          tap: () => go('Synchronization'),
        ),
        tile(
          'Care team & sharing',
          'Manage remote access',
          tap: () => go('Privacy'),
        ),
      ];
    }
    if (screen == 'Synchronization') {
      return [
        panel(
          ActivityArt(
            active: m.uploading || d.waiting?.isNotEmpty == true,
            child: Motion(
              art(m.uploading ? 'Guardy_Send' : 'Guardy_Storage', 156),
              active: m.uploading,
            ),
          ),
          color: jade,
        ),
        if (m.uploading)
          LinearProgressIndicator(
            value: m.done + m.pending > 0
                ? m.done / (m.done + m.pending)
                : null,
          ),
        sub(
          '${m.done} confirmed this session • ${m.failed} waiting after failed attempts',
        ),
        tile(
          'Cloud • ${m.pending} pending',
          'Last confirmed receipt\n${stamp(m.lastCloud > 0 ? m.lastCloud : null)}',
        ),
        tile(
          'Desktop • ${m.outbox} pending',
          'Last acknowledged\n${stamp(d.last > 0 ? d.last : null)}',
          tap: () => go('Desktop'),
        ),
        SwitchListTile(
          title: const Text('Cloud synchronization'),
          subtitle: const Text('Pausing also delays remote warnings.'),
          value: m.sync,
          onChanged: (v) async {
            m.sync = v;
            refresh();
            await m.preferences();
            if (v) {
              m.flush();
            }
          },
        ),
        action(
          'Sync now',
          m.sync && !m.uploading ? () => m.flush(force: true) : null,
        ),
        sub(
          'Every watch reading is saved locally. Cloud updates are sampled. Warnings queue immediately. A receipt does not confirm nurse review.',
        ),
      ];
    }
    if (screen == 'Scan QR code') {
      return [
        const Text(
          'Scan a desktop pairing QR, then verify its address before connecting.',
        ),
        SizedBox(
          height: 340,
          child: MobileScanner(
            errorBuilder: (_, e) => tile(
              'Camera unavailable',
              'Check camera permission or enter the address manually.',
              tap: openAppSettings,
            ),
            onDetect: (capture) {
              if (screen != 'Scan QR code') {
                return;
              }
              try {
                final qr = jsonDecode(capture.barcodes.first.rawValue!);
                if (qr['v'] != 1 ||
                    qr['type'] != 'sg-pair' ||
                    qr['host'] is! String ||
                    qr['port'] is! int ||
                    qr['code'] is! String) {
                  throw const FormatException();
                }
                field('Hostname').text = qr['host'];
                field('Port').text = qr['port'].toString();
                field('Pairing code').text = qr['code'];
                back();
              } catch (_) {
                back();
                m.notice = 'Invalid pairing code';
                refresh();
              }
            },
          ),
        ),
        action('Enter address manually', back),
      ];
    }
    if (screen == 'Desktop') {
      return [
        panel(art('scenes/Scene_Device_Flow', 154), color: jade),
        title(d.state),
        sub(
          'Use the same local network. Verify the host with your care team. A trusted certificate is required.',
        ),
        if (d.host == '') ...[
          action('Scan QR code', () => go('Scan QR code')),
          for (final name in ['Hostname', 'Port', 'Pairing code'])
            TextField(
              controller: field(name),
              obscureText: name == 'Pairing code',
              decoration: InputDecoration(labelText: name),
            ),
          Busy('Connect securely', () async {
            final host = field('Hostname').text.trim(),
                port = int.tryParse(field('Port').text) ?? 0,
                secret = field('Pairing code').text.trim();
            if (host.isEmpty ||
                port < 1 ||
                port > 65535 ||
                !RegExp(r'^[A-Za-z0-9_-]{22,128}$').hasMatch(secret)) {
              throw Notice(
                'Check host, port and the 22+ character pairing secret.',
              );
            }
            if (await confirm(
              context,
              'Verify address',
              'Pair with $host on port $port?',
            )) {
              unawaited(
                d.connect(host, port, secret).catchError((_) {
                  m.notice = 'Invalid address';
                  refresh();
                }),
              );
            }
          }),
        ] else ...[
          tile(
            d.host,
            'Port ${d.port} • ${m.outbox} pending\nLast ACK ${stamp(d.last > 0 ? d.last : null)}',
            pic: 'Desktop',
          ),
          SwitchListTile(
            title: const Text('Share watch data with this desktop'),
            value: d.sharing,
            onChanged: (v) async {
              d.sharing = v;
              refresh();
              await d.save();
              d.send();
            },
          ),
          action(
            d.verified ? 'Disconnect' : 'Reconnect',
            d.verified ? d.disconnect : () => d.connect(d.host, d.port, d.code),
          ),
          Busy('Forget desktop', () async {
            if (await confirm(
              context,
              'Remove desktop',
              'Pending data must first be delivered.',
            )) {
              try {
                await d.forget();
                field('Pairing code').clear();
                refresh();
              } catch (_) {
                throw Notice(
                  'Deliver queued records before removing this desktop.',
                );
              }
            }
          }),
        ],
      ];
    }
    return [
      panel(
        ActivityArt(
          active: w.scanning,
          radar: true,
          child: SizedBox(
            width: double.infinity,
            child: Motion(
              art(
                w.connected
                    ? 'Guardy_Success'
                    : w.scanning
                    ? 'Guardy_Search'
                    : 'Guardy_Bluetooth',
                171,
              ),
              active: w.scanning,
            ),
          ),
        ),
        color: jade,
      ),
      title(w.state, 24),
      if (w.connected) const Icon(Icons.check_circle, color: green),
      if (w.device.isNotEmpty) ...[
        tile(
          w.serial,
          '${w.device}\nSignal ${w.devices[w.device]?.rssi ?? '—'} dBm • last scan\nFirmware ${r?['firmware'] ?? '—'} • Battery ${r?['battery'] ?? '—'} %',
        ),
        sub(details(r ?? {})),
        sub(
          'Rejected frames ${w.decoder.rejected} • Missing sequences ${w.decoder.gaps}',
        ),
        SwitchListTile(
          value: w.auto,
          title: const Text('Reconnect after signal loss'),
          onChanged: (v) {
            w.auto = v;
            m.preferences();
            refresh();
          },
        ),
        if (!w.connected) Busy('Reconnect', () => w.connect(w.device)),
        Busy('Forget watch', () async {
          if (await confirm(
            context,
            'Forget watch',
            'Disconnect and remove this binding. Also remove the Bluetooth bond in system settings.',
          )) {
            await w.stop(forget: true);
          }
        }),
      ] else ...[
        if (!w.scanning) Busy('Find my watch', w.scan),
        for (final device in w.devices.values)
          enter(
            tile(
              device.name.isEmpty ? 'SepsisGuard' : device.name,
              '${device.id} • ${device.rssi} dBm',
              pic: 'Guardy_Search',
              tap: () async {
                if (await confirm(
                  context,
                  'Pair watch',
                  'Confirm this is your watch. Use its personal passkey when prompted.',
                )) {
                  await w.connect(device.id);
                }
              },
            ),
          ),
      ],
      if (w.connected ||
          w.scanning ||
          w.state.startsWith('Pair') ||
          w.state.startsWith('Reconnect'))
        Busy(w.connected ? 'End monitoring' : 'Cancel', () async {
          if (!w.connected ||
              await confirm(
                context,
                'End monitoring',
                'New readings will stop. Your saved history remains.',
              )) {
            if (w.connected) {
              m.receive({
                'device': w.serial,
                'session': w.session,
                'technical': 'Monitoring ended',
                'received': now,
              });
            }
            await w.stop();
          }
        }),
      tile(
        'Connections',
        'Desktop and sync settings',
        tap: () => go('Connections'),
      ),
      tile(
        'Troubleshooting',
        'Bluetooth and permission settings',
        tap: () => go('Help'),
      ),
    ];
  }
}
