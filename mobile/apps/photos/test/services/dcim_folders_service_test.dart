import "package:flutter_test/flutter_test.dart";
import "package:photos/services/dcim_folders_service.dart";

void main() {
  test("every folder inside DCIM is a DCIM album", () {
    expect(dcimAlbumName("DCIM/Camera/"), "Camera");
    expect(dcimAlbumName("dcim/Holiday 2026"), "Holiday 2026");
    expect(dcimAlbumName("DCIM/Trips/Rome/"), "Trips/Rome");
    expect(dcimAlbumName("DCIM/"), isNull);
    expect(dcimAlbumName("Pictures/DCIM/Camera/"), isNull);
    expect(dcimAlbumName("WhatsApp/Media/"), isNull);
  });
}
