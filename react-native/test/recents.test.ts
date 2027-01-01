/**
 * "Clear all" on the recents list, through `TrackCore.instance` as an app
 * calls it: one DELETE for the signed-in user, carrying their session.
 */

import { TrackCore } from "../src";

const PUBLISHABLE = `tc_pk_live_${"B".repeat(43)}`;
const SESSION =
  '{"session_token":"tc_st_1","external_id":"user_42","expires_at":"2026-11-13T06:00:00Z",' +
  '"issued_at":"2026-11-12T06:00:00Z","ttl_seconds":86400,"environment":"live","token_type":"opaque"}';
const CLEARED = '{"external_id":"user_42","deleted":true,"recents_removed":3,"environment":"live"}';
const EMPTY = '{"external_id":"user_42","cards":[],"environment":"live"}';

interface Sent { method: string; path: string; search: string; headers: Headers; body: unknown }

describe("TrackCore.instance.diary.clearRecents", () => {
  it("sends DELETE /v1/diary/recents with the session and returns the count", async () => {
    const sent: Sent[] = [];
    const fetchStub = (async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = new URL(String(input));
      const method = String(init?.method ?? "GET");
      sent.push({ method, path: url.pathname, search: url.search, headers: new Headers(init?.headers as HeadersInit), body: init?.body });
      const body = url.pathname === "/v1/auth/session" ? SESSION : method === "DELETE" ? CLEARED : EMPTY;
      return new Response(body, {
        status: url.pathname === "/v1/auth/session" ? 201 : 200,
        headers: { "Content-Type": "application/json", "X-Request-Id": "req_test" },
      });
    }) as typeof fetch;

    TrackCore.instance.configure({ apiKey: PUBLISHABLE, baseUrl: "http://api.test", fetch: fetchStub });
    await TrackCore.instance.initialize("user_42");

    const cleared = await TrackCore.instance.diary.clearRecents();
    expect(cleared).toEqual({ external_id: "user_42", deleted: true, recents_removed: 3, environment: "live" });

    const call = sent[1]!;
    expect(call.method).toBe("DELETE");
    expect(call.path).toBe("/v1/diary/recents");
    expect(call.search).toBe("");
    expect(call.body === undefined || call.body === null).toBe(true);
    expect(call.headers.get("X-TrackCore-Session")).toBe("tc_st_1");
    expect(call.headers.get("Authorization")).toBe(`Bearer ${PUBLISHABLE}`);

    // The list the app reads next is the server's, and it is empty.
    const after = await TrackCore.instance.diary.recents();
    expect(after.cards).toEqual([]);
    expect(sent[2]!.method).toBe("GET");

    TrackCore.instance.signOut();
  });
});
