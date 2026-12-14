import 'package:flutter/material.dart';

import '../api.dart';
import '../config.dart';
import '../kit.dart';
import '../theme.dart';
import '../widgets.dart';
import '../lang.dart';

const _minPassword = 8;

/// What is wrong with the second step, or null (the desktop's code_problem).
String? codeProblem(String email, String code, String password, String repeat) {
  if (!email.contains('@')) return 'Enter the email the code was sent to.'.tr;
  if (code.trim().length < 4) return 'Enter the code from the email.'.tr;
  if (password.length < _minPassword) return 'The password needs at least {0} characters.'.trf([_minPassword]);
  if (password != repeat) return 'The two passwords do not match.'.tr;
  return null;
}

/// "Forgot password?" on the sign-in screen, and the way a newly added person chooses
/// their password: the server emails a code, then the person types it with a password
/// of their own. The server answers the first step the same for any address. Pops true
/// once the password is set. The desktop's ForgotPasswordDialog.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.email = '', this.api});
  final String email;
  final ApiClient? api; // tests pass their own

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  bool _haveCode = false; // the second step
  bool _busy = false;
  String _message = '';
  bool _good = false;

  ApiClient get _api => widget.api ?? ApiClient(apiBaseUrl);

  @override
  void dispose() {
    for (final c in [_email, _code, _password, _repeat]) {
      c.dispose();
    }
    super.dispose();
  }

  void _say(String message, {bool good = false}) => setState(() {
        _message = message;
        _good = good;
      });

  void _go(bool haveCode) => setState(() {
        _haveCode = haveCode;
        _message = '';
      });

  Future<void> _post(String path, Map<String, String> body, VoidCallback done) async {
    setState(() => _busy = true);
    try {
      await _api.postJson(path, body);
      if (mounted) done();
    } on ApiException catch (e) {
      if (mounted) _say(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _sendCode() {
    final email = _email.text.trim();
    if (!email.contains('@')) return _say('Enter the email address on your account.'.tr);
    _say('Sending…'.tr, good: true);
    _post('/auth/password/forgot', {'email': email}, () {
      _go(true);
      _say('If that email belongs to an account, a code is on its way. It can take a minute.'.tr, good: true);
    });
  }

  void _setPassword() {
    final email = _email.text.trim(), code = _code.text.trim();
    final problem = codeProblem(email, code, _password.text, _repeat.text);
    if (problem != null) return _say(problem);
    _say('Saving…'.tr, good: true);
    _post('/auth/password/set', {'email': email, 'code': code, 'new_password': _password.text},
        () => Navigator.pop(context, true));
  }

  Widget _field(TextEditingController c, String label, IconData icon, {bool secret = false, String? hintText}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          obscureText: secret,
          autocorrect: false,
          keyboardType: c == _email ? TextInputType.emailAddress : TextInputType.text,
          decoration: InputDecoration(labelText: label, hintText: hintText, prefixIcon: Icon(icon)),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.white,
        appBar: BrandAppBar(title: 'Forgot password'.tr, back: true),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Center(
              child: CircleAvatar(
                radius: 40,
                backgroundColor: surfaceWarm,
                child: Icon(Icons.lock_reset, size: 40, color: brandGold),
              ),
            ),
            gap(20),
            Text(
              _haveCode
                  ? 'Type the code from the email and choose your new password.'.tr
                  : 'Enter your email and we will send you a code. You then choose your own password.'.tr,
              textAlign: TextAlign.center,
              style: const TextStyle(color: textMuted),
            ),
            gap(20),
            _field(_email, 'Email'.tr, Icons.mail_outline, hintText: 'name@example.com'),
            if (_haveCode) ...[
              _field(_code, 'Code'.tr, Icons.pin_outlined, hintText: '8 letters and numbers'.tr),
              _field(_password, 'New password'.tr, Icons.lock_outline, secret: true, hintText: 'at least {0} characters'.trf([_minPassword])),
              _field(_repeat, 'Repeat'.tr, Icons.lock_outline, secret: true),
            ],
            if (_message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_message,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w600, color: _good ? okGreen : badRed)),
              ),
            FilledButton(
              onPressed: _busy ? null : (_haveCode ? _setPassword : _sendCode),
              child: Text(_haveCode ? 'Set password'.tr : 'Send me a code'.tr),
            ),
            gap(6),
            TextButton(
              onPressed: _busy ? null : () => _go(!_haveCode),
              child: Text(_haveCode ? 'Send a new code'.tr : 'I already have a code'.tr),
            ),
          ]),
        ),
      );
}
