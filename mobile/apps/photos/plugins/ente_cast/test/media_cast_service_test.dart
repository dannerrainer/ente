import "dart:io";

import "package:ente_cast/src/media_cast_service.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  test("builds a LOAD request for a still image", () {
    expect(buildLoadRequest("http://192.168.1.5:4000/abc.jpg", "image/jpeg"), {
      "type": "LOAD",
      "autoplay": true,
      "media": {
        "contentId": "http://192.168.1.5:4000/abc.jpg",
        "contentType": "image/jpeg",
        "streamType": "NONE",
      },
    });
    expect(
      buildLoadRequest("http://x/v", "video/mp4")["media"]["streamType"],
      "BUFFERED",
    );
  });

  test("picks the phone address in the network of the TV", () {
    final tv = InternetAddress("192.168.19.19");
    final candidates = [
      InternetAddress("10.0.0.5"),
      InternetAddress("192.168.19.121"),
      InternetAddress("192.168.200.7"),
    ];
    expect(pickLocalAddress(tv, candidates)?.address, "192.168.19.121");
  });

  test("reads the interface of a link-local TV address", () {
    final tv = InternetAddress("fe80::1733:8c3a:f2ec:8a7e");
    final addresses = ["192.168.19.139", "fe80::1733:8c3a:f2ec:8a7e%wlan0"];
    expect(linkLocalScope(tv, addresses), "wlan0");
    expect(linkLocalScope(InternetAddress("192.168.19.19"), addresses), isNull);
  });
}
