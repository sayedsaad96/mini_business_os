import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/posting/canonical_json.dart';

void main() {
  test('canonical JSON sorts nested keys and preserves list order', () {
    final fixture = <String, Object?>{
      'z': [
        1,
        true,
        null,
        {'b': 'نص', 'a': 2},
      ],
      'a': {'d': 4, 'c': 3},
      'schema_version': 2,
    };

    expect(
      canonicalJson(fixture),
      '{"a":{"c":3,"d":4},"schema_version":2,'
      '"z":[1,true,null,{"a":2,"b":"نص"}]}',
    );
    expect(
      contentHash(fixture),
      '9491554a500b804be373f5e68576efd559c5ab03df3cf203c66d3aca7f48a5b4',
    );
  });

  test(
    'the posting bundle fingerprint matches the Postgres contract fixture',
    () {
      final bundle = <String, Object?>{
        'schema_version': 2,
        'event_id': '11111111-1111-1111-1111-111111111116',
        'transaction_id': '11111111-1111-1111-1111-111111111120',
        'merchant_id': '11111111-1111-1111-1111-111111111111',
        'branch_id': '11111111-1111-1111-1111-111111111112',
        'device_id': '11111111-1111-1111-1111-111111111115',
        'writer_epoch': 1,
        'device_sequence': 1,
        'action': 'sale.checkout',
        'effects': {
          'payments': <Object?>[],
          'sale': {
            'branch_id': '11111111-1111-1111-1111-111111111112',
            'id': '11111111-1111-1111-1111-111111111120',
            'merchant_id': '11111111-1111-1111-1111-111111111111',
            'total_amount': 100,
          },
          'sale_items': <Object?>[],
        },
      };

      expect(
        bundleContentHash(bundle),
        '8681127b04387d8fbfd7101e6af33dcfecac278823d6441ecf2bf358d338c721',
      );
      expect(
        bundleContentHash({...bundle, 'payload_hash': 'ignored'}),
        bundleContentHash(bundle),
      );
    },
  );
}
