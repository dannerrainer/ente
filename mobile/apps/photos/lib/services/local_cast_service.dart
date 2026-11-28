import "dart:async";
import "dart:io";
import "dart:math";

import "package:ente_cast/ente_cast.dart";
import "package:flutter/foundation.dart";
import "package:logging/logging.dart";
import "package:path/path.dart" as p;
import "package:photos/models/file/file.dart";
import "package:photos/models/file/file_type.dart";
import "package:photos/module/download/file.dart";

const _mimeTypes = {
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".png": "image/png",
  ".webp": "image/webp",
  ".gif": "image/gif",
};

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
        response.headers.contentType = ContentType.parse(current.mimeType);
        response.contentLength = await current.file.length();
        if (request.method == "GET") {
          await response.addStream(current.file.openRead());
        }
      }
      await response.close();
    } catch (e) {
      _logger.info("Cast request failed", e);
    }
  }
}

/// Shows the current viewer photo on a TV with the Default Media Receiver.
/// The photo goes from the phone to the TV in the local network only.
class LocalCastService {
  LocalCastService._() {
    _cast.deviceName.addListener(_onDeviceNameChanged);
  }

  static final instance = LocalCastService._();

  final _logger = Logger("LocalCastService");
  final _cast = MediaCastService();
  final _server = CastFileServer();
  String? _shownTag;
  int _showRequest = 0;
  File? _iosOriginFile;

  bool get isSupported => _cast.isSupported;

  /// The name of the TV while casting, otherwise null.
  ValueListenable<String?> get deviceName => _cast.deviceName;

  bool get isCasting => _cast.deviceName.value != null;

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
    if (!isCasting || file.tag == _shownTag) {
      return;
    }
    final request = ++_showRequest;
    if (file.fileType == FileType.video) {
      throw UnsupportedCastFileException();
    }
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
    _shownTag = file.tag;
    _logger.info("Cast ${file.tag} as $mimeType");
    _replaceIosOriginFile(isTemporaryCopy ? source : null);
  }

  void _onDeviceNameChanged() {
    if (isCasting) {
      return;
    }
    _shownTag = null;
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
