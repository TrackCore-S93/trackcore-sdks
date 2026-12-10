# Working in this repository

Every TrackCore client SDK, one folder each. `README.md` lists the packages
and how they are installed; each folder's own readme documents its API. This
file is what you need before changing something.

## Layout

| Folder | Package | Language |
|---|---|---|
| `typescript/` | `@trackcore/sdk` | TypeScript. The base every npm package builds on |
| `react-native/` | `@trackcore/react-native` | TypeScript. Depends on `typescript/` through a release tarball URL |
| `react-native-scanner/`, `react-native-capture/`, `react-native-health/` | add-ons | TypeScript. `react-native-health/` tests against `react-native/` through a release tarball URL |
| `flutter/` | `trackcore` | Dart |
| `flutter_scanner/`, `flutter_label/`, `flutter_health/` | add-ons | Dart |

Each folder is a complete package. There is no workspace at the root: run
commands inside the folder you are changing.

## Commands

```sh
# typescript, react-native, react-native-scanner, react-native-capture, react-native-health
npm ci && npm run typecheck && npm test

# flutter, flutter_scanner, flutter_label, flutter_health
flutter pub get && flutter analyze && flutter test
```

The `Checks` workflow runs exactly these for every folder on each push, and
also fails if the three copies of `identity-contract.json` differ.

## Releasing

A release is a tag, `<folder>-v<version>`, pushed after the version bump is
on `main`. The `release` workflow builds the tarball and publishes a GitHub
release. It covers the five npm packages; Flutter packages need no release.

1. Bump the version everywhere the package states it. For `typescript/` and
   `react-native/` that is `package.json` **and** the `VERSION` constant in
   the source (`typescript/src/client.ts`, `react-native/src/fetch.ts`). For
   Flutter, `pubspec.yaml` and `CHANGELOG.md`.
2. A change that spans both: release `typescript` first, then point
   `react-native/package.json` (and its lock file) at the new tarball URL and
   release `react-native`.
3. Update the install links in the root `README.md` to the new version.

## Rules

- **This repository is public.** No keys, tokens, customer names or internal
  addresses, in code, tests, fixtures or commit messages. GitHub's secret
  scanning rejects a push that contains anything key-shaped, including fake
  keys in tests: build such a fixture from two joined strings.
- **Never rewrite history or move a tag.** Published tarball URLs are pinned
  in customers' apps and in `react-native/package.json`.
- **The default API address is `https://api.trackcore.app`**
  (`DEFAULT_BASE_URL` in `typescript/src/client.ts`,
  `react-native/src/client.ts`, and the Flutter client). Change all three
  together, with their tests.
- **`identity-contract.json` has three copies** (root, `typescript/`,
  `react-native/`). Edit all three in one commit.
- **A secret key (`tc_sk_…`) must never work from a device.** The React
  Native SDK refuses one unconditionally; do not add a bypass.
- The SDKs follow the API, not the other way round. The contract is
  `contracts/openapi.yaml` in `TrackCore-S93/track-core`.
- Work on `main`. Keep this file and the readmes current in the same commit
  as the change they describe.

## Related

| What | Where |
|---|---|
| The API and its contract | `TrackCore-S93/track-core` (private) |
| API documentation | https://api.trackcore.app/developer/ |
| Product website | https://trackcore.app. It names these SDKs and shows the React Native quick start, so a renamed package or a changed quick start means a change there too |
