# TrackCore feature tour

A Flutter app that exercises every TrackCore capability against a live gateway,
one tappable check at a time. Twenty-eight checks across eight capabilities.

It is a harness, not a demo of good app design. Each check calls the SDK, shows
what came back, and says in one line what the result proves. Running the list
top to bottom is a tour of the product.

For an example of the SDK used the way an app would use it — search, a food, a
portion picker — see `../flutter_app`.

## Run it

```
flutter create .        # once, to fill in ios/ android/ macos/
flutter run
```

Then open **Settings** and point it at a gateway.

| Where you run it | Gateway host |
|---|---|
| iOS simulator | `127.0.0.1` — it shares the host's loopback |
| Android emulator | `10.0.2.2` — `127.0.0.1` is the emulator itself |
| macOS | `127.0.0.1` |
| A physical device | your machine's LAN address, and the gateway bound to something other than loopback |

## The two modes, and why both are here

**Backend** uses a secret key. It runs everything, and **it is not how an app
should be built** — a secret key in an app binary is a key a user can extract
with `unzip`. The SDK will not let you construct a client this way without
acknowledging that in the call itself. It is here because a harness has to be
able to mint a session token, and because running the tour without standing up
a backend first is the point of a harness.

**Device** uses a publishable key plus a session token, which is what a shipped
app carries. A publishable key alone cannot read one end user's diary; the token
says which person. Run **Session → Mint a device token** in Backend mode, copy
the token into Settings, switch to Device, and run the tour again — everything
except the minting check still passes, which is the demonstration.

## Running the checks without the UI

The catalogue imports only the SDK, so it runs headlessly:

```
SK=tc_sk_test_… TRACKCORE_BASE_URL=http://127.0.0.1:9824 \
  dart run bin/run_checks.dart
```

Useful for pointing at a deployed gateway, and for seeing every result at once.

## What the checks are ordered around

The order is not alphabetical. A check that logs a food runs before the one that
reads the day back, and the one that creates a custom food runs before the
recipe built from it — ids are carried forward between checks in one run. A
check that needs something an earlier one made says so rather than failing
obscurely.

## What is not here

- **AI capture** — food scan, fridge, label and voice. Their backends are
  separate services; the label scanner answers only from inside the VPS, so it
  cannot be reached from a development machine at all.
- **Health sync** — not built.
- **Calorie targets** — `Calculate BMR and TDEE` returns real energy figures and
  `null` for the four target fields. That is the finished behaviour today: the
  deficit, the macro split and the calorie floor are an open product question,
  and the check shows them as null rather than hiding the gap. Set a target
  yourself with `Set a daily target`.
