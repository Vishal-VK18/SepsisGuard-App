import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:sepsisguard_mobile/services/push.dart';
import 'package:sepsisguard_mobile/data/packet.dart';

import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sepsisguard_mobile/features/access.dart';
import 'package:sepsisguard_mobile/features/home.dart';
import 'package:sepsisguard_mobile/data/monitor.dart';
import 'package:sepsisguard_mobile/services/watch.dart';
import 'package:sepsisguard_mobile/design.dart';
import 'package:sepsisguard_mobile/main.dart';

class Isolated extends Monitor {
  Isolated(super.uid, super.nurse, super.refresh);
  @override
  Future<void> init() async {
    if (nurse) {
      people['p'] = {'name': 'Test Patient', 'ward': 'A', 'bed': '4'};
      online = true;
    } else {
      watch = Watch(refresh, receive, (_, _) async {});
    }
    loading = false;
    change();
  }

  @override
  Future<List<Json>> history(String id, int start, int end) async => [];
  @override
  Future<void> shutdown() async {
    disposed = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final loader = FontLoader('Jakarta')
      ..addFont(rootBundle.load('assets/fonts/Jakarta.ttf'));
    await loader.load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  testWidgets(
    'notification routes require current assignment and clear on revocation',
    (t) async {
      FlutterSecureStorage.setMockInitialValues({});
      late Isolated monitor;
      await t.pumpWidget(
        MaterialApp(
          theme: style(),
          home: Home(
            uid: 'staff',
            profile: {'role': 'nurse', 'name': 'Fictional staff'},
            createMonitor: (uid, nurse, change) =>
                monitor = Isolated(uid, nurse, change),
          ),
        ),
      );
      await t.pumpAndSettle();
      Push.route.value = 'unauthorized';
      await t.pumpAndSettle();
      expect(find.text('Alert unavailable'), findsOneWidget);
      monitor.alerts['p'] = [
        {
          'id': 'event',
          'route': 'opaque',
          'patient': 'p',
          'status': 'active',
          'event': 'DANGER',
          'received': now,
        },
      ];
      Push.route.value = 'opaque';
      await t.pumpAndSettle();
      expect(find.text('Critical device alert'), findsOneWidget);
      monitor.remove('p');
      await t.pumpAndSettle();
      expect(find.text('Critical device alert'), findsNothing);
      expect(find.text('Alert unavailable'), findsOneWidget);
    },
  );
  testWidgets('reduced motion, larger type, validation and keyboard inset', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        theme: style(),
        home: const MediaQuery(
          data: MediaQueryData(
            size: Size(360, 740),
            disableAnimations: true,
            textScaler: TextScaler.linear(1.4),
            viewInsets: EdgeInsets.only(bottom: 200),
          ),
          child: Access(available: false),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Nurse'));
    await t.pumpAndSettle();
    await t.tap(find.text('Nurse'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Sign in'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sign in'));
    await t.pumpAndSettle();
    expect(find.text('Enter Work email'), findsOneWidget);
  });
  testWidgets(
    'cold launch, onboarding, nurse validation and persistent return',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(Guard(prefs: prefs, ready: Future.value(false)));
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      await t.tap(find.text('Skip').first);
      await t.pumpAndSettle();
      await t.tap(find.text('Nurse'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Sign in'));
      await t.pumpAndSettle();
      await t.tap(find.text('Sign in'));
      await t.pumpAndSettle();
      expect(find.text('Enter Work email'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(Guard(prefs: prefs, ready: Future.value(false)));
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(find.text('How will you use SepsisGuard?'), findsOneWidget);
    },
  );
  for (final width in [360, 390, 412, 430]) {
    testWidgets('intro, registration and role homes at $width', (t) async {
      t.view.physicalSize = Size(width.toDouble(), 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      FlutterSecureStorage.setMockInitialValues({'setup.fixture': 'done'});
      Future<void> show(Widget w) async {
        final key = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: style(),
              home: w,
            ),
          ),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 650));
        if (width == 390 && const bool.fromEnvironment('CAPTURE')) {
          final boundary = t.renderObject<RenderRepaintBoundary>(
            find.byKey(key),
          );
          final image = boundary.toImageSync();
          await t.runAsync(() async {
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File(
              'docs/${w is Home ? w.profile['role'] : w.runtimeType}.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      }

      await show(Intro(done: () {}));
      for (int i = 0; i < 2; i++) {
        await t.tap(find.byTooltip('Next'));
        await t.pumpAndSettle();
      }
      expect(find.text('Get started'), findsOneWidget);
      await show(const Access(available: false));
      await t.tap(find.text('Patient'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Create account'));
      await t.tap(find.text('Create account'));
      await t.pumpAndSettle();
      expect(find.text('Full name'), findsOneWidget);
      for (final role in ['patient', 'nurse']) {
        await show(
          Home(
            key: ValueKey(role),
            uid: 'fixture',
            profile: {'name': 'Fictional Person', 'role': role},
            createMonitor: Isolated.new,
          ),
        );
        expect(find.text('Fictional Person'), findsOneWidget);
        expect(
          find.text('Patients'),
          role == 'nurse' ? findsOneWidget : findsNothing,
        );
        if (role == 'nurse') {
          await t.tap(find.text('Patients'));
          await t.pumpAndSettle();
          await t.tap(find.text('Test Patient'));
          await t.pumpAndSettle();
        } else {
          await t.tap(find.text('Monitor'));
          await t.pump(const Duration(milliseconds: 600));
        }
        expect(find.text('Heart rate'), findsWidgets);
        await t.tap(find.text('History'));
        await t.pumpAndSettle();
        expect(find.text('No readings in this range'), findsOneWidget);
        await t.tap(find.text('Alerts'));
        await t.pumpAndSettle();
        expect(find.text('No warnings to display'), findsOneWidget);
      }
    });
  }
}
