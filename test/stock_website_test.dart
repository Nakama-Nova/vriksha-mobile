import 'package:flutter_test/flutter_test.dart';
import 'package:vriksha_capture/kit.dart';
import 'package:vriksha_capture/screens/stock_screen.dart';

void main() {
  test('the product form has the desktop Website tab options, filled from the product', () {
    final item = {
      'is_published': true,
      'slug': 'teak-chair',
      'short_desc': 'Hand carved',
      'wood_type': 'Teak',
      'made_to_order': true,
      'lead_time_days': 21,
      'is_furniture': true,
      'dimensions_mm': {'l': 600, 'w': 500},
    };
    final f = {for (final x in productFields(item)) x.key: x};
    for (final k in [
      'is_published', 'slug', 'description', 'short_desc', 'wood_type',
      'dim_l', 'dim_w', 'dim_h', 'made_to_order', 'lead_time_days', 'is_furniture',
    ]) {
      expect(f.containsKey(k), isTrue, reason: k);
    }
    expect(f['is_published']!.kind, K.flag);
    expect(f['is_published']!.initial, true);
    expect(f['dim_l']!.initial, 600);
    expect(f['dim_h']!.initial, isNull);
    expect(f['lead_time_days']!.initial, 21);
    expect(productFields().firstWhere((x) => x.key == 'is_published').initial, false);
  });

  test('saving sends the sizes as dimensions_mm and clears what was left blank', () {
    final body = productBody({
      'name': 'Chair', 'sku': 'C1', 'is_published': true,
      'dim_l': 600, 'dim_w': 500.0, 'dim_h': null, 'lead_time_days': 0,
    });
    expect(body['dimensions_mm'], {'l': 600, 'w': 500});
    expect(body.containsKey('dim_l'), isFalse);
    expect(body['lead_time_days'], isNull);
    expect(body['is_published'], true);
    expect(productBody({'dim_l': null})['dimensions_mm'], isNull);
  });
}
