import 'package:flutter_test/flutter_test.dart';
import 'package:majlis/main.dart';

void main() {
  test('test build has no live billing and insecure endpoints cannot enable it',
      () {
    expect(billingEnabled, false);
    expect(
        canUseBilling(enabled: false, endpoint: 'https://example.com'), false);
    expect(canUseBilling(enabled: true, endpoint: 'http://example.com'), false);
    expect(canUseBilling(enabled: true, endpoint: 'https://user@example.com'),
        false);
    expect(canUseBilling(enabled: true, endpoint: 'https://example.com'), true);
  });
}
