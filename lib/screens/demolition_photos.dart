import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../kit.dart';
import '../theme.dart';
import 'demolition_screen.dart' show word;
import 'documents_page.dart' show checkDocument, docType;
import '../lang.dart';

// Pictures of a demolition site (for example from a GPS map camera app): a wall of
// thumbnails, adding several at once, and one picture large with its caption, time,
// place and map link. The desktop's demolition_photos.

List<(String, Object?)> get stages => <(String, Object?)>[
  ('Before'.tr, 'before'), ('During the work'.tr, 'during'), ('After clearing'.tr, 'after'),
  ('Something that came out'.tr, 'item'), ('A paper or slip'.tr, 'paper'),
];

Map<String, String> get _placeFrom =>
    {'file': 'saved in the file'.tr, 'stamp': 'read off the printed stamp: please check it'.tr, 'typed': 'typed in'.tr};

String placeText(Map photo) {
  if (photo['latitude'] == null) return 'No place could be read. Press Set the place and type what is printed on the picture.'.tr;
  final how = _placeFrom[photo['place_from']];
  return 'At {0}, {1}'
      '{2}'.trf([numOf(photo['latitude']).toStringAsFixed(6), numOf(photo['longitude']).toStringAsFixed(6), how == null ? '' : '  ($how)']);
}

/// What is written under a picture: its caption or stage, and the day it was taken.
String captionOf(Map photo) {
  final day = '${photo['taken_at'] ?? photo['created_at'] ?? ''}';
  return '${photo['caption'] ?? word(stages, photo['stage'])}\n'
      '${day.length > 10 ? day.substring(0, 10) : day}${photo['latitude'] != null ? '  · placed'.tr : ''}';
}

Uri mapLink(Object? latitude, Object? longitude) {
  final lat = numOf(latitude).toStringAsFixed(6), lon = numOf(longitude).toStringAsFixed(6);
  return Uri.parse('https://www.openstreetmap.org/?mlat=$lat&mlon=$lon#map=19/$lat/$lon');
}

Future<void> openMap(BuildContext c, Object? latitude, Object? longitude) async {
  if (!await launchUrl(mapLink(latitude, longitude), mode: LaunchMode.externalApplication) && c.mounted) {
    snack(c, 'The map could not be opened.'.tr);
  }
}

/// Send pictures one by one, untouched (a resized one loses the printed stamp's detail).
/// Returns "name: why" for each that was not added; the others still go.
Future<List<String>> sendPictures(ApiClient api, String building, List<XFile> files, Map about) async {
  final refused = <String>[];
  for (final x in files) {
    final problem = checkDocument(x.name, await x.length());
    if (problem != null) {
      refused.add('${x.name}: $problem');
      continue;
    }
    try {
      await api.postFile('/demolition/buildings/$building/photos', await x.readAsBytes(), x.name, docType(x.name)!, {
        'stage': '${about['stage']}',
        if (about['caption'] != null) 'caption': '${about['caption']}',
      });
    } on ApiException catch (e) {
      refused.add('${x.name}: ${e.message}');
      if (e.status == 401) break; // signed out: the rest cannot go either
    }
  }
  return refused;
}

/// The Pictures part of a building's page, as slivers so only the pictures on the screen
/// are fetched. [changed] is called after one was removed or placed.
List<Widget> pictureSlivers(BuildContext context, List<Map> photos,
        {required bool mayWrite, required bool sending, required VoidCallback add, required Future<void> Function() changed}) =>
    [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        sliver: SliverList.list(children: [
          if (mayWrite)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(onPressed: sending ? null : add, child: Text('Add pictures'.tr)),
            ),
          gap(),
          hint(sending
              ? 'Sending the pictures...'.tr
              : photos.isEmpty
                  ? 'No pictures yet. Add the ones from your GPS map camera app: the place printed on them is read '
                      'automatically. A sharp, full-size picture reads best.'.tr
                  : 'Tap a picture to see it large.'.tr),
        ]),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 200, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.8),
          itemCount: photos.length,
          itemBuilder: (_, i) {
            final p = photos[i];
            return InkWell(
              key: ValueKey(p['id']),
              onTap: () async {
                if (await pushScoped<bool>(context, PictureScreen(photo: p, mayWrite: mayWrite)) == true) await changed();
              },
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(14), child: _Picture(p['id'], width: 400, fit: BoxFit.cover))),
                const SizedBox(height: 4),
                Text(captionOf(p), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: textMuted)),
              ]),
            );
          },
        ),
      ),
    ];

/// One picture from the server, decoded no wider than [width].
class _Picture extends StatefulWidget {
  const _Picture(this.id, {required this.width, required this.fit});
  final Object? id;
  final int width;
  final BoxFit fit;
  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  late final _bytes = AppScope.of(context).session.api.getBytes('/demolition/photos/${widget.id}/image');

  Widget get _broken => Center(child: Text('This picture cannot be shown here.'.tr, textAlign: TextAlign.center));

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _bytes,
        builder: (_, got) {
          if (got.hasError) return _broken;
          final bytes = got.data;
          if (bytes == null) return const Center(child: CircularProgressIndicator());
          return Image.memory(bytes, cacheWidth: widget.width, fit: widget.fit, errorBuilder: (_, _, _) => _broken);
        },
      );
}

/// One picture, large. Pops true when it was removed or its place was set.
class PictureScreen extends StatelessWidget {
  const PictureScreen({super.key, required this.photo, required this.mayWrite});
  final Map photo;
  final bool mayWrite;

  Future<void> _remove(BuildContext context) async {
    if (!await confirm(context, 'Remove picture'.tr, 'Remove this picture for good?'.tr, ok: 'Remove'.tr) || !context.mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => await api.deleteJson('/demolition/photos/${photo['id']}'), done: 'Removed'.tr) && context.mounted) {
      Navigator.pop(context, true);
    }
  }

  /// The place typed or pasted from the stamp on the picture.
  Future<void> _place(BuildContext context) async {
    final v = await showForm(context, 'Place of the picture'.tr, [
      F('text', 'Lat and Long printed on it'.tr, required: true, hint: 'Lat 13.440123 Long 79.550456'.tr),
    ]);
    if (v == null || !context.mounted) return;
    final api = AppScope.of(context).session.api;
    if (await guard(context, () async => await api.putJson('/demolition/photos/${photo['id']}/place', v), done: 'Place saved'.tr) &&
        context.mounted) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final placed = photo['latitude'] != null;
    final taken = '${photo['taken_at'] ?? ''}'.replaceFirst('T', ' ');
    return Screen(
      title: 'Picture'.tr,
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SizedBox(height: 420, child: InteractiveViewer(child: _Picture(photo['id'], width: 1600, fit: BoxFit.contain))),
        gap(),
        SelectableText([
          '${word(stages, photo['stage'])}${photo['caption'] == null ? '' : ': ${photo['caption']}'}',
          if (taken.isNotEmpty) 'Taken {0}'.trf([taken.length > 16 ? taken.substring(0, 16) : taken]),
          placeText(photo),
        ].join('\n')),
        gap(),
        Wrap(spacing: 10, runSpacing: 8, children: [
          if (placed) OutlinedButton(onPressed: () => openMap(context, photo['latitude'], photo['longitude']), child: Text('Open on map'.tr)),
          if (mayWrite) OutlinedButton(onPressed: () => _place(context), child: Text(placed ? 'Correct the place'.tr : 'Set the place'.tr)),
          if (mayWrite) OutlinedButton(onPressed: () => _remove(context), child: Text('Remove picture'.tr)),
        ]),
      ]),
    );
  }
}
