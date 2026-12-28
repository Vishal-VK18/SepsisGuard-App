import 'dart:convert';

import '../data/store.dart' show secure;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../data/cloud.dart';
export '../data/cloud.dart' show Json, Cloud;

import '../design.dart';

String authMessage(String code) => switch (code) {
  'invalid-email' => 'Check the email address.',
  'email-already-in-use' =>
    'This email is already registered. Sign in or reset your password.',
  'invalid-credential' ||
  'user-not-found' ||
  'wrong-password' => 'Check your email and password.',
  'weak-password' => 'Use a stronger password with at least eight characters.',
  'user-disabled' =>
    'This account is disabled. Contact your hospital administrator.',
  'network-request-failed' ||
  'unavailable' => 'Check your connection and retry.',
  'too-many-requests' => 'Too many attempts. Wait a few minutes and retry.',
  'requires-recent-login' => 'Sign in again before continuing.',
  'permission-denied' =>
    'Access denied. Check your verification or contact your administrator.',
  _ => 'Could not complete authentication. Please try again.',
};
Future<void> authAction(Future<void> Function() action) async {
  try {
    await action();
  } on FirebaseException catch (e) {
    throw Notice(authMessage(e.code));
  }
}

String? validate(String name, String? value, [String? password]) {
  final s = value ?? '';
  if (s.trim().isEmpty) {
    return 'Enter $name';
  }
  if (name.contains('email') &&
      !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s)) {
    return 'Enter a valid email address';
  }
  if (name == 'Password' && s.length < 8) {
    return 'Use at least 8 characters';
  }
  if (name == 'Confirm password' && s != password) {
    return 'Passwords must match';
  }
  if (name == 'Date of birth') {
    final d = DateTime.tryParse(s);
    if (d == null ||
        d.toIso8601String().split('T').first != s ||
        d.isAfter(DateTime.now()) ||
        d.year < 1850) {
      return 'Use YYYY-MM-DD and a valid date in the past';
    }
  }
  return null;
}

String routeFor(bool verified, Json? p) {
  if (!verified) {
    return 'verify';
  }
  if (p == null) {
    return 'complete';
  }
  if (p['role'] == 'patient' || p['role'] == 'nurse') {
    return p['role'];
  }
  return 'pending';
}

class Account extends StatefulWidget {
  const Account({super.key, required this.user, required this.open});
  final User user;
  final Widget Function(Json) open;
  @override
  State<Account> createState() => _AccountState();
}

class _AccountState extends State<Account> {
  Json? cached;
  String get cacheKey => 'profile.${widget.user.uid}';
  @override
  void initState() {
    super.initState();
    restore();
  }

  Future<void> restore() async {
    String? raw;
    try {
      raw = await secure.read(key: cacheKey);
    } catch (_) {
      return;
    }
    if (raw != null && mounted && cached == null) {
      final saved = jsonDecode(raw);
      if (saved['role'] == 'patient') {
        setState(() => cached = saved);
      }
    }
  }

  late var stream = FirebaseFirestore.instance
      .doc('users/${widget.user.uid}')
      .snapshots(includeMetadataChanges: true);
  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    Widget message(String label, String body, List<Widget> items) => Scaffold(
      body: page([
        art('Guardy_Mail', 180),
        title(label, 29),
        Text(body),
        ...items,
        TextButton(
          onPressed: FirebaseAuth.instance.signOut,
          child: const Text('Log out'),
        ),
      ]),
    );
    if (!user.emailVerified) {
      return message(
        'Check your inbox',
        'Verify your email, then refresh here.',
        [
          Busy('I verified my email', () async {
            await authAction(() async {
              await user.reload();
              final current = FirebaseAuth.instance.currentUser;
              if (current?.emailVerified != true) {
                throw Notice(
                  'Email verification is still pending. Open the link in your email first.',
                );
              }
              await current!.getIdToken(true);
            });
          }),
          Busy('Send verification email', () async {
            await authAction(user.sendEmailVerification);
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Verification requested')),
              );
            }
          }),
        ],
      );
    }
    return StreamBuilder(
      stream: stream,
      builder: (c, s) {
        if (s.hasError) {
          return message(
            'Access unavailable',
            'Could not confirm your profile. Check your network or ask the project administrator to verify Firestore access.',
            [
              action(
                'Retry',
                () => setState(() {
                  stream = FirebaseFirestore.instance
                      .doc('users/${user.uid}')
                      .snapshots(includeMetadataChanges: true);
                }),
              ),
            ],
          );
        }
        if (!s.hasData || s.data!.metadata.isFromCache) {
          if (cached != null) {
            return widget.open(cached!);
          }
          return message(
            'Checking access',
            'Waiting for server confirmation.',
            [const LinearProgressIndicator()],
          );
        }
        final p = s.data!.data();
        if (p?['role'] == 'patient') {
          cached = p;
          secure.write(
            key: cacheKey,
            value: jsonEncode(
              p,
              toEncodable: (v) =>
                  v is Timestamp ? v.millisecondsSinceEpoch : null,
            ),
          );
        } else {
          cached = null;
          secure.delete(key: cacheKey);
        }
        switch (routeFor(true, p)) {
          case 'complete':
            return const Access(available: true, complete: true);
          case 'pending':
            if (p?['role'] == 'revoked' || p?['role'] == 'rejected') {
              return message(
                'Nurse access unavailable',
                'Your request was rejected or access was revoked. Contact your hospital administrator.',
                [],
              );
            }
            return message(
              'Approval pending',
              'A hospital administrator must verify your staff ID and approve access. This page updates automatically.',
              [],
            );
          default:
            return widget.open(p!);
        }
      },
    );
  }
}

class Access extends StatefulWidget {
  const Access({
    super.key,
    required this.available,
    this.complete = false,
    this.retry,
  });
  final VoidCallback? retry;
  final bool available, complete;
  @override
  State<Access> createState() => _AccessState();
}

class _AccessState extends State<Access> {
  String? role;
  late String mode = widget.complete ? 'Register' : 'Sign in';
  final form = GlobalKey<FormState>();
  final fields = <String, TextEditingController>{};
  bool agree = false, show = false;
  @override
  void dispose() {
    for (final f in fields.values) {
      f.dispose();
    }
    super.dispose();
  }

  void reset(String m) {
    setState(() {
      mode = m;
      agree = false;
      for (final f in fields.values) {
        f.clear();
      }
      form.currentState?.reset();
    });
  }

  bool get nurse => role == 'Nurse';
  String get email => nurse ? 'Work email' : 'Your email';
  String val(String k) => fields[k]?.text.trim() ?? '';
  Widget field(String k, {bool optional = false}) {
    final secret = k.toLowerCase().contains('password');
    return TextFormField(
      key: ValueKey(k),
      controller: fields.putIfAbsent(k, TextEditingController.new),
      obscureText: secret && !show,
      autocorrect: false,
      maxLength: secret ? 128 : 100,
      keyboardType: k.contains('email')
          ? TextInputType.emailAddress
          : TextInputType.text,
      decoration: InputDecoration(
        counterText: '',
        labelText: k,
        hintText: k == 'Date of birth' ? 'YYYY-MM-DD' : null,
        suffixIcon: secret
            ? IconButton(
                tooltip: 'Show or hide password',
                onPressed: () => setState(() => show = !show),
                icon: Icon(show ? Icons.visibility_off : Icons.visibility),
              )
            : null,
      ),
      validator: (v) => optional
          ? (v!.isNotEmpty &&
                    k.contains('Contact') &&
                    !RegExp(r'^[+0-9 ()-]{6,20}$').hasMatch(v)
                ? 'Check phone number'
                : null)
          : validate(k, v, fields['Password']?.text),
    );
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) {
      return;
    }
    if (mode == 'Register' && !agree) {
      throw Notice('Please read and accept the privacy notice.');
    }
    if (!widget.available) {
      throw Notice('Firebase is unavailable. Retry the connection.');
    }
    final auth = FirebaseAuth.instance;
    final address = val(email), pass = fields['Password']?.text ?? '';
    final data = {
      'name': val('Full name'),
      'hospital': val('Hospital'),
      'request': role,
      'staff': val('Staff ID'),
      'dob': val('Date of birth'),
      'contact': val('Contact number'),
      'privacy': true,
    };
    try {
      if (mode == 'Reset password') {
        await auth.sendPasswordResetEmail(email: address);
        if (mounted) {
          reset('Check your inbox');
        }
        return;
      }
      if (mode == 'Sign in') {
        await auth.signInWithEmailAndPassword(email: address, password: pass);
        return;
      }
      final user = widget.complete
          ? auth.currentUser!
          : (await auth.createUserWithEmailAndPassword(
              email: address,
              password: pass,
            )).user!;
      if (!widget.complete) {
        try {
          await user.sendEmailVerification();
        } on FirebaseAuthException {
          // Verification can be resent from the authenticated verification view.
        }
      }
      await Cloud(user.uid).register(data);
    } on FirebaseException catch (e) {
      throw Notice(authMessage(e.code));
    }
  }

  @override
  Widget build(BuildContext context) {
    final reg = mode == 'Register';
    return PopScope(
      canPop: role == null && !widget.complete,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) {
          if (role != null) {
            reset(widget.complete ? 'Register' : 'Sign in');
            setState(() => role = null);
          } else {
            FirebaseAuth.instance.signOut();
          }
        }
      },
      child: Scaffold(
        backgroundColor: reg && role != null ? mint : warm,
        body: page([
          Row(
            children: [
              if (role != null)
                BackButton(
                  onPressed: () {
                    reset(widget.complete ? 'Register' : 'Sign in');
                    setState(() => role = null);
                  },
                ),
              Expanded(child: art('logo/SepsisGuard_Wordmark', 48)),
              if (widget.complete)
                TextButton(
                  onPressed: FirebaseAuth.instance.signOut,
                  child: const Text('Log out'),
                ),
            ],
          ),
          if (role == null) ...[
            const SizedBox(height: 18),
            title('How will you use SepsisGuard?', 31),
            sub(
              widget.complete
                  ? 'Finish your profile'
                  : 'Choose an account type to get started.',
            ),
            for (final r in ['Patient', 'Nurse'])
              enter(
                panel(
                  Row(
                    children: [
                      Expanded(
                        child: stack([
                          title(r, 24),
                          Text(
                            r == 'Patient'
                                ? 'Connect your watch and follow your health readings.'
                                : 'Monitor assigned patients and receive alerts.',
                          ),
                          const Align(
                            alignment: Alignment.centerLeft,
                            child: CircleAvatar(
                              backgroundColor: white,
                              child: Icon(Icons.arrow_forward),
                            ),
                          ),
                        ]),
                      ),
                      Flexible(child: art(r, 174)),
                    ],
                  ),
                  tap: () => setState(() => role = r),
                  color: r == 'Patient' ? sun : jade,
                  pad: 20,
                ),
              ),
            sub(
              'Monitoring prototype • Never rely on this app as your only emergency alert pathway.',
            ),
          ] else if (mode == 'Check your inbox') ...[
            art('Guardy_Mail', 190),
            title(mode),
            const Text(
              'If an account exists, check your email for a reset link.',
            ),
            action('Back to sign in', () => reset('Sign in')),
          ] else
            Form(
              key: form,
              child: stack([
                if (reg)
                  tile(
                    nurse ? 'Join your care team' : 'Create your profile',
                    nurse
                        ? 'Staff approval is required.'
                        : 'Set up your personal account.',
                    pic: role,
                    color: jade,
                  )
                else
                  panel(
                    art(
                      mode == 'Sign in'
                          ? 'scenes/Scene_05_Welcome_back'
                          : 'Guardy_Mail',
                      165,
                    ),
                    color: cream,
                    pad: 6,
                  ),
                title(
                  reg
                      ? 'Create account'
                      : mode == 'Sign in'
                      ? 'Welcome back'
                      : mode,
                  28,
                ),
                sub('$role account'),
                if (reg) field('Full name'),
                if (!widget.complete) field(email),
                if (reg) ...[
                  field('Hospital', optional: !nurse),
                  if (nurse)
                    field('Staff ID')
                  else ...[
                    field('Date of birth'),
                    field('Contact number', optional: true),
                  ],
                ],
                if (!widget.complete && mode != 'Reset password')
                  field('Password'),
                if (reg && !widget.complete) field('Confirm password'),
                if (reg) ...[
                  sub(
                    'Your profile is stored in Firebase. Watch records stay encrypted on this phone and sync to your account. Enable care team sharing to let approved assigned nurses review readings and warnings. Exports leave the app.',
                  ),
                  CheckboxListTile(
                    value: agree,
                    onChanged: (v) => setState(() => agree = v!),
                    title: const Text('I accept the privacy notice'),
                  ),
                ],
                if (mode == 'Sign in')
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => reset('Reset password'),
                      child: const Text('Forgot password?'),
                    ),
                  ),
                Busy(
                  reg
                      ? (nurse ? 'Request verification' : 'Create account')
                      : mode,
                  submit,
                ),
                if (!widget.complete)
                  OutlinedButton(
                    onPressed: () =>
                        reset(mode == 'Sign in' ? 'Register' : 'Sign in'),
                    child: Text(
                      mode == 'Sign in' ? 'Create account' : 'Back to sign in',
                    ),
                  ),
              ]),
            ),
          if (!widget.available)
            tile(
              'Could not start Firebase',
              'Check your connection and tap to retry.',
              tap: widget.retry,
              color: cream,
              pic: 'Guardy_Repair',
            ),
        ]),
      ),
    );
  }
}
