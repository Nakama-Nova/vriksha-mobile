import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import '../lang.dart';

/// A product's photos and 3D model: what the website shows. Photos are picked from the gallery or
/// the camera and sent straight to the storage bucket, as the desktop does.
class ProductPhotosPage extends StatefulWidget {
  const ProductPhotosPage({super.key, required this.item});
  final Map item;
  @override
  State<ProductPhotosPage> createState() => _ProductPhotosPageState();
}

class _ProductPhotosPageState extends State<ProductPhotosPage> {
  int _gen = 0;
  bool _busy = false;

  String get _id => '${widget.item['id']}';

  static String _type(String name) {
    final n = name.toLowerCase();
    return n.endsWith('.png') ? 'image/png' : n.endsWith('.webp') ? 'image/webp' : 'image/jpeg';
  }

  Future<String?> _send(ApiClient api, XFile f) async {
    final size = await f.length();
    if (size > 10 * 1024 * 1024) return '{0}: larger than 10 MB'.trf([f.name]);
    final type = _type(f.name);
    try {
      Map signed;
      try {
        signed = await api.postJson('/uploads/presign', {
          'item_id': _id, 'kind': 'image', 'filename': f.name, 'content_type': type, 'size': size,
        }) as Map;
      } on ApiException catch (e) {
        if (e.status != 503) rethrow;
        // no bucket on this server: the plain upload still works
        await api.postFile('/items/$_id/assets', await f.readAsBytes(), f.name, type, {});
        return null;
      }
      await api.put(UploadTarget.fromJson(Map<String, dynamic>.from(signed)), File(f.path).openRead(), size, (_) {});
      await api.postJson('/items/$_id/assets/register',
          {'key': signed['key'], 'kind': 'image', 'visibility': 'public', 'content_type': type, 'alt': null});
      return null;
    } on ApiException catch (e) {
      return '${f.name}: ${e.message}';
    } catch (_) {
      return '${f.name}: the connection dropped while sending it. Try again.'.tr;
    }
  }

  Future<void> _add(ImageSource source) async {
    final api = AppScope.of(context).session.api;
    final picker = ImagePicker();
    final files = source == ImageSource.gallery
        ? await picker.pickMultiImage(maxWidth: 2400, imageQuality: 90)
        : [if (await picker.pickImage(source: source, maxWidth: 2400, imageQuality: 90) case final XFile x) x];
    if (files.isEmpty || !mounted) return;
    setState(() => _busy = true);
    final refused = <String>[];
    for (final f in files) {
      final why = await _send(api, f);
      if (why != null) refused.add(why);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _gen++;
    });
    if (refused.isEmpty) {
      snack(context, 'Photos added'.tr);
    } else {
      await infoSheet(context, 'Photos'.tr, [Text('Not added:\n{0}'.trf([refused.take(10).join('\n')]))]);
    }
  }

  Future<void> _delete(Map a) async {
    if (!await confirm(context, 'Delete it?'.tr, 'It leaves the website too.'.tr) || !mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => api.deleteJson('/items/$_id/assets/${a['id']}'))) setState(() => _gen++);
  }

  @override
  Widget build(BuildContext context) {
    final can = AppScope.of(context).session.can('assets:file:write');
    return Screen(
      title: 'Photos: {0}'.trf([widget.item['name']]),
      body: Loader<List>(
        key: ValueKey(_gen),
        load: (api) async => (await api.getJson('/items/$_id/assets') as List?) ?? [],
        builder: (c, rows, reload) => ListView(padding: const EdgeInsets.all(16), children: [
          hint('JPG, PNG or WebP photos up to 10 MB. Photos here are public once the product is shown on the website. A 3D model (.glb) is added from the desktop.'.tr),
          gap(12),
          if (can)
            Row(children: [
              Expanded(child: FilledButton(onPressed: _busy ? null : () => _add(ImageSource.gallery), child: Text(_busy ? 'Sending…'.tr : 'Add photos'.tr))),
              const SizedBox(width: 10),
              Expanded(child: OutlinedButton(onPressed: _busy ? null : () => _add(ImageSource.camera), child: Text('Take a photo'.tr))),
            ]),
          gap(12),
          if (rows.isEmpty) hint('No photos yet.'.tr),
          for (final a in rows.cast<Map>())
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RowCard(
                title: a['kind'] == 'glb' ? '3D model'.tr : 'Photo'.tr,
                lines: [
                  '${(numOf(a['bytes']) / 1024).round()} KB',
                  a['visibility'] == null || a['visibility'] == 'public' ? 'Visible on website'.tr : 'Staff only'.tr,
                ],
                trailing: can ? IconButton(onPressed: () => _delete(a), icon: const Icon(Icons.delete_outline, color: badRed)) : null,
              ),
            ),
        ]),
      ),
    );
  }
}
