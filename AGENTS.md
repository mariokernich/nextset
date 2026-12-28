# AGENTS.md

Guidance for every coding agent working in this repository. `CLAUDE.md` only
imports this file, so change the rules here.

## Working together

- **Object when something speaks against a request**: common practice, security,
  the law or an earlier decision. Say it once, before the work, with the reason
  and a better way. Then the owner decides.
- **Report what happened.** What was not checked is named; a check that did not
  run never counts as passed.
- Code, comments, documents and commit messages are in English. Texts in the
  apps are in English and German.
- Branches are named `feat/…`, `fix/…` or `refac/…`. The author of every commit
  is the owner; no line names an assistant.
- This repository is public: no keys, no account data, no internal notes.

## Before a task is finished

- [`docs/ui-quality.md`](docs/ui-quality.md): the sizes, states and attacks
  every visible change is checked with, and the definition of done.
- [`docs/app-store-release.md`](docs/app-store-release.md): on top of it, before
  a build goes to the App Store.
- The skill `ui-review` (`.claude/skills/ui-review`) asks a second model to look
  at the screenshots.

## Things that are easy to get wrong

- The timer works with points in time (`endDate`, `endAt`), never with a
  counter that runs along.
- The CI may use an older Xcode than the one on the Mac. An API of a newer SDK
  needs `#if canImport(SwiftUI, _version: …)` around it besides
  `if #available`; `GeometryProxy.activeFold` shows how.
- `ios/`, `ios/NextSetWatch/` and `android/` keep the same behaviour. A change on
  one side is carried over, or the pull request says why not.
