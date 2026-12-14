import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../api.dart';
import '../config.dart';
import '../session.dart';
import '../theme.dart';
import 'forgot_password_screen.dart';
import '../lang.dart';

/// The logo, two rounded fields, a pill sign-in button and "Forgot password?".
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.onSignedIn, this.notice});
  final void Function(Session) onSignedIn;
  final String? notice; // e.g. "Your session ended"

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _code = TextEditingController();
  bool _needCode = false; // two-step sign-in: the server asked for the authenticator code
  late String? _error = widget.notice;
  bool _passwordSet = false; // show [_error] as good news
  bool _busy = false;
  bool _show = false;
  late final Future<PackageInfo> _info = PackageInfo.fromPlatform();

  Future<void> _signIn() async {
    if (_user.text.trim().isEmpty || _pass.text.isEmpty) {
      setState(() {
        _error = 'Enter your username and password'.tr;
        _passwordSet = false;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _passwordSet = false;
    });
    try {
      final code = _code.text.trim();
      final login = await ApiClient(apiBaseUrl)
          .login(_user.text.trim(), _pass.text, otp: code.isEmpty ? null : code);
      final session = await SessionStore.save(login);
      widget.onSignedIn(session);
    } on ApiException catch (e) {
      final code = e.message.contains('authenticator app'); // the password was right
      setState(() {
        _needCode = _needCode || code;
        _error = e.status == 401 && !code ? 'Wrong username or password'.tr : e.message;
      });
    } catch (e) {
      // Signed in, but the phone could not keep the login (e.g. secure storage).
      setState(() => _error = 'Could not finish signing in: {0}'.trf([e]));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgot() async {
    final typed = _user.text.trim();
    final done = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => ForgotPasswordScreen(email: typed.contains('@') ? typed : '')));
    if (done == true && mounted) {
      _pass.clear();
      setState(() {
        _error = 'Password set. Sign in with your new password.'.tr;
        _passwordSet = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Image.asset('assets/brand/logo.png', height: 150, semanticLabel: 'Vriksha Studios'),
                const SizedBox(height: 10),
                Text('Staff sign in'.tr, style: serif(28)),
                const SizedBox(height: 24),
                TextField(
                  controller: _user,
                  autocorrect: false,
                  decoration: InputDecoration(labelText: 'Username'.tr, prefixIcon: Icon(Icons.person_outline)),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _pass,
                  obscureText: !_show,
                  decoration: InputDecoration(
                    labelText: 'Password'.tr,
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: TextButton(
                      onPressed: () => setState(() => _show = !_show),
                      child: Text(_show ? 'Hide'.tr : 'Show'.tr),
                    ),
                  ),
                  onSubmitted: (_) => _signIn(),
                ),
                if (_needCode) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _code,
                    autofocus: true,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: 'Code from authenticator app'.tr,
                      helperText: 'Lost your phone? Type a recovery code.'.tr,
                      prefixIcon: Icon(Icons.shield_outlined),
                    ),
                    onSubmitted: (_) => _signIn(),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: _passwordSet ? okGreen : badRed)),
                ],
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _busy ? null : _signIn,
                    child: _busy
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Text('Sign in'.tr),
                            SizedBox(width: 8),
                            Icon(Icons.arrow_forward, size: 18),
                          ]),
                  ),
                ),
                const SizedBox(height: 4),
                TextButton(onPressed: _busy ? null : _forgot, child: Text('Forgot password?'.tr)),
                TextButton.icon(
                  onPressed: () => showDisplaySettings(context),
                  icon: const Icon(Icons.translate),
                  label: Text('Language and text size'.tr, textAlign: TextAlign.center),
                ),
                const SizedBox(height: 4),
                FutureBuilder(
                  future: _info, // no number if the phone cannot say which version it has
                  builder: (_, info) => Text(info.hasData ? 'Staff desk · v{0}'.trf([info.data!.version]) : 'Staff desk'.tr,
                      style: const TextStyle(fontSize: 12, color: textMuted)),
                ),
              ]),
            ),
          ),
        ),
      );
}
