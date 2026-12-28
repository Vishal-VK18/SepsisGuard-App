import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:firebase_messaging/firebase_messaging.dart';

import 'firebase_options.dart';
import 'design.dart';

import 'package:flutter_svg/flutter_svg.dart';

import 'features/access.dart';
import 'features/home.dart';
import 'services/push.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(Guard(prefs: prefs, ready: boot()));
}

@pragma('vm:entry-point')
Future<void> backgroundAlert(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // Notification payloads are displayed by the OS. Never synthesize a second
  // alert or cache patient data before authorization.
}

Future<bool> boot() async {
  try {
    final options = DefaultFirebaseOptions.currentPlatform;
    // Both native registrations must belong to the same configured project.
    const android = DefaultFirebaseOptions.android;
    const ios = DefaultFirebaseOptions.ios;
    if (options.projectId.isEmpty ||
        options.messagingSenderId.isEmpty ||
        android.projectId != ios.projectId ||
        android.messagingSenderId != ios.messagingSenderId) {
      return false;
    }
    final app = await Firebase.initializeApp(options: options);
    if (app.options.appId != options.appId ||
        app.options.projectId != options.projectId) {
      return false;
    }
    FirebaseMessaging.onBackgroundMessage(backgroundAlert);
    await FirebaseAppCheck.instance.activate(
      providerAndroid: kDebugMode
          ? const AndroidDebugProvider()
          : const AndroidPlayIntegrityProvider(),
      providerApple: kDebugMode
          ? const AppleDebugProvider()
          : const AppleAppAttestWithDeviceCheckFallbackProvider(),
    );
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: false,
    );
    return true;
  } catch (_) {
    return false;
  }
}

class Guard extends StatefulWidget {
  const Guard({super.key, required this.prefs, required this.ready});
  final SharedPreferences prefs;
  final Future<bool> ready;
  @override
  State<Guard> createState() => _GuardState();
}

class _GuardState extends State<Guard> {
  bool? ready;
  late bool intro = widget.prefs.getBool('intro') != true;
  @override
  void initState() {
    super.initState();
    start();
  }

  Future<void> start({bool retry = false}) async {
    await Future.delayed(const Duration(milliseconds: 1150));
    final ok = await (retry ? boot() : widget.ready).timeout(
      const Duration(seconds: 20),
      onTimeout: () => false,
    );
    if (ok) {
      Push.init().catchError((_) {});
    }
    if (mounted) {
      setState(() => ready = ok);
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'SepsisGuard',
    theme: style(),
    home: AnimatedSwitcher(
      duration: const Duration(milliseconds: 310),
      child: ready == null
          ? const Launch()
          : intro
          ? Intro(
              done: () {
                widget.prefs.setBool('intro', true);
                setState(() => intro = false);
              },
            )
          : !ready!
          ? Access(
              available: false,
              retry: () {
                setState(() => ready = null);
                start(retry: true);
              },
            )
          : StreamBuilder<User?>(
              stream: FirebaseAuth.instance.userChanges(),
              builder: (c, s) {
                if (s.connectionState == ConnectionState.waiting) {
                  return const Launch();
                }
                final u = s.data;
                if (u == null) {
                  return const Access(available: true);
                }
                return Account(
                  key: ValueKey(u.uid),
                  user: u,
                  open: (p) => Home(
                    key: ValueKey('${u.uid}/${p['role']}'),
                    profile: p,
                    uid: u.uid,
                  ),
                );
              },
            ),
    ),
  );
}

class Launch extends StatelessWidget {
  const Launch({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: warm,
    body: Stack(
      children: [
        const Positioned(
          left: -140,
          top: -190,
          child: CircleAvatar(radius: 210, backgroundColor: jade),
        ),
        const Positioned(
          right: -180,
          bottom: -210,
          child: CircleAvatar(radius: 200, backgroundColor: sun),
        ),
        Center(
          child: enter(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Motion(art('Guardy_Wave', 206)),
                art('logo/SepsisGuard_Wordmark', 62),
                const SizedBox(height: 36),
                const SizedBox(width: 58, child: LinearProgressIndicator()),
              ],
            ),
          ),
        ),
        const SafeArea(
          child: Align(
            alignment: Alignment(0, .86),
            child: Text('Stay connected. Monitor with care.'),
          ),
        ),
      ],
    ),
  );
}

class Intro extends StatefulWidget {
  const Intro({super.key, required this.done});
  final VoidCallback done;
  @override
  State<Intro> createState() => _IntroState();
}

class _IntroState extends State<Intro> {
  final controller = PageController();
  int i = 0;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void move(int n) => MediaQuery.disableAnimationsOf(context)
      ? controller.jumpToPage(n)
      : controller.animateToPage(
          n,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 320),
          curve: Curves.easeOut,
        );
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: white,
    body: Stack(
      children: [
        Positioned.fill(
          child: AnimatedSwitcher(
            duration: fast,
            child: SizedBox.expand(
              key: ValueKey(i),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  widthFactor: 1,
                  heightFactor: .81,
                  child: SvgPicture.asset(
                    'assets/scenes/Onboarding_${i + 2}_Scallops.svg',
                    fit: BoxFit.fill,
                  ),
                ),
              ),
            ),
          ),
        ),
        SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 26, 24, 8),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Center(child: art('logo/SepsisGuard_Wordmark', 42)),
                    if (i == 0)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: widget.done,
                          child: const Text('Skip'),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: controller,
                  itemCount: 3,
                  onPageChanged: (v) => setState(() => i = v),
                  itemBuilder: (c, n) => LayoutBuilder(
                    builder: (c, b) => SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: stack([
                        SizedBox(
                          height: b.maxHeight * .63,
                          child: AnimatedBuilder(
                            animation: controller,
                            child: Align(
                              alignment: const Alignment(0, .7),
                              child: art(
                                'scenes/${['Scene_02_Wearable', 'Scene_03_Live_monitoring_intro', 'Scene_04_Connected_care'][n]}',
                                284,
                              ),
                            ),
                            builder: (_, w) => Transform.translate(
                              offset:
                                  Offset(
                                    ((controller.hasClients
                                                ? controller.page
                                                : 0.0) ??
                                            0.0) -
                                        n,
                                    0,
                                  ) *
                                  38,
                              child: w,
                            ),
                          ),
                        ),
                        enter(
                          title(
                            [
                              'Every heartbeat\nwithin reach.',
                              'All your vitals.\nOne simple view.',
                              'Keep your care\nteam connected.',
                            ][n],
                            34,
                          ),
                        ),
                        Text(
                          [
                            'Connect your wearable and follow vital signs from your phone.',
                            'See live readings, signal quality and device warnings in one place.',
                            'Share readings with your assigned care team or a paired desktop.',
                          ][n],
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 16,
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 32),
                child: Row(
                  children: [
                    Flexible(
                      flex: 3,
                      child: TextButton(
                        onPressed: i == 0 ? widget.done : () => move(i - 1),
                        child: Text(i == 0 ? 'Skip' : 'Back'),
                      ),
                    ),
                    const Spacer(),
                    for (int j = 0; j < 3; j++)
                      AnimatedContainer(
                        duration: fast,
                        width: j == i ? 24 : 8,
                        height: 8,
                        margin: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          color: i == j ? forest : white,
                        ),
                      ),
                    const Spacer(),
                    if (i == 2)
                      Flexible(
                        flex: 5,
                        child: action('Get started', widget.done),
                      )
                    else
                      IconButton.filled(
                        style: IconButton.styleFrom(
                          backgroundColor: white,
                          foregroundColor: forest,
                        ),
                        onPressed: () => move(i + 1),
                        icon: art('icons/Forward', 34),
                        tooltip: 'Next',
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
