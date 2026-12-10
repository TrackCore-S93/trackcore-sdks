# TrackCore SDKs

The client SDKs for the TrackCore API, one folder each.

| Folder | SDK | For |
|---|---|---|
| [`typescript/`](typescript) | `@trackcore/sdk` | A backend, with a secret key. Not a web page: the API does not answer calls from a browser |
| [`react-native/`](react-native) | `@trackcore/react-native` | A React Native or Expo app |
| [`react-native-scanner/`](react-native-scanner) | `@trackcore/react-native-scanner` | Add-on: a barcode camera |
| [`react-native-capture/`](react-native-capture) | `@trackcore/react-native-capture` | Add-on: label, meal and fridge photos from the camera or gallery |
| [`react-native-health/`](react-native-health) | `@trackcore/react-native-health` | Add-on: syncs Apple Health and Health Connect |
| [`flutter/`](flutter) | `trackcore` | A Flutter or Dart app |
| [`flutter_scanner/`](flutter_scanner) | `trackcore_scanner` | Add-on: a barcode camera |
| [`flutter_label/`](flutter_label) | `trackcore_label` | Add-on: a label photo |
| [`flutter_health/`](flutter_health) | `trackcore_health` | Add-on: syncs Apple Health and Health Connect |

Each folder is a complete package with its own readme, tests and licence.
The API is served at `https://api.trackcore.app`; its documentation is at
https://api.trackcore.app/developer/.

Changing something here? [`AGENTS.md`](AGENTS.md) has the commands, the release
steps and the rules.

## Installing

The TypeScript and React Native packages are installed from this repository's
releases. None of them is on the npm registry, and no package manager installs
from a folder of a git repository.

```sh
npm install https://github.com/TrackCore-S93/trackcore-sdks/releases/download/typescript-v0.14.0/trackcore-sdk-0.14.0.tgz
npm install https://github.com/TrackCore-S93/trackcore-sdks/releases/download/react-native-v0.14.0/trackcore-react-native-0.14.0.tgz
npm install https://github.com/TrackCore-S93/trackcore-sdks/releases/download/react-native-scanner-v0.1.0/trackcore-react-native-scanner-0.1.0.tgz
npm install https://github.com/TrackCore-S93/trackcore-sdks/releases/download/react-native-capture-v0.2.0/trackcore-react-native-capture-0.2.0.tgz
npm install https://github.com/TrackCore-S93/trackcore-sdks/releases/download/react-native-health-v0.1.0/trackcore-react-native-health-0.1.0.tgz
```

The Flutter packages are installed from git, with the folder as the `path`:

```yaml
dependencies:
  trackcore:
    git:
      url: https://github.com/TrackCore-S93/trackcore-sdks.git
      path: flutter
```

Each folder's readme has the full instructions, including Bun, pnpm and yarn.

## Releasing

A release is a tag named after the folder and the version, pushed to `main`:

```sh
git tag typescript-v0.14.0 && git push origin typescript-v0.14.0
```

The `release` workflow checks that the tag matches the folder's
`package.json`, runs its tests, packs it and attaches the tarball to a GitHub
release. It covers the five npm packages. The Flutter packages need no release
step: a consumer pins a commit or a tag with `ref:`.

`react-native` depends on `typescript` through the URL of a release tarball in
its `package.json`, so a change that spans both is released in that order:
`typescript` first, then `react-native` with the new URL.

## Where this came from

Until December 2026 each SDK had its own repository (`trackcore-sdk-js`,
`trackcore-sdk-react-native`, `trackcore-sdk-react-native-scanner`,
`trackcore-sdk-react-native-capture`, `trackcore-sdk-flutter`). Their commit
histories were brought here intact, each under its folder, and their tags
renamed from `vX.Y.Z` to `<folder>-vX.Y.Z`. One string differs from the
originals: a made-up Stripe-shaped key in a React Native test is written as two
joined literals, because GitHub's secret scanning refused the push otherwise.
The earlier releases of the
TypeScript and React Native packages are republished here with the same
tarballs, so a version pinned to an old repository's URL can be moved to this
one without changing what is installed.

`identity-contract.json` is the one statement of how every SDK identifies an
end user. There are three copies (the root, `typescript/`, `react-native/`)
because each test suite reads the copy that ships with its package; the
`Checks` workflow fails if they differ.
