import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import '../lang.dart';

/// Take the whole bill by Razorpay: show the QR, wait for the buyer to pay. Returns the paid
/// attempt (its id goes on the bill as counter_payment_id), or null if nobody paid.
Future<Map?> takeByRazorpay(BuildContext context, num total) async {
  final api = AppScope.of(context).session.api;
  Map? started;
  final ok = await guard(context, () async {
    started = await api.postJson('/online-payments/counter', {'amount': total.toStringAsFixed(2)}) as Map;
  });
  if (!ok || started == null || !context.mounted) return null;
  if (started!['paid'] == true) {
    final use = await confirm(context, 'Already paid'.tr,
        'Razorpay already has {0} ({1}) with no bill made for it. Use it for this bill?'.trf([rupees(total), started!['payment_id']]),
        ok: 'Use it'.tr);
    return use ? started : null;
  }
  return showDialog<Map>(context: context, barrierDismissible: false, builder: (_) => _QrDialog(api: api, attempt: started!, total: total));
}

class _QrDialog extends StatefulWidget {
  const _QrDialog({required this.api, required this.attempt, required this.total});
  final ApiClient api;
  final Map attempt;
  final num total;
  @override
  State<_QrDialog> createState() => _QrDialogState();
}

class _QrDialogState extends State<_QrDialog> {
  Timer? _timer;
  String? _note;

  String get _id => '${widget.attempt['id']}';

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _check());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    try {
      final r = await widget.api.getJson('/online-payments/counter/$_id') as Map;
      if (r['paid'] == true && mounted) {
        _timer?.cancel();
        Navigator.pop(context, r);
      } else if (mounted && _note != null) {
        setState(() => _note = null);
      }
    } catch (_) {
      if (mounted) setState(() => _note = 'No connection. Still waiting…'.tr);
    }
  }

  Future<void> _cancel() async {
    _timer?.cancel();
    try {
      final r = await widget.api.postJson('/online-payments/counter/$_id/cancel') as Map;
      if (mounted) Navigator.pop(context, r['paid'] == true ? r : null); // paid just before it was cancelled
    } catch (_) {
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.attempt['url'] as String?;
    return AlertDialog(
      title: Text('Pay {0}'.trf([rupees(widget.total)])),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        if (url != null && url.isNotEmpty)
          SizedBox(width: 220, height: 220, child: QrImageView(data: url, backgroundColor: Colors.white))
        else
          Text('No QR to show.'.tr),
        const SizedBox(height: 12),
        Text('Ask the buyer to scan and pay. This closes by itself once the money arrives.'.tr, textAlign: TextAlign.center),
        if (_note != null) Text(_note!, style: const TextStyle(color: badRed)),
      ]),
      actions: [TextButton(onPressed: _cancel, child: Text('Cancel'.tr))],
    );
  }
}
