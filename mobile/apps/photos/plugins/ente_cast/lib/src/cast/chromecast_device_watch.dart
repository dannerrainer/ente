import "dart:async";
import "dart:io";

import "package:ente_cast/src/cast/chromecast_device.dart";
import "package:ente_cast/src/cast/chromecast_discovery.dart";
import "package:flutter/services.dart";

const _discoveryEvents = EventChannel("io.ente.cast/discovery_events");

/// Emits the found Cast devices each time the list changes, and closes after
/// [timeout]. On iOS, it emits one list when the search ends.
Stream<List<ChromecastDevice>> watchChromecastDevices({
  required Duration timeout,
}) {
  if (!Platform.isAndroid) {
    return Stream.fromFuture(
      const ChromecastDiscovery().search(timeout: timeout),
    );
  }
  late final StreamController<List<ChromecastDevice>> controller;
  StreamSubscription<Object?>? events;
  Timer? timer;
  controller = StreamController(
    onListen: () {
      events = _discoveryEvents.receiveBroadcastStream().listen(
        (event) => controller.add(_parseDevices(event)),
        onError: controller.addError,
      );
      timer = Timer(timeout, controller.close);
    },
    onCancel: () async {
      timer?.cancel();
      await events?.cancel();
    },
  );
  return controller.stream;
}

List<ChromecastDevice> _parseDevices(Object? event) {
  if (event is! List) return const [];
  return [
    for (final device in event.whereType<Map>())
      if (device case {
        "serviceName": final String serviceName,
        "name": final String name,
        "addresses": final List addresses,
        "port": final int port,
      })
        ChromecastDevice(
          serviceName: serviceName,
          name: name,
          addresses: addresses.whereType<String>(),
          port: port,
        ),
  ];
}

/// Puts the first address that accepts a connection first. A TV can announce
/// addresses that do not answer, and the connect tries them in order.
Future<ChromecastDevice> withReachableAddressFirst(
  ChromecastDevice device, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  if (device.addresses.length < 2) return device;
  final reachable = Completer<String?>();
  var waiting = device.addresses.length;
  for (final address in device.addresses) {
    Socket.connect(address, device.port, timeout: timeout)
        .then(
          (socket) {
            socket.destroy();
            if (!reachable.isCompleted) reachable.complete(address);
          },
          onError: (_) {
            waiting--;
            if (waiting == 0 && !reachable.isCompleted) {
              reachable.complete(null);
            }
          },
        )
        .ignore();
  }
  final address = await reachable.future;
  if (address == null) return device;
  return ChromecastDevice(
    serviceName: device.serviceName,
    name: device.name,
    addresses: [address, ...device.addresses.where((a) => a != address)],
    port: device.port,
  );
}
