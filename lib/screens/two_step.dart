import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../kit.dart';
import '../lang.dart';

/// Switch two-step sign-in (a code from an authenticator app) on or off for yourself.
/// This phone stays signed in; the code is asked at the next sign-in.
Future<void> twoStepSignIn(BuildContext context) async {
  final api = AppScope.of(context).session.api;
  var on = false;
  if (!await guard(context, () async => on = (await api.getJson('/auth/me') as Map)['two_step'] == true)) return;
  if (!context.mounted) return;
  final v = await showForm(context, 'Two-step sign-in'.tr, [
    F('password', 'Your password'.tr, kind: K.password, required: true),
  ],
      about: on
          ? 'It is ON. Enter your password to switch it off.'.tr
          : 'Signing in on a new device will also ask for a code from your authenticator app.'.tr,
      ok: on ? 'Switch off'.tr : 'Set up'.tr);
  if (v == null || !context.mounted) return;
  final password = {'password': v['password']};
  if (on) {
    await guard(context, () async => api.postJson('/auth/me/two-step/disable', password),
        done: 'Two-step sign-in is off'.tr);
    return;
  }
  Map? made;
  if (!await guard(context, () async => made = await api.postJson('/auth/me/two-step/setup', password) as Map)) return;
  if (!context.mounted) return;
  final added = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Add the key'.tr),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Install Google Authenticator, then add this shop to it:'.tr),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () async {
            var opened = false;
            try {
              opened = await launchUrl(Uri.parse('${made!['otpauth_url']}'), mode: LaunchMode.externalApplication);
            } catch (_) {}
            if (!opened && c.mounted) snack(c, 'No authenticator app found. Install one, or type the key into it.'.tr);
          },
          child: Text('Open authenticator app'.tr),
        ),
        const SizedBox(height: 12),
        Text('Or type this key into it:'.tr),
        SelectableText('${made!['secret']}'),
        TextButton(
          onPressed: () => Clipboard.setData(ClipboardData(text: '${made!['secret']}')),
          child: Text('Copy key'.tr),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Cancel'.tr)),
        TextButton(onPressed: () => Navigator.pop(c, true), child: Text('I added it'.tr)),
      ],
    ),
  );
  if (added != true || !context.mounted) return;
  final typed = await showForm(context, 'Check it works'.tr, [
    F('code', '6-digit code from the app'.tr, required: true),
  ], ok: 'Switch on'.tr);
  if (typed == null || !context.mounted) return;
  List? codes;
  if (!await guard(context,
      () async => codes = (await api.postJson('/auth/me/two-step/enable', {'code': typed['code']}) as Map)['recovery_codes'] as List)) {
    return;
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      title: Text('Two-step sign-in is on'.tr),
      content: SingleChildScrollView(
        child: SelectableText('Write these recovery codes on paper. If you lose your phone, each one '
            'signs you in once. They are not shown again.\n\n{0}'.trf([codes!.join('\n')])),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text('I saved them'.tr))],
    ),
  );
}
