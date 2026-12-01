import "dart:async";

import "package:ente_components/ente_components.dart";
import "package:ente_components/hugeicons.dart";
import "package:ente_strings/ente_strings.dart";
import "package:ente_ui/components/loading_widget.dart";
import "package:logging/logging.dart";
import "package:material_ui/material_ui.dart";
import "package:photos/models/file/extensions/file_props.dart";
import "package:photos/models/file/file.dart";
import "package:photos/service_locator.dart";
import "package:photos/services/local_cast_service.dart";
import "package:photos/states/detail_page_state.dart";
import "package:photos/theme/ente_theme.dart";
import "package:photos/ui/notification/toast.dart";
import "package:photos/utils/dialog_util.dart";

bool showCastButton(EnteFile file) =>
    isLocalGalleryMode &&
    LocalCastService.instance.isSupported &&
    !file.isTrash &&
    !file.isDeviceTrash;

/// Casts the viewer photo or video to a TV. While casting, each new [file] goes to the TV.
class CastButton extends StatefulWidget {
  final EnteFile file;

  const CastButton(this.file, {super.key});

  @override
  State<CastButton> createState() => _CastButtonState();
}

class _CastButtonState extends State<CastButton> {
  final _logger = Logger("CastButton");
  final _service = LocalCastService.instance;
  late final StreamSubscription<String> _loadErrorSubscription;
  ValueNotifier<ZoomTransform>? _zoomNotifier;
  Timer? _zoomTimer;

  @override
  void initState() {
    super.initState();
    _loadErrorSubscription = _service.loadErrors.listen((error) {
      _logger.warning("The TV cannot show ${_service.shownTag.value}: $error");
      if (mounted) showShortToast(context, "The TV cannot show this file");
    });
    unawaited(_show());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final notifier = InheritedDetailPageState.maybeOf(
      context,
    )?.zoomTransformNotifier;
    if (!identical(notifier, _zoomNotifier)) {
      _zoomNotifier?.removeListener(_onZoomChanged);
      _zoomNotifier = notifier?..addListener(_onZoomChanged);
    }
  }

  // The TV loads a new image for each zoom, so wait until the gesture rests.
  void _onZoomChanged() {
    _zoomTimer?.cancel();
    if (_service.isCasting) {
      _zoomTimer = Timer(
        const Duration(milliseconds: 300),
        () => unawaited(_show()),
      );
    }
  }

  @override
  void didUpdateWidget(CastButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.file, widget.file)) {
      unawaited(_show());
    }
  }

  @override
  void dispose() {
    _zoomTimer?.cancel();
    _zoomNotifier?.removeListener(_onZoomChanged);
    _loadErrorSubscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: _service.deviceName,
      builder: (context, deviceName, _) => IconButton(
        icon: Icon(
          deviceName == null ? Icons.cast : Icons.cast_connected,
          color: Colors.white,
        ),
        tooltip: deviceName == null ? "Cast" : "Casting to $deviceName",
        onPressed: deviceName == null
            ? _onTapConnect
            : () => _onTapStop(deviceName),
      ),
    );
  }

  CastZoom? _zoom() {
    final transform = _zoomNotifier?.value;
    if (transform == null || transform == ZoomTransform.identity || !mounted) {
      return null;
    }
    return (
      viewport: MediaQuery.sizeOf(context),
      scale: transform.scale,
      offset: transform.offset,
    );
  }

  Future<void> _show() async {
    if (!_service.isCasting) return;
    try {
      await _service.show(widget.file, zoom: _zoom());
    } on UnsupportedCastFileException {
      if (mounted) {
        showShortToast(context, "This file cannot be shown on the TV yet");
      }
    } catch (e, s) {
      _logger.warning("Failed to cast file", e, s);
      if (mounted) showShortToast(context, context.strings.somethingWentWrong);
    }
  }

  Future<void> _onTapConnect() async {
    await showBottomSheetComponent<void>(
      context: context,
      builder: (_) => const _CastDeviceSheet(),
    );
    await _show();
  }

  Future<void> _onTapStop(String deviceName) async {
    final l10n = context.strings;
    await showBottomSheetComponent<void>(
      context: context,
      builder: (sheetContext) => BottomSheetComponent(
        title: "Casting to $deviceName",
        actions: [
          ButtonComponent(
            label: l10n.stopCastingTitle,
            variant: ButtonComponentVariant.critical,
            onTap: () async {
              Navigator.of(sheetContext).pop();
              await _service.stop();
            },
          ),
        ],
      ),
    );
  }
}

class _CastDeviceSheet extends StatefulWidget {
  const _CastDeviceSheet();

  @override
  State<_CastDeviceSheet> createState() => _CastDeviceSheetState();
}

class _CastDeviceSheetState extends State<_CastDeviceSheet> {
  final _logger = Logger("CastDeviceSheet");
  final _service = LocalCastService.instance;
  late final Stream<List<(String, Object)>> _devices;
  Object? _connectingDevice;

  @override
  void initState() {
    super.initState();
    _devices = _service.watchDevices();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.strings;
    final textStyles = getEnteTextTheme(context);
    return BottomSheetComponent(
      isScrollable: true,
      initialChildSize: 0.35,
      snapSizes: const [0.35, 1.0],
      snap: true,
      title: l10n.connectToDevice,
      actions: [
        StreamBuilder<List<(String, Object)>>(
          stream: _devices,
          builder: (_, snapshot) {
            if (snapshot.hasError) {
              _logger.warning("Failed to find TVs", snapshot.error);
              return Text(
                l10n.somethingWentWrongPleaseTryAgain,
                style: textStyles.smallMuted,
              );
            }
            final devices = snapshot.data ?? const [];
            final isSearching =
                snapshot.connectionState != ConnectionState.done;
            if (devices.isEmpty && !isSearching) {
              return Text(l10n.noDeviceFound, style: textStyles.smallMuted);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (name, device) in devices)
                  MenuComponent(
                    title: name,
                    isDisabled: _connectingDevice != null,
                    leading: const HugeIcon(
                      icon: HugeIcons.strokeRoundedTvSmart,
                    ),
                    trailing: _connectingDevice == device
                        ? const EnteLoadingWidget(size: 16)
                        : null,
                    onTap: () async => _connect(device),
                  ),
                if (isSearching) const EnteLoadingWidget(padding: 16),
              ],
            );
          },
        ),
      ],
    );
  }

  Future<void> _connect(Object device) async {
    setState(() => _connectingDevice = device);
    try {
      await _service.start(device);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e, s) {
      _logger.warning("Failed to connect to the TV", e, s);
      if (!mounted) return;
      setState(() => _connectingDevice = null);
      await showGenericErrorDialog(context: context, error: e);
    }
  }
}
