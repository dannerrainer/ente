import "package:flutter_test/flutter_test.dart";
import "package:photos/utils/edited_copy_folder.dart";

void main() {
  test("uses the source folder only where Android allows the media type", () {
    String? video(String? p) => writableMediaFolder(p, isVideo: true);
    String? image(String? p) => writableMediaFolder(p, isVideo: false);

    expect(video("DCIM/Trips/Rome/"), "DCIM/Trips/Rome");
    expect(image("Pictures/Edits/"), "Pictures/Edits");
    expect(video("Movies/"), "Movies");
    expect(image("Movies/"), isNull);
    expect(video("Download/"), isNull);
    expect(video(""), isNull);
    expect(video(null), isNull);
  });
}
