import '../../core/net/api_client.dart';

class CrmApi {
  const CrmApi(this.client);
  final ApiClient client;

  Future<Map<String, Object?>> get(String path, [Map<String, Object?>? query]) async =>
      (await client.get<Map<String, Object?>>(
        '/crm$path', query: query, decode: asJsonMap,
      )).data;

  Future<Map<String, Object?>> write(String method, String path,
      Map<String, Object?> body, String key, {int? version}) async =>
      (await client.write<Map<String, Object?>>(
        method: method, path: '/crm$path', body: body,
        idempotencyKey: key,
        ifMatch: version == null ? null : '"$version"',
        decode: asJsonMap,
      )).data;

  Future<Map<String, Object?>> upload(String path, String fileName,
      List<int> bytes, Map<String, String> fields, {String? key}) async =>
      (await client.upload(path: '/crm$path', fileName: fileName,
          bytes: bytes, fields: fields, idempotencyKey: key)).data;

  Future<List<int>> download(String path) => client.download('/crm$path');

  Stream<Map<String, Object?>> pages(
    String path, [
    Map<String, Object?> query = const {},
  ]) async* {
    int? offset;
    do {
      final page = await get(path, {
        ...query,
        'limit': 200,
        'offset': ?offset,
      });
      yield page;
      final next = page['nextOffset'];
      offset = next is int && next > (offset ?? 0) ? next : null;
    } while (offset != null);
  }
}
