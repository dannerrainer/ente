import "dart:io";

import "package:ente_strings/ente_strings.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:path_provider_platform_interface/path_provider_platform_interface.dart";
import "package:photos/db/device_files_db.dart";
import "package:photos/db/files_db.dart";
import "package:photos/ente_theme_data.dart";
import "package:photos/models/file/file.dart";
import "package:photos/services/filter/device_path_filter.dart";
import "package:photos/ui/home/exclude_albums_filter.dart";

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test("leaves out the files of the excluded albums", () async {
    final directory = await Directory.systemTemp.createTemp("exclude_albums_");
    final previousPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _PathProvider(directory.path);
    addTearDown(() async {
      await (await FilesDB.instance.sqliteAsyncDB).close();
      PathProviderPlatform.instance = previousPathProvider;
      await directory.delete(recursive: true);
    });
    await FilesDB.instance.insertPathIDToLocalIDMapping({
      "rome": {"1", "2"},
      "camera": {"3"},
    });
    final files = [
      for (final id in ["1", "2", "3"]) EnteFile()..localID = id,
    ];

    final remaining = await withoutFilesInDevicePaths(files, {"rome"});
    expect(remaining.map((file) => file.localID), ["3"]);
    expect(await withoutFilesInDevicePaths(files, {}), files);
  });

  testWidgets("returns the picked albums, and none after Clear", (
    tester,
  ) async {
    Set<String>? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: lightThemeData,
        localizationsDelegates: StringsLocalizations.localizationsDelegates,
        supportedLocales: StringsLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              child: const Text("Open"),
              onPressed: () async {
                result = await showModalBottomSheet<Set<String>>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => const ExcludeAlbumsSheet(
                    albums: [
                      (pathID: "camera", name: "Camera", count: 3),
                      (pathID: "rome", name: "Rome", count: 2),
                    ],
                    excludedPathIDs: {"camera"},
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );

    Future<void> open() async {
      await tester.tap(find.text("Open"));
      await tester.pumpAndSettle();
    }

    await open();
    await tester.tap(find.text("Camera"));
    await tester.tap(find.text("Rome"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Apply"));
    await tester.pumpAndSettle();
    expect(result, {"rome"});

    await open();
    await tester.tap(find.text("Clear"));
    await tester.pumpAndSettle();
    expect(result, isEmpty);
  });
}

class _PathProvider extends PathProviderPlatform {
  _PathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}
