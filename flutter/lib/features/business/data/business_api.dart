import '../../../core/net/api_client.dart';

/// Customer/business endpoints. Every returned value keeps the server's safe projection; the
/// client never expands a business-only customer into contacts or membership data.
class BusinessApi {
  const BusinessApi(this._client);

  final ApiClient _client;

  Future<Map<String, Object?>> permissions() async {
    final result = await _client.get<Map<String, Object?>>(
      '/business/permissions',
      decode: asJsonMap,
    );
    return result.data;
  }

  Future<Map<String, Object?>> grants() async {
    final result = await _client.get<Map<String, Object?>>(
      '/business/grants',
      decode: asJsonMap,
    );
    return result.data;
  }

  Future<Map<String, Object?>> customers({
    String? query,
    String? kind,
    int offset = 0,
    int limit = 50,
  }) async {
    final result = await _client.get<Map<String, Object?>>(
      '/business/customers',
      query: {
        'q': query,
        'kind': kind,
        'offset': offset,
        'limit': limit,
      },
      decode: asJsonMap,
    );
    return result.data;
  }

  Future<Map<String, Object?>> customer(String id) async {
    final result = await _client.get<Map<String, Object?>>(
      '/business/customers/$id',
      decode: asJsonMap,
    );
    return result.data;
  }

  Future<Map<String, Object?>> createCustomer(
    Map<String, Object?> body,
    String key,
  ) async {
    final result = await _client.write<Map<String, Object?>>(
      method: 'POST',
      path: '/business/customers',
      body: body,
      idempotencyKey: key,
      decode: asJsonMap,
    );
    return result.data;
  }

  Future<Map<String, Object?>> updateCustomer(
    String id,
    Map<String, Object?> body,
    int rowVersion,
    String key,
  ) async {
    final result = await _client.write<Map<String, Object?>>(
      method: 'PATCH',
      path: '/business/customers/$id',
      body: body,
      idempotencyKey: key,
      ifMatch: '"$rowVersion"',
      decode: asJsonMap,
    );
    return result.data;
  }

  Future<void> createContact(
    String customerId,
    Map<String, Object?> body,
    String key,
  ) async {
    await _client.write<void>(
      method: 'POST',
      path: '/business/customers/$customerId/contacts',
      body: body,
      idempotencyKey: key,
      decode: (_) {},
    );
  }

  Future<void> updateContact(
    String customerId,
    String contactId,
    Map<String, Object?> body,
    int rowVersion,
    String key,
  ) async {
    await _client.write<void>(
      method: 'PATCH',
      path: '/business/customers/$customerId/contacts/$contactId',
      body: body,
      idempotencyKey: key,
      ifMatch: '"$rowVersion"',
      decode: (_) {},
    );
  }

  Future<void> deleteContact(
    String customerId,
    String contactId,
    String key,
  ) async {
    await _client.write<void>(
      method: 'DELETE',
      path: '/business/customers/$customerId/contacts/$contactId',
      body: const {},
      idempotencyKey: key,
      decode: (_) {},
    );
  }

  Future<Map<String, Object?>> createMembership(
    String customerId,
    Map<String, Object?> body,
    String key,
  ) async {
    final result = await _client.write<Map<String, Object?>>(
      method: 'POST',
      path: '/business/customers/$customerId/memberships',
      body: body,
      idempotencyKey: key,
      decode: asJsonMap,
    );
    return result.data;
  }

  Future<Map<String, Object?>> updateMembership(
    String membershipId,
    Map<String, Object?> body,
    int rowVersion,
    String key,
  ) async {
    final result = await _client.write<Map<String, Object?>>(
      method: 'PATCH',
      path: '/business/memberships/$membershipId',
      body: body,
      idempotencyKey: key,
      ifMatch: '"$rowVersion"',
      decode: asJsonMap,
    );
    return result.data;
  }

  Future<Map<String, Object?>> addBenefit(
    String membershipId,
    Map<String, Object?> body,
    String key,
  ) async {
    final result = await _client.write<Map<String, Object?>>(
      method: 'POST',
      path: '/business/memberships/$membershipId/benefits',
      body: body,
      idempotencyKey: key,
      decode: asJsonMap,
    );
    return result.data;
  }

  Future<Map<String, Object?>> fulfill(
    String benefitId,
    Map<String, Object?> body,
    String key,
  ) async {
    final result = await _client.write<Map<String, Object?>>(
      method: 'POST',
      path: '/business/benefits/$benefitId/fulfillments',
      body: body,
      idempotencyKey: key,
      decode: asJsonMap,
    );
    return result.data;
  }

  Future<Map<String, Object?>> records({
    String? type,
    String? status,
    String? from,
    String? to,
    int offset = 0,
    int limit = 50,
  }) async {
    final result = await _client.get<Map<String, Object?>>(
      '/business/business-records',
      query: {
        'type': type,
        'status': status,
        'from': from,
        'to': to,
        'offset': offset,
        'limit': limit,
      },
      decode: asJsonMap,
    );
    return result.data;
  }

  Future<Map<String, Object?>> record(String id) async {
    final result = await _client.get<Map<String, Object?>>(
      '/business/business-records/$id',
      decode: asJsonMap,
    );
    return result.data;
  }

  Future<Map<String, Object?>> createRecord(
    Map<String, Object?> body,
    String key,
  ) async {
    final result = await _client.write<Map<String, Object?>>(
      method: 'POST',
      path: '/business/business-records',
      body: body,
      idempotencyKey: key,
      decode: asJsonMap,
    );
    return result.data;
  }

  Future<Map<String, Object?>> updateRecord(
    String id,
    Map<String, Object?> body,
    int rowVersion,
    String key,
  ) async {
    final result = await _client.write<Map<String, Object?>>(
      method: 'PATCH',
      path: '/business/business-records/$id',
      body: body,
      idempotencyKey: key,
      ifMatch: '"$rowVersion"',
      decode: asJsonMap,
    );
    return result.data;
  }

  Future<Map<String, Object?>> candidates({
    String? query,
    bool includeInactive = false,
  }) async {
    final result = await _client.get<Map<String, Object?>>(
      '/business/candidates',
      query: {
        'q': query,
        if (includeInactive) 'includeInactive': 'true',
      },
      decode: asJsonMap,
    );
    return result.data;
  }

  Future<Map<String, Object?>> stats({
    required String employeeId,
    required String from,
    required String to,
    int offset = 0,
    int limit = 50,
  }) async {
    final result = await _client.get<Map<String, Object?>>(
      '/business/employee-stats',
      query: {
        'employeeId': employeeId,
        'from': from,
        'to': to,
        'offset': offset,
        'limit': limit,
      },
      decode: asJsonMap,
    );
    return result.data;
  }

  Future<void> grant(
    String employeeId,
    String permission,
    Map<String, Object?> body,
    String key,
  ) async {
    await _client.write<void>(
      method: 'PUT',
      path: '/business/grants/$employeeId/$permission',
      body: body,
      idempotencyKey: key,
      decode: (_) {},
    );
  }

  Future<void> revoke(
    String employeeId,
    String permission,
    String key,
  ) async {
    await _client.write<void>(
      method: 'DELETE',
      path: '/business/grants/$employeeId/$permission',
      body: const {},
      idempotencyKey: key,
      decode: (_) {},
    );
  }
}
