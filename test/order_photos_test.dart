import 'package:flutter_test/flutter_test.dart';
import 'package:vriksha_capture/screens/orders_screen.dart';

void main() {
  test('photos are counted, and left out of the specs line', () {
    expect(specsWords({'wood': 'teak', 'budget': null, 'photos': 2}), 'wood: teak');
    expect(photoCount({'photos': 2}), 2);
    expect(photoCount({'wood': 'teak'}), 0);
  });
}
