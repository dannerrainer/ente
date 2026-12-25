import "package:material_ui/material_ui.dart";
import "package:photos/theme/ente_theme.dart";

/// Title that switches a gallery between DCIM and all photos.
class GalleryModeTitle extends StatelessWidget {
  final bool showAll;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const GalleryModeTitle({
    required this.showAll,
    required this.onChanged,
    this.enabled = true,
    super.key,
  });

  static String _label(bool showAll) => showAll ? "All" : "DCIM";

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<bool>(
      initialValue: showAll,
      enabled: enabled,
      onSelected: onChanged,
      position: PopupMenuPosition.under,
      itemBuilder: (_) => [
        for (final value in [false, true])
          PopupMenuItem(value: value, child: Text(_label(value))),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_label(showAll), style: getEnteTextTheme(context).largeBold),
          const Icon(Icons.arrow_drop_down),
        ],
      ),
    );
  }
}
