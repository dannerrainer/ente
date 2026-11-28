import "dart:convert";
import "dart:typed_data";

import "package:path/path.dart" show join;
import "package:path_provider/path_provider.dart";
import "package:photos/db/common/base.dart";
import "package:photos/gateways/entity/entity_gateway.dart";
import "package:photos/gateways/entity/models/type.dart";
import "package:photos/models/local_entity_data.dart";
import "package:photos/service_locator.dart";
import "package:photos/services/entity_service.dart";
import "package:sqlite_async/sqlite_async.dart";
import "package:uuid/uuid.dart";

/// Keeps persons of the local gallery mode on the device, without an Ente account.
class LocalPersonStore extends EntityService with SqlDbBase {
  static const _databaseName = "ente.local_persons.db";
  static const _migrationScripts = [
    '''
CREATE TABLE IF NOT EXISTS entities (
  id TEXT PRIMARY KEY NOT NULL,
  type TEXT NOT NULL,
  data TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);
''',
  ];

  LocalPersonStore(super.prefs, super.gateway);

  static LocalPersonStore? _instance;

  static LocalPersonStore get instance => _instance ??= LocalPersonStore(
    ServiceLocator.instance.prefs,
    EntityGateway(ServiceLocator.instance.enteDio),
  );

  Future<SqliteDatabase>? _dbFuture;

  Future<SqliteDatabase> get _db => _dbFuture ??= _openDB();

  Future<SqliteDatabase> _openDB() async {
    final dir = await getApplicationDocumentsDirectory();
    final db = SqliteDatabase(
      path: join(dir.path, _databaseName),
      maxReaders: 2,
    );
    await migrate(db, _migrationScripts);
    return db;
  }

  LocalEntityData _fromRow(Map<String, dynamic> row) => LocalEntityData(
    id: row["id"] as String,
    type: EntityType.values.byName(row["type"] as String),
    data: row["data"] as String,
    ownerID: 0,
    updatedAt: row["updated_at"] as int,
  );

  String _placeholders(int count) => List.filled(count, "?").join(",");

  @override
  Future<List<LocalEntityData>> getEntities(EntityType type) async {
    final rows = await (await _db).getAll(
      "SELECT * FROM entities WHERE type = ?",
      [type.name],
    );
    return rows.map(_fromRow).toList();
  }

  @override
  Future<List<LocalEntityData>> getCertainEntities(
    EntityType type,
    List<String> ids,
  ) async {
    if (ids.isEmpty) return [];
    final rows = await (await _db).getAll(
      "SELECT * FROM entities WHERE type = ? AND id IN (${_placeholders(ids.length)})",
      [type.name, ...ids],
    );
    return rows.map(_fromRow).toList();
  }

  @override
  Future<LocalEntityData?> getEntity(EntityType type, String id) async {
    final row = await (await _db).getOptional(
      "SELECT * FROM entities WHERE type = ? AND id = ?",
      [type.name, id],
    );
    return row == null ? null : _fromRow(row);
  }

  @override
  Future<LocalEntityData> addOrUpdate(
    EntityType type,
    Map<String, dynamic> jsonMap, {
    String? id,
    bool addWithCustomID = false,
    int? expectedUpdatedAt,
  }) async {
    final db = await _db;
    final entityID = id ?? "${type.name}_local_${const Uuid().v4()}";
    final previous = await getEntity(type, entityID);
    var updatedAt = DateTime.now().microsecondsSinceEpoch;
    if (previous != null && updatedAt <= previous.updatedAt) {
      updatedAt = previous.updatedAt + 1;
    }
    final data = LocalEntityData(
      id: entityID,
      type: type,
      data: jsonEncode(jsonMap),
      ownerID: 0,
      updatedAt: updatedAt,
    );
    await db.execute(
      "INSERT OR REPLACE INTO entities (id, type, data, updated_at) VALUES (?, ?, ?, ?)",
      [data.id, type.name, data.data, data.updatedAt],
    );
    return data;
  }

  @override
  Future<void> deleteEntry(String id) async {
    await (await _db).execute("DELETE FROM entities WHERE id = ?", [id]);
  }

  @override
  Future<void> syncEntities() async {}

  @override
  Future<int> syncEntity(EntityType type) async => 0;

  @override
  int lastSyncTime(EntityType type) => 0;

  @override
  Future<String?> getPreHashForEntities(
    EntityType type,
    List<String> ids,
  ) async {
    if (ids.isEmpty) return null;
    final row = await (await _db).get(
      "SELECT GROUP_CONCAT(id || ':' || updated_at, ',') AS pre_hash FROM entities WHERE type = ? AND id IN (${_placeholders(ids.length)})",
      [type.name, ...ids],
    );
    return row["pre_hash"] as String?;
  }

  @override
  Future<Map<String, int>> getUpdatedAts(
    EntityType type,
    List<String> ids,
  ) async {
    if (ids.isEmpty) return {};
    final rows = await (await _db).getAll(
      "SELECT id, updated_at FROM entities WHERE type = ? AND id IN (${_placeholders(ids.length)})",
      [type.name, ...ids],
    );
    return {
      for (final row in rows) row["id"] as String: row["updated_at"] as int,
    };
  }

  @override
  Future<Uint8List> getOrCreateEntityKey(EntityType type) {
    throw UnsupportedError("Local persons are not encrypted");
  }
}
