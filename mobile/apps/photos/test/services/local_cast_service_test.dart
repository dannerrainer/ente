import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:photos/services/local_cast_service.dart";

void main() {
  test("serves only the current file at its token path", () async {
    final folder = await Directory.systemTemp.createTemp("cast_test");
    final first = File("${folder.path}/a.jpg")..writeAsBytesSync([1, 2, 3]);
    final second = File("${folder.path}/b.png")..writeAsBytesSync([4, 5]);
    final server = CastFileServer();
    final client = HttpClient();
    addTearDown(() async {
      client.close(force: true);
      await server.stop();
      await folder.delete(recursive: true);
    });
    Future<(int, List<int>, String?)> get(String url) async {
      final response = await (await client.getUrl(Uri.parse(url))).close();
      final bytes = await response.expand((chunk) => chunk).toList();
      return (
        response.statusCode,
        bytes,
        response.headers.contentType?.mimeType,
      );
    }

    await server.start(InternetAddress.loopbackIPv4);
    final firstUrl = server.serve(first, "image/jpeg");
    final (status, bytes, mimeType) = await get(firstUrl);
    expect(
      [status, bytes, mimeType],
      [
        200,
        [1, 2, 3],
        "image/jpeg",
      ],
    );

    final secondUrl = server.serve(second, "image/png");
    expect((await get(secondUrl)).$2, [4, 5]);
    expect((await get(firstUrl)).$1, 404);
    expect(
      (await get(Uri.parse(secondUrl).replace(path: "/x").toString())).$1,
      404,
    );
  });

  test("casts only image types the TV can show", () {
    expect(castMimeType("/a/IMG_1.JPG"), "image/jpeg");
    expect(castMimeType("/a/b.webp"), "image/webp");
    expect(castMimeType("/a/b.heic"), isNull);
  });
}
