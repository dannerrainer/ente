# Cast photos to a Google TV in local gallery mode

## Intent

Show the current photo from the viewer on a Google TV at full quality, without screen mirroring. It must work without an Ente account and without a cloud.

## Goals and non-goals

- Goal: a cast button in the viewer app bar, next to the favourite heart. When you swipe, the TV shows the next photo.
- Non-goal for now: HEIC conversion, video transcoding, downscaling, playback controls, slideshows, cast from the gallery grid.
- Anti-goal: photos must not leave the local network.

## Approaches

- **Chosen: Default Media Receiver plus a web server on the phone.** The phone serves the current file over HTTP. The phone tells Google's Default Media Receiver (`CC1AD845`) on the TV to load that URL.
- Ente receiver (`F5BCEC64`): rejected. It gets photos from the Ente server and needs an account.
- Own receiver app: rejected. It needs a Google Cast developer account and web hosting.

## Design

- **Plugin** (`plugins/ente_cast`): add a new file with a `MediaCastService`. It reuses `ChromecastDiscovery`, `ChromecastClient` and `ChromecastConnection`. It launches `CC1AD845`, waits for the transport, and sends `LOAD` messages on `urn:x-cast:com.google.cast.media` (`contentId` = URL, `contentType` = MIME type, `streamType` = `NONE`). Export it in `ente_cast.dart`.
- **Web server** (new service in `lib/services/`): `dart:io` `HttpServer` on a random port, the same method as `progressive_video_stream.dart`. It serves only the current file at a path with a random token. All other paths return 404. The URL uses the phone's local address of the TCP connection to the TV. The server stops when casting stops.
- **File source**: `getFile(file, isOrigin: true)`. JPEG, PNG, WEBP and GIF go to the TV without a change. MIME type comes from the file extension.
- **Button** (new widget in `lib/ui/viewer/file/`): added to `FileAppBar` before the favourite heart with a small hook. Tap when not casting: a sheet searches for devices and lists them. Tap when casting: a sheet with "Stop casting". The icon is filled while casting.
- **Swipe**: when the viewer file changes and casting is active, the button sends the new photo.
- **Zoom** (Android): 300 ms after the viewer zoom rests, the phone crops the visible part of the photo with `BitmapRegionDecoder` to a JPEG of at most 1920x1080 and sends it. The TV shows images at 1080p at most. At zoom 1x the TV gets the original again. A custom receiver with live zoom is possible, but needs a Cast developer account and a fixed receiver URL.
- **Videos**: MP4, MOV and WEBM go to the TV without a change, as `BUFFERED` streams. The server answers `Range` requests. MOV goes as `video/mp4`, because the TV rejects `video/quicktime`. The TV plays the video, and the TV remote controls it. The phone player plays along without sound, and its play, pause and seek go to the TV. Swiping the viewer away keeps the TV playing.
- **HEIC and other formats**: a short message "This file cannot be shown on the TV yet". A live photo sends its still image.
- **Leaving the viewer**: the TV keeps the last photo. Casting stays active until you tap "Stop casting".

## Test on the TV

Cast one 12 MP and one 50 MP photo. If the 50 MP photo fails, add downscaling for very large photos only.

## Left to the builder

Device sheet layout, error messages for connection failures, and the tests (few, for example the `LOAD` payload and the token check).
