import "dart:async";
import "dart:io";
import "dart:math";

import "package:ente_cast/ente_cast.dart";
import "package:flutter/foundation.dart";
import "package:logging/logging.dart";
import "package:path/path.dart" as p;
import "package:photos/models/file/file.dart";
import "package:photos/module/download/file.dart";

const _mimeTypes = {
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".png": "image/png",
  ".webp": "image/webp",
  ".gif": "image/gif",
  ".mp4": "video/mp4",
  ".m4v": "video/mp4",
  // The TV rejects "video/quicktime", but plays the H.264 or HEVC inside a .mov as MP4.
  ".mov": "video/mp4",
  ".webm": "video/webm",
};

/// The byte range of a "Range: bytes=..." header, or null for the full file.
/// Throws [FormatException] for a range that is not in the file.
({int start, int end})? parseByteRange(String? header, int length) {
  if (header == null) return null;
  final match = RegExp(r"^bytes=(\d*)-(\d*)$").firstMatch(header.trim());
  if (match == null) return null;
  final first = int.tryParse(match.group(1)!);
  final last = int.tryParse(match.group(2)!);
  final ({int start, int end}) range;
  if (first == null) {
    if (last == null || last == 0) throw const FormatException();
    range = (start: max(0, length - last), end: length - 1);
  } else {
    range = (start: first, end: min(last ?? length - 1, length - 1));
  }
  if (range.start >= length || range.start > range.end) {
    throw const FormatException();
  }
  return range;
}

String? castMimeType(String path) =>
    _mimeTypes[p.extension(path).toLowerCase()];

class UnsupportedCastFileException implements Exception {}

/// Serves one file over HTTP at a path with a random token. All other paths return 404.
class CastFileServer {
  final _logger = Logger("CastFileServer");
  final _random = Random.secure();
  HttpServer? _server;
  ({File file, String path, String mimeType})? _current;

  Future<void> start(InternetAddress address) async {
    await stop();
    final server = await HttpServer.bind(address, 0);
    _server = server;
    server.listen((request) => unawaited(_handle(request)));
  }

  /// Serves [file] in place of the previous file and returns its URL.
  String serve(File file, String mimeType) {
    final server = _server;
    if (server == null) {
      throw StateError("Server not started");
    }
    final token = List.generate(
      24,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, "0"),
    ).join();
    final path = "/$token";
    _current = (file: file, path: path, mimeType: mimeType);
    final address = server.address;
    final host = address.type == InternetAddressType.IPv6
        ? "[${address.address}]"
        : address.address;
    return "http://$host:${server.port}$path";
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    _current = null;
    await server?.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      final current = _current;
      if (current == null ||
          request.uri.path != current.path ||
          (request.method != "GET" && request.method != "HEAD")) {
        response.statusCode = HttpStatus.notFound;
      } else {
        await _sendFile(request, current.file, current.mimeType);
      }
      await response.close();
    } catch (e) {
      _logger.info("Cast request failed", e);
    }
  }

  // The TV reads videos in byte ranges, for example to find the index at the end of an MP4.
  Future<void> _sendFile(
    HttpRequest request,
    File file,
    String mimeType,
  ) async {
    final response = request.response;
    final length = await file.length();
    final ({int start, int end})? range;
    try {
      range = parseByteRange(
        request.headers.value(HttpHeaders.rangeHeader),
        length,
      );
    } on FormatException {
      response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      response.headers.set(HttpHeaders.contentRangeHeader, "bytes */$length");
      return;
    }
    response.headers.contentType = ContentType.parse(mimeType);
    response.headers.set(HttpHeaders.acceptRangesHeader, "bytes");
    final start = range?.start ?? 0;
    final end = range?.end ?? length - 1;
    if (range != null) {
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        "bytes $start-$end/$length",
      );
    }
    response.contentLength = end - start + 1;
    if (request.method == "GET") {
      await response.addStream(file.openRead(start, end + 1));
    }
  }
}

/// Shows the current viewer photo or video on a TV with the Default Media Receiver.
/// The file goes from the phone to the TV in the local network only.
class LocalCastService {
  LocalCastService._() {
    _cast.deviceName.addListener(_onDeviceNameChanged);
  }

  static final instance = LocalCastService._();

  final _logger = Logger("LocalCastService");
  final _cast = MediaCastService();
  final _server = CastFileServer();
  final _shownTag = ValueNotifier<String?>(null);
  int _showRequest = 0;
  File? _iosOriginFile;

  bool get isSupported => _cast.isSupported;

  /// The name of the TV while casting, otherwise null.
  ValueListenable<String?> get deviceName => _cast.deviceName;

  bool get isCasting => _cast.deviceName.value != null;

  /// The tag of the file that the TV shows, or null.
  ValueListenable<String?> get shownTag => _shownTag;

  void play() {
    _logger.info("Play on the TV");
    _cast.play();
  }

  void pause() {
    _logger.info("Pause on the TV");
    _cast.pause();
  }

  void seek(Duration position) {
    _logger.info("Seek on the TV to $position");
    _cast.seek(position);
  }

  Stream<String> get loadErrors => _cast.loadErrors;

  Stream<List<(String, Object)>> watchDevices() => _cast.watchDevices();

  Future<void> start(Object device) async {
    await _cast.connect(device);
    try {
      await _server.start(await _cast.findLocalAddress());
    } catch (_) {
      await _cast.stop();
      rethrow;
    }
    if (!isCasting) {
      await _server.stop();
    }
  }

  Future<void> stop() => _cast.stop();

  /// Throws [UnsupportedCastFileException] for files that the TV cannot show yet.
  Future<void> show(EnteFile file) async {
    if (!isCasting || file.tag == _shownTag.value) {
      return;
    }
    final request = ++_showRequest;
    final source = await getFile(file, isOrigin: true);
    final isTemporaryCopy = Platform.isIOS && !file.isRemoteOnlyFile;
    if (request != _showRequest || !isCasting) {
      if (isTemporaryCopy) _delete(source);
      return;
    }
    if (source == null) {
      throw StateError("No file for ${file.tag}");
    }
    final mimeType = castMimeType(source.path);
    if (mimeType == null) {
      if (isTemporaryCopy) _delete(source);
      throw UnsupportedCastFileException();
    }
    _cast.load(_server.serve(source, mimeType), mimeType);
    _shownTag.value = file.tag;
    _logger.info("Cast ${file.tag} as $mimeType");
    _replaceIosOriginFile(isTemporaryCopy ? source : null);
  }

  void _onDeviceNameChanged() {
    if (isCasting) {
      return;
    }
    _shownTag.value = null;
    _showRequest++;
    unawaited(_server.stop());
    _replaceIosOriginFile(null);
  }

  // getFile(isOrigin: true) makes a temporary copy on iOS that the caller must delete.
  void _replaceIosOriginFile(File? file) {
    final previous = _iosOriginFile;
    _iosOriginFile = file;
    if (previous != null && previous.path != file?.path) {
      _delete(previous);
    }
  }

  void _delete(File? file) {
    if (file == null) return;
    unawaited(
      file.delete().then<void>(
        (_) {},
        onError: (Object e) => _logger.info("Failed to delete cast copy", e),
      ),
    );
  }
}
