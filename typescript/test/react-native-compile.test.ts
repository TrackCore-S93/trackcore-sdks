/**
 * The SDK, compiled the way a React Native app compiles it.
 *
 * Metro runs every dependency through React Native's Babel preset, and that
 * preset lowers `#private` fields to ordinary properties. Code that is correct
 * in Node can break there: a class that freezes itself and later writes a
 * private field throws, because the field is now a frozen property. Version
 * 0.13.2 did exactly that in `Decimal`, and signing in failed on a phone while
 * every test here passed.
 *
 * So this test compiles the sources with the real preset and uses the result.
 * Each source is first turned into the JavaScript the package ships (ES2022,
 * private fields intact), because that is what Metro is handed, and the preset
 * treats a `.ts` file differently.
 *
 * Both of the preset's profiles are covered. `hermes-stable` is what a current
 * React Native app gets: classes are kept, but a class with a private method
 * has every private member lowered. `default` is the older engine's profile:
 * every private member of every class is lowered.
 */

import { mkdirSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join, relative } from "node:path";
import { fileURLToPath } from "node:url";

import { beforeAll, describe, expect, it } from "vitest";

const here = dirname(fileURLToPath(import.meta.url));
const src = join(here, "..", "src");
// Inside node_modules, so the compiled files find `@babel/runtime`.
const out = join(here, "..", "node_modules", ".cache", "trackcore-react-native-compile");
const require = createRequire(import.meta.url);

function sources(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return sources(path);
    return name.endsWith(".ts") ? [path] : [];
  });
}

const PROFILES = ["hermes-stable", "default"] as const;
type Profile = (typeof PROFILES)[number];

function compile(code: string, filename: string, profile: Profile): string {
  const babel = require("@babel/core");
  return babel.transformSync(code, {
    filename,
    presets: [["module:@react-native/babel-preset", { unstable_transformProfile: profile }]],
    babelrc: false,
    configFile: false,
  }).code;
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
const built: Partial<Record<Profile, any>> = {};

beforeAll(() => {
  const ts = require("typescript");
  rmSync(out, { recursive: true, force: true });
  for (const profile of PROFILES) {
    for (const file of sources(src)) {
      const shipped = ts.transpileModule(readFileSync(file, "utf8"), {
        compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.ESNext },
      }).outputText;
      const target = join(out, profile, relative(src, file).replace(/\.ts$/, ".js"));
      mkdirSync(dirname(target), { recursive: true });
      writeFileSync(target, compile(shipped, file.replace(/\.ts$/, ".js"), profile));
    }
    built[profile] = require(join(out, profile, "index.js"));
  }
}, 120_000);

const PUBLISHABLE = `tc_pk_test_${"B".repeat(43)}`;
const SESSION = `tc_st_test_${"C".repeat(43)}`;

function server(answer: (path: string) => string) {
  return async (input: unknown) =>
    ({
      status: 200,
      headers: new Headers({ "Content-Type": "application/json", "X-Request-Id": "req_test" }),
      text: async () => answer(new URL(String(input)).pathname),
    }) as unknown as Response;
}

describe.each(PROFILES)("compiled by React Native's Babel preset, profile %s", (profile) => {
  it("is a compile that breaks the fault it guards against, or it proves nothing", () => {
    // The shape Decimal had in 0.13.2: frozen, then a private field written late.
    const old = compile(
      "export class Old { #cache; constructor() { Object.freeze(this); } #fill() { this.#cache ??= 7; return this.#cache; } read() { return this.#fill(); } }",
      join(out, profile, "old.js"),
      profile,
    );
    mkdirSync(join(out, profile), { recursive: true });
    writeFileSync(join(out, profile, "old.js"), old);
    const { Old } = require(join(out, profile, "old.js"));
    let answer: unknown;
    try {
      answer = new Old().read();
    } catch {
      answer = "threw";
    }
    expect(answer).not.toBe(7);
  });

  it("a Decimal still answers every question it is asked", () => {
    const { Decimal } = built[profile];
    const whole = new Decimal("45");
    expect(whole.isInteger()).toBe(true);
    expect(whole.toInt()).toBe(45);
    expect(whole.toNumber()).toBe(45);
    expect(whole.toNumber()).toBe(45);
    expect(new Decimal("0.000").isZero()).toBe(true);
    expect(new Decimal("138.000").equals(new Decimal("138"))).toBe(true);
    expect(new Decimal("0.1").compare(new Decimal("0.10000000000000001"))).toBe(-1);
    expect(new Decimal("1.50").toString()).toBe("1.50");
    expect(+new Decimal("2.5")).toBe(2.5);
    expect(Object.isFrozen(whole)).toBe(true);
  });

  it("a credential still hands over its header and nothing else", () => {
    const { TrackCore } = built[profile];
    const client = new TrackCore({ apiKey: PUBLISHABLE, baseUrl: "http://127.0.0.1:1", fetch: server(() => "{}") });
    expect(JSON.stringify(client)).not.toContain("B".repeat(10));
  });

  it("signs a user in and reads a day of health totals", async () => {
    const { TrackCore } = built[profile];
    const Instance = TrackCore.instance.constructor as new () => typeof TrackCore.instance;
    const app = new Instance();
    app.configure({
      apiKey: PUBLISHABLE,
      baseUrl: "http://127.0.0.1:1",
      fetch: server((path) =>
        path === "/v1/auth/session"
          ? `{"session_token":"${SESSION}","external_id":"user_42","expires_at":"2026-11-13T06:00:00Z","issued_at":"2026-11-12T06:00:00Z","ttl_seconds":86400,"environment":"test","token_type":"opaque"}`
          : path === "/v1/health/daily"
            ? '{"external_id":"user_42","from":"2026-11-12","to":"2026-11-12","days":[{"local_date":"2026-11-12","values":{"steps":{"value":2000,"unit":"count","records":3,"sources":1,"aggregation":"sum"},"sleep":{"value":405.50,"unit":"min","records":1,"sources":1,"aggregation":"session_sum"}}}],"environment":"test"}'
            : '{"external_id":"user_42","accepted":1,"duplicates_ignored":0,"rejected":0,"rejections":[],"sync_cursor":{},"replayed":false,"environment":"test"}',
      ),
    });
    await app.initialize("user_42");
    const daily = await app.healthData.daily({ from: "2026-11-12", to: "2026-11-12" });
    expect(String(daily.days[0].values.steps.value)).toBe("2000");
    expect(daily.days[0].values.steps.records).toBe(3);
    expect(String(daily.days[0].values.sleep.value)).toBe("405.50");
    const logged = await app.healthData.log({
      platform: "healthkit",
      timezone: "UTC",
      records: [{ type: "workout", startAt: "2026-11-12T18:00:00Z", endAt: "2026-11-12T18:45:00Z", workout: { activity: "running" } }],
    });
    expect(logged.accepted).toBe(1);
  });
});
