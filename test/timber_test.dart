import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vriksha_capture/kit.dart';
import 'package:vriksha_capture/screens/timber_screen.dart';
import 'package:vriksha_capture/session.dart';
import 'package:vriksha_capture/theme.dart';

Map<String, Object?> receipt([Map<String, Object?> over = const {}]) => {
      'species_id': 's',
      'grade_id': null,
      'form': 'sawn',
      'length_ft': 10,
      'width_in': 12,
      'thickness_in': 2,
      'girth_in': 48,
      'pieces': 30,
      'place_id': 'p',
      'cost_total': null,
      ...over,
    };

void main() {
  test('volume as the server works it out: sawn by section, a log by its quarter girth', () {
    expect(lotCft(receipt()), 50);
    expect(lotCft(receipt({'form': 'log', 'pieces': 1})), 10);
    expect(lotCft(receipt({'width_in': null})), 0); // half filled
    expect(volumeText(receipt()), 'Volume: 50.000 cft  (1.416 m³)');
    expect(sizeText({'form': 'sawn', 'length_ft': '10.00', 'width_in': '12.00', 'thickness_in': '2.00'}), '10 ft x 12 in x 2 in');
    expect(sizeText({'form': 'log', 'length_ft': '8.50', 'girth_in': '48.00'}), '8.5 ft, girth 48 in');
  });

  test('a receipt sends only the measures of its kind', () {
    final sawn = receipt();
    expect(tidyReceive(sawn), isNull);
    expect([sawn['length_ft'], sawn['width_in'], sawn['girth_in'], sawn['pieces'], sawn['cost_total']],
        ['10.00', '12.00', null, 30, null]);
    final log = receipt({'form': 'log', 'cost_total': 1500.0});
    expect(tidyReceive(log), isNull);
    expect([log['width_in'], log['thickness_in'], log['girth_in'], log['cost_total']], [null, null, '48.00', '1500.00']);
    expect(tidyReceive(receipt({'species_id': null})), startsWith('Pick the species and the yard.'));
    expect(tidyReceive(receipt({'pieces': 1.5})), 'Pieces is a whole number.');
    expect(tidyReceive(receipt({'thickness_in': 0})), 'Fill in the measurements so the volume can be worked out.');
  });

  test('issuing needs no more pieces than there are, and a reason', () {
    expect(tidyPieces({'pieces': 31, 'note': 'door job'}, 'pieces', 1, 30), 'Pieces: a whole number from 1 to 30.');
    expect(tidyPieces({'pieces': 2, 'note': null}, 'pieces', 1, 30), 'Say which job it is for, or why.');
    final counted = <String, Object?>{'counted_pieces': 0, 'note': 'recount'};
    expect(tidyPieces(counted, 'counted_pieces', 0, 100000), isNull);
    expect(counted['counted_pieces'], 0);
  });

  test('the yard summary and a ledger line read as on the desktop', () {
    expect(summaryText([]), startsWith('Nothing in the yards yet.'));
    expect(summaryText([
      {'species': 'Teak', 'cft': '30.000'},
      {'species': 'Teak', 'cft': '20.000'},
    ]), 'In the yards now: Teak 50.0 cft (1.42 m³)');
    expect(movementWord({'kind': 'write_off'}, const []), 'Write off');
    expect(movementWord({'kind': 'move', 'to_place_id': 'p'}, const [{'id': 'p', 'name': 'Shed'}]), 'Move to Shed');
  });

  test('an achari looks at the yard but changes nothing', () {
    final s = Session('https://shop.test', 't', 'u', 'achari');
    expect(s.allows('timber'), isTrue);
    expect(s.can('timber:lot:receive'), isFalse);
    expect(s.can('timber:lot:issue'), isFalse);
  });

  testWidgets('the volume shows while the receive form is filled', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: brandTheme(),
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
            onPressed: () => showForm(c, 'Receive a lot', const [
              F('length_ft', 'Length, feet', kind: K.number),
              F('girth_in', 'Girth, inches (log)', kind: K.number),
            ], preview: (v) => volumeText({...v, 'form': 'log', 'pieces': 1})),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Volume: fill in the measurements'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Length, feet'), '10');
    await tester.enterText(find.widgetWithText(TextField, 'Girth, inches (log)'), '48');
    await tester.pump();
    expect(find.text('Volume: 10.000 cft  (0.283 m³)'), findsOneWidget);
  });
}
