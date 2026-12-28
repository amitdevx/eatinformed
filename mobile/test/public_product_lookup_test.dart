import 'package:flutter_test/flutter_test.dart';
import 'package:eatinformed/services/public_product_lookup.dart';

void main() {
  test('Public barcode lookup rejects an invalid check digit before network access', () async {
    await expectLater(
      PublicProductLookup.instance.lookup('12345678'),
      throwsA(isA<PublicProductLookupException>()),
    );
  });
}
