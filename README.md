# SkyTag for iOS

Point your iPhone at the sky and SkyTag labels the aircraft in the camera view: callsign, altitude,
distance, and where flights with FAA route data are heading in the next five minutes. This is the
iOS port of [SkyTag for Android](https://github.com/bradploeger/skytag-app-android), with the same
features, the same privacy rules and the same data source, the
[MSCLO, the Arkturis aircraft position forecaster](https://github.com/bradploeger/aircraft-position-forecaster).

Swift and SwiftUI, iOS 17+, iPhone, portrait. No third-party code.

## Build and run

You need a Mac with Xcode 15 or later, and [XcodeGen](https://github.com/yonaskolb/XcodeGen), which
generates the Xcode project from `project.yml` (the `.xcodeproj` isn't kept in git):

```sh
brew install xcodegen
git clone https://github.com/bradploeger/skytag-app-ios && cd skytag-app-ios
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig   # then put the shared TOTP secret in it
xcodegen
open SkyTag.xcodeproj
```

In Xcode, pick your team under **Signing & Capabilities**, plug in an iPhone and press Run. The
simulator builds and runs the unit tests (⌘U), but it has no camera or compass, so try the app itself
on a phone.

**The request secret.** `Config/Secrets.xcconfig` holds the same hex secret as the Android app's
`skytag.authSecret` and the server's `SKYTAG_AUTH_SECRETS`. It is git-ignored; never commit it.
Debug builds work without it (requests just carry no `X-SkyTag-Auth` header, so they don't steer the
forecaster's polling). Release builds stop with an error if it's missing.

## How it works

| | Android | iOS |
|---|---|---|
| Orientation | Rotation-vector sensor + declination | Core Motion attitude, true-north reference frame (iOS applies declination) |
| Location | LocationManager | Core Location; ellipsoid height from `ellipsoidalAltitude` |
| Camera | CameraX preview only | AVFoundation session with a preview layer only, no outputs |
| Field of view | Focal length and sensor size | `videoFieldOfView` of the active format (distortion-corrected when that's on) |
| Settings | DataStore, no backup | One JSON file in Application Support, excluded from backup |
| Networking | HttpURLConnection | Ephemeral URLSession: no cache, no cookies, no redirects |

The overlay is a SwiftUI `Canvas` redrawn every frame. Each frame, `SkyEngine` reads the attitude,
projects every aircraft (positions on forecast paths, or the last report for observed aircraft) and the
sun and moon through a pinhole model matched to the camera preview, and the overlay and the Vector Scope
both draw from that one result. The geometry, astronomy, parser, TOTP and settings code
are line-for-line ports of the tested Android code, with the same unit tests (`SkyTagTests`).

Core Motion's rotation matrix is documented as reference → device, but which way round it is matters
for every label on screen, so `OrientationTracker` checks it against measured gravity on the first
clear reading and uses whichever orientation matches.

**Skins and colours:** Vector Scope (default: a full-width, DRADIS-style 3D scope at the bottom with a
large forward 120° fan where aircraft stand on stalks over a tilted range plane, showing elevation as
well as azimuth and distance, square contacts that grow as traffic gets closer, a small elevation-free disc for the 240° behind you, an arch sweep scanning
the fan, and the feed status and traffic count as plain corner text; lock markers; see
`docs/scope-3d-preview.png`) and Minimal (brackets, data tags and a data bar), each in five colour
schemes. An earlier G1000 PFD skin with azimuth and elevation tapes was retired; a saved "pfd" opens as
the Vector Scope.

**Calibration:** Setup → SIGHT THE SUN OR MOON. The app works out where the sun or moon is (Meeus,
*Astronomical Algorithms*; about 0.01° for the sun and a few hundredths of a degree for the moon, with
parallax and refraction), draws it at true size and phase where the compass puts it, and you drag the
marker onto the real one. A second sighting in a target circle near the top or bottom edge sets the
scale. The camera exposure is turned down while sighting. The app offers a sighting when it opens with
the sun or moon up ("Ask me each time" turns that off), and can mark both in the main view so a drifted
compass is obvious. iOS also shows its own compass-calibration prompt when Core Motion asks for one. The Vector
Scope marks the sun and moon on its rim at their compass direction.

**Traffic filters:** Setup → HIDE TRAFFIC BELOW (off, 1°, 2°, 3°, 5° or 8°) leaves off aircraft lower
in the sky than the cutoff, such as approaches to a nearby airport hidden by buildings and trees. A
selected aircraft always shows, and the NRST list shows everything. Above about 60 kt GPS ground speed,
an aircraft within a quarter mile and 500 ft of you is taken to be the one you're riding in and left
off (`Core/TrafficFilter.swift`).

## Privacy design

Same rules as Android:

- The precise location stays in memory and is dropped when the app goes to the background. The only
  location that leaves the phone is a `CoarseCell`: the position snapped to a 0.1° grid and written
  with exactly one decimal place (`Core/CoarseLocation.swift`).
- One network call (`Data/AdsbClient.swift`): the cell, a fixed 45 NM radius, `path=1`, User-Agent
  `SkyTag/1`, a fixed `Accept-Language: en` (so the phone's languages aren't sent), and the shared
  TOTP header. No cookies, cache, identifiers or redirects.
- No analytics, ads, crash reporting or third-party SDKs. Nothing from the camera is recorded or
  analysed. The app writes one file: the settings.
- `PrivacyInfo.xcprivacy` declares no tracking, coarse location (not linked to the user) for app
  functionality, and the one required-reason API used (`systemUptime`, to time the compass advisory).

See [PRIVACY.md](PRIVACY.md) for the user-facing policy (draft).

## Before publishing on the App Store

- Fill in your team, and check the bundle ID (`com.arkturis.skytag`) in `project.yml`.
- App Store privacy label: "Data Not Linked to You → Coarse Location → App Functionality", matching
  the privacy manifest. Review it against how the server handles requests.
- `ITSAppUsesNonExemptEncryption` is `NO`: the app uses HTTPS and HMAC for authentication only.
- Add the privacy policy URL, screenshots and the "not for navigation" note to the listing.
- The FAA SWIM terms that apply to the server's flight-plan data apply here too: don't describe the
  data as FAA data.

## Not yet on iOS

- Landscape (the app is portrait-only for now).
- Building and testing here was done without Xcode; run the tests and try it on a phone before
  relying on it.

## Manifesto

I build every project by the principles in my personal manifesto on privacy, freedom, transparency and authenticity. SkyTag never saves or logs your personal data, device data or any location finer than a tenth of a degree, and SETUP → ABOUT links to the manifesto. Read the full text at [bradploeger.com/manifesto](https://bradploeger.com/manifesto/).
