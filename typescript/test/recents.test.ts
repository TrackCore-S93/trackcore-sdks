import { describe, expect, it } from "vitest";
import { TrackCore } from "../src/client.js";
import { RequestError } from "../src/errors.js";
import type { FetchLike } from "../src/transport.js";

const SECRET = `tc_sk_live_${"7kQ2mF4xT9bR3vN8pL5wC1yH6zJ0dG7sA4eU2iO9kM3"}`;

interface Sent {
  url: string;
  method: string;
  body: unknown;
  externalId: string | null;
}

/** A client whose every call is answered with `body`, and what it sent. */
function clientRecording(body: string, status = 200): { client: TrackCore; sent: Sent } {
  const sent: Sent = { url: "", method: "", body: undefined, externalId: null };
  const fetchImpl: FetchLike = async (input, init) => {
    sent.url = String(input);
    sent.method = String(init?.method ?? "GET");
    sent.body = init?.body;
    sent.externalId = new Headers(init?.headers).get("X-External-Id");
    return {
      status,
      headers: new Headers({ "Content-Type": "application/json", "X-Request-Id": "req_test" }),
      text: async () => body,
    } as unknown as Response;
  };
  const client = new TrackCore({ apiKey: SECRET, fetch: fetchImpl });
  client.setUser("user_1");
  return { client, sent };
}

describe("clearing the recents list", () => {
  it("sends DELETE /v1/diary/recents for the current user, with no body", async () => {
    const { client, sent } = clientRecording(
      '{"external_id":"user_1","deleted":true,"recents_removed":7,"environment":"test"}',
    );
    const cleared = await client.diary.clearRecents();

    expect(sent.method).toBe("DELETE");
    expect(new URL(sent.url).pathname).toBe("/v1/diary/recents");
    expect(new URL(sent.url).search).toBe("");
    expect(sent.body === undefined || sent.body === null).toBe(true);
    expect(sent.externalId).toBe("user_1");
    expect(cleared).toEqual({ external_id: "user_1", deleted: true, recents_removed: 7, environment: "test" });
    // A count, so a plain number and not a Decimal.
    expect(typeof cleared.recents_removed).toBe("number");
  });

  it("an already empty list is an answer, not an error", async () => {
    const { client } = clientRecording(
      '{"external_id":"user_1","deleted":true,"recents_removed":0,"environment":"live"}',
    );
    const cleared = await client.diary.clearRecents();
    expect(cleared.recents_removed).toBe(0);
    expect(cleared.deleted).toBe(true);
  });

  it("a refusal from the server is thrown as the typed error", async () => {
    const { client } = clientRecording(
      '{"error":{"code":"invalid_request","message":"No end user was named.","request_id":"req_test",' +
        '"docs_url":"https://docs.trackcore.dev/errors/invalid_request","retry_after_seconds":null}}',
      400,
    );
    await expect(client.diary.clearRecents()).rejects.toBeInstanceOf(RequestError);
  });
});
