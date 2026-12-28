import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:local_auth/local_auth.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import '../design.dart';
import '../data/monitor.dart';
import '../data/packet.dart';
import '../data/store.dart';
import '../services/push.dart';
import 'access.dart';
import 'reports.dart';
part 'connections.dart';
part 'care.dart';
part 'settings.dart';

class Home extends StatefulWidget {
  const Home({
    super.key,
    required this.profile,
    required this.uid,
    this.createMonitor = Monitor.new,
  });
  final Monitor Function(String, bool, VoidCallback) createMonitor;
  final Json profile;
  final String uid;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  late final m = widget.createMonitor(widget.uid, nurse, refresh);
  bool get nurse => widget.profile['role'] == 'nurse';
  Json get profile => widget.profile;
  bool locked = true, checking = true, biometric = false;
  int tab = 0, vital = 0, minutes = 5, days = 7;
  final routes = <String>[];
  final controllers = <String, TextEditingController>{};
  TextEditingController field(String name) =>
      controllers.putIfAbsent(name, TextEditingController.new);
  List<String> get tabs => nurse
      ? ['Home', 'Patients', 'Monitor', 'Alerts', 'History']
      : ['Home', 'Monitor', 'My Watch', 'Alerts', 'History'];
  String get screen => routes.lastOrNull ?? tabs[tab];
  String filter = 'All',
      ward = '',
      status = 'All',
      sort = 'Priority',
      eventId = '';
  DateTimeRange? range;
  List<Json> rows = [];
  bool fetching = false;
  int query = 0, recordPage = 0;
  final earlier = <int>[];
  int? pageEnd;
  int anchor = now;
  String? historyError;
  int get from =>
      range?.start.millisecondsSinceEpoch ?? anchor - days * 86400000;
  int get until =>
      pageEnd ??
      (range == null
          ? anchor
          : DateTime(
                  range!.end.year,
                  range!.end.month,
                  range!.end.day + 1,
                ).millisecondsSinceEpoch -
                1);
  Future<void> load({bool paging = false}) async {
    if (!paging) {
      pageEnd = null;
      earlier.clear();
      anchor = now;
    }
    recordPage = 0;
    final generation = ++query, id = m.patient;
    rows = [];
    historyError = null;
    fetching = true;
    refresh();
    try {
      final isHistory = screen == 'History' || screen == 'Report';
      final data = await m.history(
        id,
        isHistory ? from : now - 3600000,
        isHistory ? until : now,
      );
      if (generation == query && id == m.patient) {
        rows = data;
      }
    } catch (_) {
      historyError = 'History unavailable • check your connection.';
    }
    if (generation == query) {
      fetching = false;
      refresh();
    }
  }

  void refresh() {
    if (mounted) {
      setState(() {});
    }
  }

  void go(String s) {
    if (tabs.contains(s)) {
      tab = tabs.indexOf(s);
      routes.clear();
    } else {
      routes.add(s);
    }
    if (s == 'History' || s == 'Monitor' || s == 'Vital' || s == 'Position') {
      load();
    }
    refresh();
  }

  void back() {
    if (routes.isNotEmpty) {
      routes.removeLast();
    } else {
      tab = 0;
    }
    refresh();
  }

  void openAlert(String id) {
    eventId = id;
    go('Alert details');
  }

  void handlePush() {
    final id = Push.route.value;
    if (!mounted || id == null || locked) {
      return;
    }
    Push.route.value = null;
    go('Alerts');
    openAlert(id);
  }

  void select(String id) {
    if (!m.people.containsKey(id)) {
      return;
    }
    m.selected = id;
    field('Note').clear();
    go('Monitor');
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Push.route.addListener(handlePush);
    setup();
  }

  Future<void> setup() async {
    try {
      biometric = await secure.read(key: 'lock.${widget.uid}') == 'yes';
    } catch (_) {
      checking = false;
      locked = false;
      m.error = 'Secure storage unavailable. Unlock the phone and reopen SepsisGuard.';
      refresh();
      return;
    }
    checking = false;
    locked = biometric;
    refresh();
    if (!mounted) {
      return;
    }
    m.hospitalId = profile['hospitalId'];
    await m.init();
    if (!mounted || m.error != null) {
      return;
    }
    if (!nurse &&
        await secure.read(key: 'setup.${widget.uid}') == null &&
        mounted) {
      go('First-time setup');
    }
    handlePush();
  }

  Future<void> unlock() async {
    if (await LocalAuthentication().authenticate(
      localizedReason: 'Unlock SepsisGuard',
      biometricOnly: true,
    )) {
      locked = false;
      refresh();
      handlePush();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && biometric) {
      locked = true;
      refresh();
    }
    if (state == AppLifecycleState.resumed) {
      m.flush();
      FirebaseAuth.instance.currentUser?.reload().catchError((_) {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Push.route.removeListener(handlePush);
    m.shutdown();
    for (final c in controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (locked || m.loading && m.error == null) {
      return Scaffold(
        body: page([
          art('Guardy_Shield', 200),
          if (biometric && locked && !checking)
            Busy('Unlock', unlock)
          else
            const LinearProgressIndicator(),
          TextButton(onPressed: logout, child: const Text('Log out')),
        ]),
      );
    }
    if (m.error != null) {
      return Scaffold(
        body: page([
          art('Guardy_Storage', 190),
          title(m.error!),
          action('Log out', logout),
        ]),
      );
    }
    final urgent = m.allAlerts
        .where(
          (a) =>
              a['status'] == 'active' &&
              a['event'] == 'DANGER' &&
              now - a['received'] <= 60000,
        )
        .firstOrNull;
    final icons = nurse
        ? ['Home', 'Patient', 'Monitor', 'Alerts', 'History']
        : ['Home', 'Monitor', 'Connect', 'Alerts', 'History'];
    return PopScope(
      canPop: routes.isEmpty && tab == 0,
      onPopInvokedWithResult: (pop, _) {
        if (!pop) {
          back();
        }
      },
      child: Scaffold(
        appBar: urgent != null && screen != 'Alert details'
            ? AppBar(
                backgroundColor: critical,
                foregroundColor: white,
                automaticallyImplyLeading: false,
                title: TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: white),
                  onPressed: () => openAlert(alertKey(urgent)),
                  icon: const Icon(Icons.warning_amber_rounded),
                  label: const Text('Critical device alert • Review'),
                ),
              )
            : null,
        body: page([
          if (screen == 'Home')
            Row(
              children: [
                Expanded(
                  child: stack([
                    sub('Welcome back,'),
                    title(profile['name'], 25),
                  ], gap: 2),
                ),
                IconButton.filledTonal(
                  onPressed: () => go('Notifications'),
                  tooltip: 'Notifications',
                  icon: Badge(
                    isLabelVisible: m.allAlerts.any(
                      (a) => a['status'] == 'active',
                    ),
                    child: art('icons/Alerts', 27),
                  ),
                ),
                avatar(),
              ],
            )
          else
            Row(
              children: [
                IconButton.filled(
                  tooltip: 'Back',
                  style: IconButton.styleFrom(backgroundColor: white),
                  onPressed: back,
                  icon: art('icons/Back', 23),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: title(screen == 'Vital' ? labels[vital] : screen),
                ),
                avatar(),
              ],
            ),
          if (m.problem != null)
            tile(
              'Cloud sync interrupted',
              m.problem!,
              color: warning,
              tap: () => go('Synchronization'),
            ),
          if (m.notice != null)
            tile(
              'Attention',
              m.notice!,
              color: cream,
              tap: () {
                m.notice = null;
                refresh();
              },
            ),
          if (nurse && !m.online)
            tile(
              'Remote monitoring unavailable',
              'Waiting for fresh assignment confirmation.',
              color: cream,
            ),
          ...content(),
        ], key: '$screen/${m.patient}'),
        bottomNavigationBar: NavigationBar(
          height: 74,
          backgroundColor: white,
          indicatorColor: sun,
          selectedIndex: tab,
          onDestinationSelected: (i) => go(tabs[i]),
          destinations: [
            for (int i = 0; i < 5; i++)
              NavigationDestination(
                icon: AnimatedScale(
                  scale: i == tab ? 1.1 : 1,
                  duration: fast,
                  child: art(
                    icons[i] == 'Patient' ? 'Patient' : 'icons/${icons[i]}',
                    28,
                  ),
                ),
                label: tabs[i],
              ),
          ],
        ),
      ),
    );
  }

  Widget avatar() => IconButton(
    tooltip: 'Profile',
    onPressed: () => go('Profile'),
    icon: art(nurse ? 'Nurse' : 'Patient', 45),
  );
  List<Widget> content() {
    switch (screen) {
      case 'Home':
        return nurse ? nurseHome() : patientHome();
      case 'Patients':
        return patients();
      case 'Monitor':
      case 'Vital':
      case 'Position':
      case 'History':
      case 'Report':
      case 'Notes':
      case 'Chart':
        if (nurse && !m.people.containsKey(m.patient)) {
          return [
            art('Guardy_Review', 170),
            tile(
              'Select a patient',
              'Choose an assigned patient to continue.',
              tap: () => go('Patients'),
            ),
          ];
        }
        return monitoring();
      case 'Notifications':
      case 'Alerts':
      case 'Alert details':
        return warnings();
      case 'My Watch':
      case 'First-time setup':
      case 'Connections':
      case 'Desktop':
      case 'Synchronization':
      case 'Scan QR code':
        return nurse ? patients() : connections();
      default:
        return settings();
    }
  }
}
