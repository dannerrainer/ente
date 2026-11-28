import "package:ente_pure_utils/ente_pure_utils.dart";
import "package:intl/intl.dart";
import "package:material_ui/material_ui.dart";
import "package:photos/core/event_bus.dart";
import "package:photos/events/pause_video_event.dart";
import "package:photos/models/file/file.dart";
import "package:photos/ui/viewer/gallery/jump_to_date_gallery.dart";

const _shadows = [Shadow(color: Colors.black54, blurRadius: 6)];

class FileDateTitle extends StatelessWidget {
  final EnteFile file;

  const FileDateTitle({required this.file, super.key});

  @override
  Widget build(BuildContext context) {
    final creationTime = file.creationTime;
    if (creationTime == null || creationTime <= 0) {
      return const SizedBox.shrink();
    }
    final date = DateTime.fromMicrosecondsSinceEpoch(creationTime);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final dateFormat = date.year == DateTime.now().year
        ? DateFormat.MMMd(locale)
        : DateFormat.yMMMd(locale);
    final timeFormat = MediaQuery.of(context).alwaysUse24HourFormat
        ? DateFormat.Hm(locale)
        : DateFormat.jm(locale);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () {
        Bus.instance.fire(PauseVideoEvent());
        routeToPage(context, JumpToDateGallery(fileToJumpTo: file));
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  dateFormat.format(date),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    shadows: _shadows,
                  ),
                ),
                const Icon(
                  Icons.chevron_right,
                  color: Colors.white,
                  size: 18,
                  shadows: _shadows,
                ),
              ],
            ),
            Text(
              timeFormat.format(date),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                shadows: _shadows,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
