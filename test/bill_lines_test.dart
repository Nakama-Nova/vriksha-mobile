import 'package:flutter_test/flutter_test.dart';
import 'package:vriksha_capture/screens/bill_lines.dart';
import 'package:vriksha_capture/screens/new_bill_screen.dart';

const lot = {
  'id': 'l',
  'label': 'TL-1  Teak',
  'form': 'sawn',
  'length_ft': '10.00',
  'width_in': '12.00',
  'thickness_in': '2.00',
  'pieces': 30,
  'cft_per_piece': '1.667',
};
const item = {'id': 'r', 'label': 'DM-1  Burma teak beam', 'quantity': '4.000', 'unit': 'pc', 'estimated_value': '9500'};

Map<String, Object?> asked([Map<String, Object?> over = const {}]) =>
    {'pieces': 3, 'unit': 'rft', 'cut': false, 'rate': 100.0, 'charge': 50.0, 'charge_note': 'planing', 'gst': 18, ...over};

void main() {
  test('a buyer registered in another state means IGST', () {
    expect(goesAway('29', '33ABCDE1234F1Z5'), isTrue);
    expect(goesAway('29', '29ABCDE1234F1Z5'), isFalse);
    expect(goesAway('29', null), isFalse);
    expect(goesAway(null, '33ABCDE1234F1Z5'), isFalse);
  });

  test('billed units follow the pieces, less a kept offcut; kg is weighed', () {
    expect(['cft', 'rft', 'piece', 'kg'].map((u) => billedAfterOffcut(u, 3, lot, null)), [5.001, 30, 3, null]);
    final offcut = offcutOf({'cut': true, 'off_length': 4}, lot)!;
    expect(offcut, {'length_ft': '4.00', 'pieces': 1});
    expect(billedAfterOffcut('rft', 3, lot, offcut), 26);
    expect(billedAfterOffcut('cft', 3, lot, offcut), 4.334);
    expect(billedAfterOffcut('piece', 3, lot, offcut), 3);
  });

  test('a timber line is sent as the server takes it', () {
    expect(timberProblem(asked(), lot), isNull);
    final line = timberLine(asked(), lot);
    expect(line.request, {
      'timber_lot_id': 'l',
      'quantity': 3,
      'unit': 'rft',
      'rate': '100.00',
      'timber_qty': '30.000',
      'gst_percent': '18.00',
      'charge': '50.00',
      'charge_note': 'planing',
    });
    expect([line.base, line.tax, line.tag], [3050, 549, '3 pc · 30 rft']);
    expect(line.name, 'TL-1  Teak: 3 pc, 30 rft + planing');
    expect(timberPreview(asked(), lot), 'Billed: 30 rft\nLine total ₹3,599.00  (₹3,050.00 + GST ₹549.00)');
  });

  test('a timber line says what is missing', () {
    expect(timberProblem(asked({'pieces': 31}), lot), 'Pieces: a whole number from 1 to 30.');
    expect(timberProblem(asked({'unit': 'kg'}), lot), 'Enter the billed quantity (weigh it for kg).');
    expect(timberProblem(asked({'unit': 'kg', 'timber_qty': 40}), lot), isNull);
    expect(timberProblem(asked({'cut': true}), lot), 'Enter the length of the piece.');
    expect(timberProblem(asked({'gst': 101}), lot), startsWith('Pick a GST rate'));
  });

  test('a recovered item carries its price for the quantity sold', () {
    final v = <String, Object?>{'demo_qty': 4, 'price': 9000.0, 'gst': 0, 'basis': null};
    expect(recoveredProblem(v, item), isNull);
    expect(recoveredLine(v, item).request,
        {'demo_item_id': 'r', 'quantity': 1, 'demo_qty': '4.000', 'rate': '9000.00', 'demo_gst': '0.00'});
    expect(recoveredProblem({...v, 'demo_qty': 5}, item), 'Only 4 pc is left.');
    expect(recoveredProblem({...v, 'basis': 'weight'}, item), startsWith('Sold by weight'));
    final weighed = recoveredLine({...v, 'basis': 'weight', 'weight': 120, 'slip': 'S1'}, item);
    expect(weighed.name, 'DM-1  Burma teak beam: 4 pc, 120 kg (slip S1)');
    expect(weighed.request['weight_kg'], '120.000');
  });

  test('a product line, and where a bill is sold from', () {
    final line = BillLine.product('i', 'Chair', 100, 18)..qty = 2;
    expect(line.request, {'item_id': 'i', 'quantity': 2});
    expect([line.base, line.tax], [200, 36]);

    final sellers = sellingPlaces([
      {'id': 'y', 'kind': 'depot', 'has_till': true},
      {'id': 's', 'kind': 'shop'},
      {'id': 'w', 'kind': 'workshop'},
      {'id': 'x', 'kind': 'shop', 'is_active': false},
    ]);
    expect(sellers.map((p) => p['id']), ['y', 's']);
    expect(startPlace(sellers, null), 's'); // the only shop
    expect(startPlace(sellers, 'y'), 'y');
    expect(startPlace([], 'y'), isNull);
  });
}
