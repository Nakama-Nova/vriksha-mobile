// Language and text size, remembered on this phone. The English text is the key:
// 'Save'.tr, or '{0} days'.trf([n]). A missing phrase shows in English.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'words.dart';

const languages = {'te': 'తెలుగు', 'ta': 'தமிழ்', 'kn': 'ಕನ್ನಡ', 'en': 'English', 'hi': 'हिन्दी'};
final textSizes = {1.0: 'Normal text', 1.15: 'Large text', 1.3: 'Largest text'};

String language = 'en';
double textSize = 1.0;

extension Tr on String {
  String get tr {
    final w = words[this]?[const ['te', 'ta', 'kn', 'hi'].indexOf(language).clamp(0, 3)];
    return language == 'en' || w == null || w.isEmpty ? this : w;
  }

  String trf(List<Object?> args) =>
      tr.replaceAllMapped(RegExp(r'\{(\d+)\}'), (m) => '${args[int.parse(m[1]!)]}');
}

/// Call before the first screen, and in the background isolate before a notification.
Future<void> loadLanguage() async {
  final p = await SharedPreferences.getInstance();
  await p.reload(); // the choice may have changed since this isolate last read it
  language = languages.containsKey(p.getString('language')) ? p.getString('language')! : 'en';
  textSize = textSizes.containsKey(p.getDouble('textSize')) ? p.getDouble('textSize')! : 1.0;
}

Future<void> setDisplay({String? lang, double? size}) async {
  language = lang ?? language;
  textSize = size ?? textSize;
  // Screens hold their words in const and kept widgets, so rebuild every one; typed text stays.
  void dirty(Element e) {
    e.markNeedsBuild();
    e.visitChildren(dirty);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(dirty);
  final p = await SharedPreferences.getInstance();
  await p.setString('language', language);
  await p.setDouble('textSize', textSize);
}

/// The chosen size on top of the phone's own, without the two piling up past 1.6.
double scaled(double system) => textSize == 1.0 ? system : min(system * textSize, max(system, 1.6));

Widget scaleText(BuildContext context, Widget? child) {
  final mq = MediaQuery.of(context);
  if (textSize == 1.0) return child!;
  final system = mq.textScaler.scale(14) / 14;
  return MediaQuery(
    data: mq.copyWith(textScaler: TextScaler.linear(scaled(system))),
    child: child!,
  );
}

Future<void> showDisplaySettings(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => Builder(builder: (context) {
        Widget choices<T>(String title, Map<T, String> all, T chosen, void Function(T) pick) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final e in all.entries)
                    ChoiceChip(label: Text(e.value), selected: e.key == chosen, onSelected: (_) => pick(e.key)),
                ]),
                const SizedBox(height: 20),
              ],
            );
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: SizedBox(
              width: double.infinity,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                choices('Language'.tr, languages, language, (v) => setDisplay(lang: v)),
                choices('Text size'.tr, {for (final e in textSizes.entries) e.key: e.value.tr}, textSize,
                    (v) => setDisplay(size: v)),
              ]),
            ),
          ),
        );
      }),
    );
