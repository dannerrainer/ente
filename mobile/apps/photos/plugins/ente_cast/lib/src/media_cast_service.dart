import "dart:async";
import "dart:developer" as dev;
import "dart:io";

import "package:ente_cast/src/cast/chromecast_channel.dart";
import "package:ente_cast/src/cast/chromecast_client.dart";
import "package:ente_cast/src/cast/chromecast_connection.dart";
import "package:ente_cast/src/cast/chromecast_device.dart";
import "package:ente_cast/src/cast/chromecast_device_watch.dart";
import "package:flutter/foundation.dart";

const mediaNamespace = "urn:x-cast:com.google.cast.media";

Map<String, dynamic> buildLoadRequest(String url, String contentType) => {
  "type": "LOAD",
  "autoplay": true,
  "media": {
    "contentId": url,
    "contentType": contentType,
    "streamType": contentType.startsWith("video/") ? "BUFFERED" : "NONE",
  },
};

/// Picks the address with the longest common prefix with [remote], which is
/// the address in the same network. Dart cannot read the local address of a
/// client socket.
InternetAddress? pickLocalAddress(
  InternetAddress remote,
  List<InternetAddress> candidates,
) {
  InternetAddress? best;
  var bestLength = -1;
  for (final candidate in candidates) {
    if (candidate.type != remote.type || candidate.isLoopback) {
      continue;
    }
    final length = _commonPrefixLength(candidate.rawAddress, remote.rawAddress);
    if (length > bestLength) {
      best = candidate;
      bestLength = length;
    }
  }
  return best;
}

/// The interface name of a link-local [remote], from the connect [addresses]
/// such as "fe80::1%wlan0". Dart drops it from the socket address.
String? linkLocalScope(InternetAddress remote, List<String> addresses) {
  if (!remote.isLinkLocal) return null;
  for (final address in addresses) {
    final separator = address.indexOf("%");
    if (separator < 0) continue;
    final host = InternetAddress.tryParse(address.substring(0, separator));
    if (host != null && listEquals(host.rawAddress, remote.rawAddress)) {
      return address.substring(separator + 1);
    }
  }
  return null;
}

int _commonPrefixLength(List<int> a, List<int> b) {
  var length = 0;
  for (var i = 0; i < a.length && i < b.length; i++) {
    final difference = a[i] ^ b[i];
    if (difference == 0) {
      length += 8;
      continue;
    }
    var mask = 0x80;
    while (difference & mask == 0) {
      length++;
      mask >>= 1;
    }
    break;
  }
  return length;
}

/// Shows files on Google's Default Media Receiver. The receiver loads each
/// file from a URL, so the caller must serve the file in the local network.
class MediaCastService {
  static const _appID = "CC1AD845";
  static const _launchTimeout = Duration(seconds: 20);
  static const _loadErrorTypes = {
    "LOAD_FAILED",
    "LOAD_CANCELLED",
    "INVALID_REQUEST",
  };

  final _client = ChromecastClient();
  final _deviceName = ValueNotifier<String?>(null);
  final _loadErrors = StreamController<String>.broadcast();
  ChromecastConnection? _connection;
  List<String> _connectedAddresses = const [];
  StreamSubscription<ChromecastMessage>? _messageSubscription;
  StreamSubscription<ChromecastConnectionState>? _stateSubscription;
  String? _receiverSessionID;
  String? _loadedUrl;
  int? _mediaSessionID;
  final _waitingMediaCommands = <Map<String, dynamic>>[];

  bool get isSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// The name of the TV while casting, otherwise null.
  ValueListenable<String?> get deviceName => _deviceName;

  /// The phone's address in the network of the TV, while casting.
  Future<InternetAddress> findLocalAddress() async {
    final connection = _connection;
    if (connection == null) {
      throw StateError("Not casting");
    }
    final remote = connection.remoteAddress;
    var interfaces = await NetworkInterface.list(includeLinkLocal: true);
    final scope = linkLocalScope(remote, _connectedAddresses);
    if (scope != null) {
      interfaces = interfaces.where((i) => i.name == scope).toList();
    }
    final local = pickLocalAddress(remote, [
      for (final interface in interfaces) ...interface.addresses,
    ]);
    if (local == null) {
      throw StateError("No local address for ${remote.address}");
    }
    if (local.type == InternetAddressType.IPv4) return local;
    // The TV cannot load files from a link-local URL.
    final interface = interfaces.firstWhere((i) => i.addresses.contains(local));
    return interface.addresses
            .where((a) => a.type == InternetAddressType.IPv4)
            .firstOrNull ??
        local;
  }

  /// The message type and reason each time the TV cannot show a file.
  Stream<String> get loadErrors => _loadErrors.stream;

  /// Emits the found TVs each time the list changes, and closes when the
  /// search ends.
  Stream<List<(String, Object)>> watchDevices() {
    if (!isSupported) {
      return Stream.value(const []);
    }
    return watchChromecastDevices(
      timeout: const Duration(seconds: 10),
    ).map((devices) => [for (final device in devices) (device.name, device)]);
  }

  Future<void> connect(Object device) async {
    if (device is! ChromecastDevice) {
      throw ArgumentError.value(device, "device");
    }
    await stop();

    final reachableDevice = await withReachableAddressFirst(device);
    final connection = await _client.connect(reachableDevice);
    _connection = connection;
    _connectedAddresses = reachableDevice.addresses;
    _messageSubscription = connection.messages.listen(
      _handleMessage,
      onError: (Object error, StackTrace stackTrace) {
        dev.log(
          "Media cast connection failed",
          name: "MediaCastService",
          error: error,
          stackTrace: stackTrace,
        );
        unawaited(_close(connection));
      },
    );
    _stateSubscription = connection.states.listen((state) {
      if (state == ChromecastConnectionState.closed) {
        unawaited(_close(connection));
      }
    });

    try {
      final connected = connection.states.firstWhere(
        (state) => state == ChromecastConnectionState.connected,
      );
      connection.launch(_appID);
      await connected.timeout(_launchTimeout);
    } catch (_) {
      await _close(connection);
      rethrow;
    }
    _deviceName.value = device.name;
  }

  void load(String url, String contentType) {
    final connection = _connection;
    if (connection == null || _deviceName.value == null) {
      throw StateError("Not casting");
    }
    _loadedUrl = url;
    _mediaSessionID = null;
    _waitingMediaCommands.clear();
    connection.send(mediaNamespace, buildLoadRequest(url, contentType));
  }

  void play() => _sendMediaCommand({"type": "PLAY"});

  void pause() => _sendMediaCommand({"type": "PAUSE"});

  void seek(Duration position) => _sendMediaCommand({
    "type": "SEEK",
    "currentTime": position.inMilliseconds / 1000,
  });

  // The TV reports the media session ID shortly after the load.
  void _sendMediaCommand(Map<String, dynamic> command) {
    final connection = _connection;
    final mediaSessionID = _mediaSessionID;
    if (connection == null) return;
    if (mediaSessionID == null) {
      _waitingMediaCommands.add(command);
      return;
    }
    connection.send(mediaNamespace, {
      ...command,
      "mediaSessionId": mediaSessionID,
    });
  }

  Future<void> stop() async {
    final connection = _connection;
    if (connection == null) {
      return;
    }
    try {
      final receiverSessionID = _receiverSessionID;
      if (receiverSessionID != null) {
        connection.sendToPlatformReceiver(
          ChromecastConnection.receiverNamespace,
          {"type": "STOP", "sessionId": receiverSessionID},
        );
        await connection.flush();
      }
    } catch (error, stackTrace) {
      dev.log(
        "Failed to stop the receiver",
        name: "MediaCastService",
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      await _close(connection);
    }
  }

  void _handleMessage(ChromecastMessage message) {
    final type = message.payload["type"];
    if (message.namespace == ChromecastConnection.receiverNamespace &&
        type == "RECEIVER_STATUS") {
      _receiverSessionID =
          _findReceiverSessionID(message.payload) ?? _receiverSessionID;
    } else if (message.namespace == mediaNamespace && type == "MEDIA_STATUS") {
      _onMediaStatus(message.payload);
    } else if (message.namespace == mediaNamespace &&
        _loadErrorTypes.contains(type)) {
      final reason = message.payload["reason"];
      final error = reason == null ? "$type" : "$type ($reason)";
      dev.log("The TV cannot show the file: $error", name: "MediaCastService");
      _loadErrors.add(error);
    }
  }

  void _onMediaStatus(Map<String, dynamic> payload) {
    final statuses = payload["status"];
    if (statuses is! List) return;
    for (final status in statuses) {
      if (status is! Map) continue;
      final media = status["media"];
      final id = status["mediaSessionId"];
      if (id is int && media is Map && media["contentId"] == _loadedUrl) {
        _mediaSessionID = id;
      }
    }
    if (_mediaSessionID == null) return;
    final waiting = [..._waitingMediaCommands];
    _waitingMediaCommands.clear();
    waiting.forEach(_sendMediaCommand);
  }

  String? _findReceiverSessionID(Map<String, dynamic> payload) {
    final status = payload["status"];
    final applications = status is Map ? status["applications"] : null;
    if (applications is! List) {
      return null;
    }
    for (final application in applications) {
      if (application is Map &&
          application["appId"] == _appID &&
          application["sessionId"] is String) {
        return application["sessionId"] as String;
      }
    }
    return null;
  }

  Future<void> _close(ChromecastConnection connection) async {
    if (!identical(_connection, connection)) {
      return;
    }
    _connection = null;
    _receiverSessionID = null;
    _deviceName.value = null;
    _loadedUrl = null;
    _mediaSessionID = null;
    _waitingMediaCommands.clear();
    await _messageSubscription?.cancel();
    await _stateSubscription?.cancel();
    _messageSubscription = null;
    _stateSubscription = null;
    await _client.disconnect(connection);
  }
}
