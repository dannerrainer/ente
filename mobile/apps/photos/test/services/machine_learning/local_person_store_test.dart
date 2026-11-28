import "dart:convert";
import "dart:io";

import "package:dio/dio.dart";
import "package:flutter_test/flutter_test.dart";
import "package:path_provider_platform_interface/path_provider_platform_interface.dart";
import "package:photos/gateways/entity/entity_gateway.dart";
import "package:photos/gateways/entity/models/type.dart";
import "package:photos/services/machine_learning/face_ml/person/local_person_store.dart";
import "package:shared_preferences/shared_preferences.dart";

void main() {
  late Directory tempDir;
  late PathProviderPlatform previousPathProvider;

  setUpAll(() async {
    previousPathProvider = PathProviderPlatform.instance;
    tempDir = await Directory.systemTemp.createTemp("local_person_store_test_");
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
  });

  tearDownAll(() async {
    PathProviderPlatform.instance = previousPathProvider;
    await tempDir.delete(recursive: true);
  });

  test("local person store keeps persons on the device", () async {
    SharedPreferences.setMockInitialValues({});
    final store = LocalPersonStore(
      await SharedPreferences.getInstance(),
      EntityGateway(Dio(BaseOptions(baseUrl: "http://127.0.0.1:1"))),
    );

    final added = await store.addOrUpdate(EntityType.cgroup, {"name": "Anna"});
    expect(added.id, startsWith("cgroup_local_"));

    final updated = await store.addOrUpdate(EntityType.cgroup, {
      "name": "Anna B",
    }, id: added.id);
    final persons = await store.getEntities(EntityType.cgroup);
    expect(persons, hasLength(1));
    expect(jsonDecode(persons.single.data)["name"], "Anna B");
    expect(updated.updatedAt, greaterThan(added.updatedAt));
    expect((await store.getEntity(EntityType.cgroup, added.id))?.id, added.id);
    expect(await store.getHashForIds([added.id]), isNotEmpty);

    await store.deleteEntry(added.id);
    expect(await store.getEntities(EntityType.cgroup), isEmpty);
    expect(await store.syncEntity(EntityType.cgroup), 0);
  });
}

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}
