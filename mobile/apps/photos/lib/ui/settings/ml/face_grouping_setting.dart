import "package:ente_components/ente_components.dart";
import "package:ente_components/hugeicons.dart";
import "package:logging/logging.dart";
import "package:material_ui/material_ui.dart";
import "package:photos/service_locator.dart";
import "package:photos/services/machine_learning/face_ml/person/person_service.dart";
import "package:photos/services/machine_learning/ml_service.dart";
import "package:photos/ui/notification/toast.dart";

class FaceGroupingSetting extends StatelessWidget {
  static final _logger = Logger("FaceGroupingSetting");

  const FaceGroupingSetting({super.key});

  Future<void> _toggle(BuildContext context) async {
    final enable = !flagService.clusteringV2;
    await flagService.setClusteringV2(enable);
    if (!enable) return;
    var regrouped = false;
    try {
      regrouped = await MLService.instance.regroupFacesNow();
      if (regrouped) await PersonService.instance.sync();
    } catch (e, s) {
      _logger.severe("Failed to regroup faces", e, s);
    }
    if (!context.mounted) return;
    showShortToast(
      context,
      regrouped ? "Faces regrouped" : "Faces will be regrouped later",
    );
  }

  @override
  Widget build(BuildContext context) {
    return MenuComponent(
      title: "New face grouping",
      subtitle: "Regroups unnamed faces and adds clear matches to persons",
      leading: const HugeIcon(
        icon: HugeIcons.strokeRoundedUserMultiple,
        size: IconSizes.small,
      ),
      trailing: ToggleSwitchComponent.async(
        value: () => flagService.clusteringV2,
        onChanged: () => _toggle(context),
      ),
    );
  }
}
