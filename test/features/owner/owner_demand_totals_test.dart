import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/features/owner/domain/services/owner_cloud_client.dart';

void main() {
  Map<String, dynamic> payload(Map<String, dynamic> extra) => {
    'branch_id': 'branch',
    'branch_name': 'Branch',
    'server_time': '2026-12-27T00:00:00Z',
    'totals': {
      'sales': '100',
      'count': '1',
      'collections': '100',
      'expenses': '0',
      'cash': '100',
      'receivables': '0',
      'payables': '0',
      'shifts': '1',
      ...extra,
    },
  };

  test('optional demand aggregates parse without changing required totals', () {
    final result = OwnerCloudBranchFreshness.fromJson(
      payload({
        'demand_requests': '3',
        'demand_available': '1',
        'demand_recovered_minor': '15000',
      }),
    );
    expect(result.totals?['sales'], 100);
    expect(result.totals?['demand_requests'], 3);
    expect(result.totals?['demand_available'], 1);
    expect(result.totals?['demand_recovered_minor'], 15000);
  });

  test('old and incomplete optional payloads retain financial totals', () {
    for (final extras in <Map<String, dynamic>>[
      {},
      {'demand_requests': '3'},
      {
        'demand_requests': '3',
        'demand_available': '-1',
        'demand_recovered_minor': '15000',
      },
    ]) {
      final result = OwnerCloudBranchFreshness.fromJson(payload(extras));
      expect(result.totals?['sales'], 100);
      expect(result.totals?.containsKey('demand_requests'), false);
    }
  });
}
