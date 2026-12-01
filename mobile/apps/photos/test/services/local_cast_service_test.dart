import "dart:io";

import "package:flutter/painting.dart";
import "package:flutter_test/flutter_test.dart";
import "package:photos/services/local_cast_service.dart";

void main() {
  test("finds the zoomed part of the photo and its JPEG size", () {
    // A 4000x3000 photo fits as 400x300 in the middle of a 400x800 viewer.
    const viewport = Size(400, 800);
    const image = Size(4000, 3000);
    final center = castRegion((
      viewport: viewport,
      scale: 2,
      offset: Offset.zero,
    ), image);
    final topLeft = castRegion((
      viewport: viewport,
      scale: 4,
      offset: const Offset(600, 600),
    ), image);
    expect(
      [
        castRegion((
          viewport: viewport,
          scale: 1.001,
          offset: Offset.zero,
        ), image),
        center,
        topLeft,
        castCropSize(center!, image),
        castCropSize(const Rect.fromLTWH(0, 0, 0.1, 0.1), image),
      ],
      [
        null,
        const Rect.fromLTRB(0.25, 0, 0.75, 1),
        const Rect.fromLTRB(0, 0, 0.25, 0.333),
        (720, 1080),
        (400, 300),
      ],
    );
  });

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

    final rangeRequest = await client.getUrl(Uri.parse(firstUrl));
    rangeRequest.headers.set(HttpHeaders.rangeHeader, "bytes=1-");
    final rangeResponse = await rangeRequest.close();
    expect(
      [rangeResponse.statusCode, await rangeResponse.expand((c) => c).toList()],
      [
        206,
        [2, 3],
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

  test("casts only file types the TV can show", () {
    expect(castMimeType("/a/IMG_1.JPG"), "image/jpeg");
    expect(castMimeType("/a/b.webp"), "image/webp");
    expect(castMimeType("/a/IMG_2.MOV"), "video/mp4");
    expect(castMimeType("/a/b.heic"), isNull);
  });

  test("reads the byte range of a request", () {
    expect(parseByteRange(null, 100), isNull);
    expect(parseByteRange("bytes=0-", 100), (start: 0, end: 99));
    expect(parseByteRange("bytes=10-19", 100), (start: 10, end: 19));
    expect(parseByteRange("bytes=90-200", 100), (start: 90, end: 99));
    expect(parseByteRange("bytes=-30", 100), (start: 70, end: 99));
    expect(() => parseByteRange("bytes=100-", 100), throwsFormatException);
  });
}
