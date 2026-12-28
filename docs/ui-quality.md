# UI and quality checks

What every change to NextSet goes through before it is reported finished. It
holds for the iPhone and iPad app, the watch app, the widgets, and the Android
and Wear OS apps.

## Before the first line of code

- **Search first, then build.** Reuse the view, helper or token that exists
  (`Theme`, `TimerDial`, `ControlBar`, `DurationFormat`, `HomeLayout`); never
  build a second variant.
- **One job per file.** New logic gets its own file instead of growing a large
  one. What can be computed (a layout decision, a size, a format) is a plain
  type or function with a unit test, not code inside a view.
- **A test has to be able to fail.** Break the code once, see the test turn
  red, put it back. Import constants (`TimerLibrary.maxPresets`) instead of
  copying their values.
- **Both platforms.** A change of behaviour on iOS is carried over to Android
  and Wear OS, or the pull request says why not.
- **Both languages.** Every visible text has an English and a German entry in
  the same change.

## Sizes

Check the surface that changed, and every other one that uses the same view.

| Surface | Sizes |
|---|---|
| **iPhone** | The smallest and the largest (375 and 440 points wide), upright and on its side |
| **iPhone Duo** | Closed, open, open and turned, and half open both ways: fold upright (a book) and fold level (standing on a table) |
| **iPad** | The smallest and the largest, both ways, and a window narrower than 600 points |
| **Apple Watch** | 40 mm and 49 mm, wrist up and Always On |
| **Live Activity** | Lock Screen, compact and expanded Dynamic Island |
| **Android** | A small and a large phone, a tablet, both ways; round watches of 192 and 227 dp |

Each one in light and dark, in English and German, with the standard and the
largest accessibility text size. For NextSet that also means every state of
the timer: ready, running, paused, the last seconds and *GO!*.

## What has to hold

- **Balance.** A screen fills its height on purpose: the dial takes the room
  the timers leave. No large empty area at the foot of a big phone, and no
  scrolling on a phone where everything could fit.
- **The fold stays free.** On a half-open iPhone Duo no button and no figure
  lies across the fold. The layout asks for the reserved region
  (`GeometryProxy.activeFold`), never for the angle of the hinge or the name
  of the device.
- **Alignment.** What reads as a column shares one edge, what reads as a row
  one centre line; repeated gaps are equal. A sign or figure alone in a button
  sits in its middle.
- **Touch.** Everything that is tapped is at least 44 × 44 points (48 dp on
  Android), and controls do not move while a rest runs.
- **Numbers are never cut.** A name gives way with an ellipsis; a time does
  not.
- **The leave-out test.** For every element, ask what a person could no longer
  do or know without it. If the answer is nothing, it goes.
- **Movement** of our own is short, and stops with Reduce Motion.
- **Accessibility.** Every control has a label, colour is never the only sign,
  Reduce Transparency and Increase Contrast stay readable, and VoiceOver
  announces the end of a rest.

## Try to break it

| Attack | Values |
|---|---|
| Long names | A timer called `Rumänisches Kreuzheben mit Kurzhanteln`, 80 × `W`, `🏋🏽‍♀️ Kniebeugen` |
| Limits | The shortest and the longest rest, `±15` at both ends |
| Nothing and many | No further timers, one quick timer, all 12 further timers |
| Doubles | Two timers with the same time and no name |
| Interruptions | Lock the phone, a call, no Bluetooth, the watch out of reach, the clock set to another time zone, a fold or a turn while a rest runs |

## Walk through the flow

A changed flow is walked through as somebody new to it, left halfway and
picked up again, and used with one hand between two sets: start a rest, switch
to another timer, undo, pause, let it run out, repeat.

## A second pair of eyes

After a visible change, another model than the one that built it looks at the
screenshots. It searches for layout faults, compares with this page and may
bring its own ideas for the design.

- Only sample data in the pictures (`-demo running` and so on).
- The builder checks every finding against the picture and the code, fixes what
  is right and says why the rest stays. Ideas that change what the app does are
  put to the owner first.
- A review that did not run is reported as not run, never as passed.

## Definition of done

- [ ] Builds with the current Xcode **and** the one the CI uses
- [ ] Unit tests pass, with a new one for what can be computed
- [ ] The sizes, states, languages and modes above are checked
- [ ] The attacks above are tried on what changed
- [ ] The second pair of eyes has looked, and its findings are answered
- [ ] Texts in English and German; README, website and store texts still true
- [ ] What was not checked is said openly

Before a release, [`app-store-release.md`](app-store-release.md) comes on top.
