part of 'home.dart';

extension _Settings on _HomeState {
  Future<void> logout() async {
    if (!await confirm(
      context,
      'Log out',
      'Monitoring on this phone will stop. Pending records stay protected for your next sign-in.',
    )) {
      return;
    }
    await m.rotation?.cancel();
    Push.enabled = false;
    try {
      await Push.detach(widget.uid).timeout(const Duration(seconds: 4));
    } catch (_) {}
    await Push.clear();
    await FirebaseAuth.instance.signOut();
  }

  Future<void> authenticate({bool changePassword = false}) async {
    final old = TextEditingController(),
        next = TextEditingController(),
        repeat = TextEditingController();
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: title(changePassword ? 'Change password' : 'Confirm identity'),
        content: SingleChildScrollView(
          child: Form(
            key: form,
            child: stack([
              TextFormField(
                controller: old,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Current password',
                ),
                validator: (s) => s == null || s.isEmpty
                    ? 'Enter your current password'
                    : null,
              ),
              if (changePassword) ...[
                TextFormField(
                  controller: next,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'New password'),
                  validator: (s) => validate('Password', s),
                ),
                TextFormField(
                  controller: repeat,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Confirm password',
                  ),
                  validator: (s) => validate('Confirm password', s, next.text),
                ),
              ],
              Busy('Confirm', () async {
                if (!form.currentState!.validate()) {
                  return;
                }
                final user = FirebaseAuth.instance.currentUser!;
                if (user.uid != widget.uid) {
                  throw Notice('Session changed.');
                }
                await authAction(() async {
                  await user.reauthenticateWithCredential(
                    EmailAuthProvider.credential(
                      email: user.email!,
                      password: old.text,
                    ),
                  );
                  if (changePassword) {
                    await user.updatePassword(next.text);
                  }
                  await user.getIdToken(true);
                });
                if (d.mounted) {
                  Navigator.pop(d, true);
                }
              }),
            ]),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    for (final c in [old, next, repeat]) {
      c.clear();
    }
    if (ok != true || !mounted) {
      throw Notice('Action cancelled.');
    }
  }

  List<Widget> settings() {
    if (screen == 'Help') {
      return [
        panel(art('Guardy_Repair', 155), color: sun),
        title('How can we help?'),
        for (final (what, how) in [
          (
            'Watch connectivity',
            'Charge your watch, turn Bluetooth on and allow nearby devices. On older Android phones enable location. Retry near the watch. Only compatible firmware can connect.',
          ),
          (
            'Missing readings',
            'Check sensor contact and watch status. Unavailable values remain blank. Stale readings are kept in History.',
          ),
          (
            'Background monitoring',
            'Keep the app running and allow notifications. Review battery restrictions if monitoring stops. Reopen the app and reconnect after shutdown.',
          ),
          (
            'Desktop',
            'Use the same Wi-Fi network, correct host, trusted TLS certificate and pairing code.',
          ),
          (
            'Remote monitoring',
            'Check internet, cloud sync, care sharing and assigned staff. Push delivery is not guaranteed. Contact your care team directly for urgent concerns.',
          ),
        ])
          ExpansionTile(
            title: title(what, 16),
            children: [
              Padding(padding: const EdgeInsets.all(16), child: Text(how)),
            ],
          ),
        action('Open app settings', openAppSettings),
      ];
    }
    if (screen == 'About') {
      return [
        art('logo/SepsisGuard_Wordmark', 70),
        art('Guardy_Shield', 180),
        const Text(
          'Wearable monitoring prototype. Not clinically validated. Device warnings are not a diagnosis. Do not rely on this app as your only emergency pathway.',
        ),
        action(
          'Open source licenses',
          () =>
              showLicensePage(context: context, applicationName: 'SepsisGuard'),
        ),
      ];
    }
    if (screen == 'Privacy') {
      return [
        if (!nurse) ...[
          tile('Care team', profile['hospital'] ?? 'No hospital', pic: 'Nurse'),
          for (final name in (profile['team'] ?? {}).values)
            tile(name, 'Assigned nurse'),
          Busy(
            profile['sharing'] == true
                ? 'Stop care team sharing'
                : 'Enable care team sharing',
            () async {
              if (await confirm(
                context,
                'Change sharing',
                'Assigned nurses can review your profile, readings, notes and alerts only while sharing is enabled.',
              )) {
                await Cloud(widget.uid)
                    .profile({'sharing': profile['sharing'] != true});
              }
            },
          ),
          tile(
            'Local data',
            'Encrypted per account. Pending deliveries are retained.',
            pic: 'Guardy_Storage',
            tap: () => go('Synchronization'),
          ),
          for (final days in [30, 90, 365])
            Busy('Clear delivered records older than $days days', () async {
              if (await confirm(
                context,
                'Clear local history',
                'Remove eligible records from this phone? Cloud history is unchanged.',
              )) {
                await m.store!.prune(days);
                final cutoff = now - days * 86400000;
                m.recent.removeWhere((r) => r['received'] < cutoff);
                m.notificationsLog.removeWhere((r) => r['received'] < cutoff);
                final remaining = await m.store!.read(
                  kind: 'warning',
                  limit: 500,
                );
                m.localAlerts
                  ..clear()
                  ..addAll(remaining);
                if ((m.latest?['received'] ?? 0) < cutoff) {
                  m.latest = (await m.store!.read(
                    kind: 'reading',
                    limit: 1,
                  )).firstOrNull;
                }
                rows = [];
                go('Home');
              }
            }),
        ],
        Busy(
          biometric ? 'Disable biometric lock' : 'Enable biometric lock',
          () async {
            if (await LocalAuthentication().authenticate(
              localizedReason: 'Change biometric lock',
              biometricOnly: true,
            )) {
              biometric = !biometric;
              await secure.write(
                key: 'lock.${widget.uid}',
                value: biometric ? 'yes' : 'no',
              );
              refresh();
            }
          },
        ),
        Busy('Request account deletion', () async {
          if (await confirm(
            context,
            'Request deletion',
            'Send an account and record deletion request for administrator review? Pending deliveries remain on this device.',
          )) {
            await authenticate();
            await Cloud(widget.uid).profile({'deletion': true});
            m.notice = 'Deletion review requested';
            refresh();
          }
        }),
      ];
    }
    if (screen == 'Settings') {
      return [
        tile(
          'Notifications',
          Push.enabled ? 'Enabled on this phone' : 'Disabled',
          pic: 'Guardy_Mail',
        ),
        Busy(
          Push.enabled ? 'Disable notifications' : 'Enable notifications',
          () => m.notifications(!Push.enabled),
        ),
        action('System notification settings', openAppSettings),
        if (!nurse)
          tile(
            'Connections',
            'Watch, desktop and synchronization',
            tap: () => go('Connections'),
          ),
        tile(
          'Privacy and security',
          'Sharing, biometrics and account deletion',
          tap: () => go('Privacy'),
        ),
        Busy('Change password', () async {
          await authenticate(changePassword: true);
          m.notice = 'Password changed.';
          refresh();
        }),
        Busy('Send password change link', () async {
          final auth = FirebaseAuth.instance;
          await authAction(
            () => auth.sendPasswordResetEmail(email: auth.currentUser!.email!),
          );
          m.notice = 'Check your email for a password reset link.';
          refresh();
        }),
      ];
    }
    if (screen == 'Edit profile') {
      return [
        TextField(
          controller: field('Name'),
          maxLength: 100,
          decoration: const InputDecoration(labelText: 'Full name'),
        ),
        if (!nurse)
          TextField(
            controller: field('Contact'),
            keyboardType: TextInputType.phone,
            maxLength: 20,
            decoration: const InputDecoration(labelText: 'Contact number'),
          ),
        Busy('Save changes', () async {
          final name = field('Name').text.trim();
          if (name.isEmpty) {
            throw Notice('Enter your full name.');
          }
          final contact = field('Contact').text.trim();
          if (!nurse &&
              contact.isNotEmpty &&
              !RegExp(r'^[+0-9 ()-]{6,20}$').hasMatch(contact)) {
            throw Notice('Check phone number');
          }
          await Cloud(widget.uid)
              .profile({'name': name, if (!nurse) 'contact': contact});
          back();
        }),
      ];
    }
    return [
      tile(
        profile['name'],
        '${nurse ? 'Nurse' : 'Patient'} • ${profile['hospital'] ?? ''}',
        pic: nurse ? 'Nurse' : 'Patient',
        color: jade,
      ),
      SelectableText(FirebaseAuth.instance.currentUser?.email ?? ''),
      sub(
        'ID • ${widget.uid}\n${nurse ? profile['staff'] : profile['dob']}   ${profile['contact'] ?? ''}',
      ),
      tile(
        'Edit profile',
        'Personal details',
        tap: () {
          field('Name').text = profile['name'];
          field('Contact').text = profile['contact'] ?? '';
          go('Edit profile');
        },
      ),
      if (!nurse)
        tile('Connected devices', m.watch!.state, tap: () => go('Connections')),
      tile('Settings', 'Notifications and password', tap: () => go('Settings')),
      tile(
        'Privacy and security',
        'Access and retention',
        tap: () => go('Privacy'),
      ),
      tile('Help and support', 'Troubleshooting', tap: () => go('Help')),
      tile(
        'About SepsisGuard',
        'Prototype information',
        tap: () => go('About'),
      ),
      action('Log out', logout),
    ];
  }
}
