# test/fixtures

**Captured responses, not invented ones.** Every file here is the verbatim body
of a real `nutritiond` response, captured on 2026-10-26 by running
`services/nutrition/cmd/nutritiond` against a stub `food-api` that served the
seven live provider captures in
`services/nutrition/internal/fixtures/testdata/*.json`.

That matters because a mock can only confirm the shape you already believe in —
the server's own fixture package carries the same note, for the same reason: its
first parser was written against a guessed envelope and could not read a single
live response while 230 tests passed.

| File | Request | Status |
|---|---|---|
| `food_detail.json` | `GET /v1/foods/tc_food_0H0MSKADSH7000000000000000` | 200 |
| `search_apple_page_size_2.json` | `GET /v1/foods/search?q=apple&page_size=2` | 200 |
| `foods_batch.json` | `GET /v1/foods?ids=tc_food_0H0MSKADSH7000000000000000,not_a_food_id` | 200 |
| `healthz.json` | `GET /healthz` | 200 |
| `error_query_too_short.json` | `GET /v1/foods/search?q=a` | 400 |
| `error_food_gone.json` | `GET /v1/foods/<id whose provider dropped it>` | 410 |
| `error_resource_not_found.json` | `GET /v1/nope` | 404 |
| `error_upstream_unavailable.json` | detail read with the upstream unreachable | 502 |

`food_detail.json` carries `"metric_amount": 138.000`,
`"saturated_fat": {"value": 0.039}` and
`"gram_weight_per_household_unit": 138.0000000000000000`. Those exact tokens are
what `decimal_test.dart` asserts survive a decode/encode round trip — run that
file through `jsonDecode` and they become `138.0`, `0.039000000000000000832…`
and `138.0`, which is the defect this SDK exists not to have.

The capture for `/v1/capabilities` is **missing**: it is served by the gateway,
which needs a Postgres database this task had no business standing up. The
`Capability` model is written from `services/gateway/internal/capabilities`'s
`PublicView` struct and is flagged in the T-110 report as the one shape read
from source rather than from the wire.

Re-capture rather than relaxing an assertion.
