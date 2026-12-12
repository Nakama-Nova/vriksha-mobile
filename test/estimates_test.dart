import 'package:flutter_test/flutter_test.dart';
import 'package:vriksha_capture/screens/estimates_screen.dart';

void main() {
  test('estimates: what is refused, and what is sent', () {
    final e = <String, Object?>{
      'kind': 'furniture',
      'title': 'Teak table',
      'party_name': 'Ravi',
      'profit_percent': 25,
      'lines': <Map>[
        {'section': 'wood', 'description': 'Teak', 'quantity': 10, 'rate': 800, 'piece': 'Table'},
      ],
    };
    expect(estimateProblem(e), isNull);
    expect(estimateProblem({...e, 'lines': <Map>[]}), 'Add at least one line.');
    expect(estimateProblem({...e, 'party_name': ' '}), contains('who'));
    final body = estimateBody(e);
    expect(body['lines'], [
      {'piece': 'Table', 'section': 'wood', 'description': 'Teak', 'quantity': '10.000', 'unit': 'pc', 'rate': '800.00'},
    ]);
    expect((body['profit_percent'], body['quoted_amount']), ('25.00', null));
    // nothing typed: the server fills in the shop's usual number of days
    expect(body.containsKey('valid_days'), isFalse);
    expect(estimateBody({...e, 'valid_days': 30})['valid_days'], 30);
  });

  test('only demolition lists recovered material, and money we pay says so', () {
    expect(sectionsFor('furniture').any((s) => s.$2 == 'recovered'), isFalse);
    expect(sectionsFor('demolition').any((s) => s.$2 == 'recovered'), isTrue);
    expect(estimateTotal({'direction': 'we_pay', 'total': '500'}), 'We pay ₹500.00');
  });

  test('a line from the price list keeps the rate and which timber it is', () {
    final line = priceLine({'species': 'Teak', 'form': 'sawn', 'grade': null, 'unit': 'cft', 'rate': '3200.00', 'species_id': 's1', 'grade_id': null}, 4);
    expect(line['description'], 'Teak, sawn');
    final sent = (estimateBody({'lines': [line]})['lines'] as List).single as Map;
    expect(sent['rate'], '3200.00');
    expect(sent['quantity'], '4.000');
    expect(sent['species_id'], 's1');
    expect(sent.containsKey('grade_id'), false);
  });
}
