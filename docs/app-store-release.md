# App Store release

The steps before a new version is submitted, on top of
[`ui-quality.md`](ui-quality.md).

## Build

- [ ] Version and build number raised in all targets
- [ ] Built with an Xcode whose SDK knows every device the app is laid out for.
  The iPhone Duo needs the iOS 27.1 SDK; with an older one the layout for the
  half-open device is left out. Look at the Xcode version in the log of the
  *App Store* workflow; if it is older, archive on the Mac.
- [ ] Unit tests pass, and the CI is green
- [ ] Started once from TestFlight on a real iPhone and watch: a rest runs to
  its end with the phone locked

## Screenshots

At least one per required size, in English and German, from the build that is
submitted. Sizes come from
[Apple's list](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/),
which changes; read it before every release.

| Device | Pixels, upright | Needed |
|---|---|---|
| iPhone Duo, outer display | 1398 × 2034 | From April 2027 for apps built with the iOS 27.1 SDK |
| iPhone Duo, inner display | 2007 × 2853 | As above |
| iPad 13" | 2064 × 2752 | Always, since the app runs on iPad |
| Apple Watch Ultra | 422 × 514 | Always, with the watch app |

- [ ] They show what the app looks like now: every screenshot of a screen that
  changed is taken again
- [ ] Status bar at 9:41 with full battery, sample data only

## App Store Connect

- [ ] *What's New* in both languages
- [ ] Description, keywords and support page still true
- [ ] Age rating: no new question is open
- [ ] App Privacy still matches what the app stores and sends
- [ ] Notes for the reviewer: how to reach what is new without the hardware
