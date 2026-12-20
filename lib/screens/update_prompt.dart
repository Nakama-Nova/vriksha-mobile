import 'package:flutter/material.dart';

import '../lang.dart';
import '../shop_status.dart';
import '../theme.dart';
import '../updates.dart';

/// Ask the user for consent, download & verify the APK in-app, and launch Android's
/// system package installer (or guide them to the "Allow from this source" toggle).
Future<void> promptAndInstallUpdate(BuildContext context, ShopStatus status) async {
  final u = status.update;
  if (u == null || status.downloadingUpdate) return;

  final consented = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Install update {0}?'.trf([u.version])),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (u.notes.isNotEmpty) ...[
            Text(u.notes, style: const TextStyle(fontSize: 13, color: textMuted)),
            const SizedBox(height: 10),
          ],
          Text(
            'Size: {0}. The update will be downloaded and verified in the app, then Android will ask you to confirm installation.'
                .trf([u.sizeLabel]),
            style: const TextStyle(fontSize: 13),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel'.tr)),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Download & install'.tr)),
      ],
    ),
  );

  if (consented != true || !context.mounted) return;
  final res = await status.installUpdate();
  if (!context.mounted) return;

  if (res == InstallResult.needsPermission) {
    final openSettings = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Allow app updates'.tr),
        content: Text(
          'Allow Vriksha Desk to install updates in Android settings, then tap Install update again.'.tr,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel'.tr)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Open settings'.tr)),
        ],
      ),
    );
    if (openSettings == true) {
      await status.openInstallSettings();
    }
  } else if (status.updateError != null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(status.updateError!)),
    );
  }
}
