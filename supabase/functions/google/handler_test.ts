import { googleRequest } from "./handler.ts";
import { authScopes } from "./provider.ts";

Deno.test("the sync service requests only Calendar and Tasks scopes", () => {
  const keys = Object.keys(authScopes).sort();
  if (keys.join(",") !== "calendar,tasks") {
    throw new Error("An unsupported OAuth service is still configured");
  }
  const expected = new Set([
    "https://www.googleapis.com/auth/calendar.calendarlist.readonly",
    "https://www.googleapis.com/auth/calendar.events",
    "https://www.googleapis.com/auth/tasks",
  ]);
  for (const scope of Object.values(authScopes).flat()) {
    if (!expected.delete(scope)) throw new Error("Unexpected OAuth scope");
  }
  if (expected.size) throw new Error("An expected OAuth scope is missing");
});

Deno.test("retired routes return 404 before accessing any account", async () => {
  for (const route of ["browser-import", "browser-pair", "attachment"]) {
    const response = await googleRequest(
      new Request("https://daymark.example.com/functions/v1/google/" + route, {
        method: "POST",
      }),
    );
    if (response.status !== 404) {
      throw new Error("Retired endpoint is reachable: " + route);
    }
  }
});

Deno.test("a paused service blocks authorization without blocking disconnect", async () => {
  const env = {
    SUPABASE_URL: "https://test.example.invalid",
    SUPABASE_ANON_KEY: "synthetic-anon",
    SUPABASE_SERVICE_ROLE_KEY: "synthetic-role",
    DAYMARK_GOOGLE_CALENDAR_ENABLED: "false",
    DAYMARK_GOOGLE_TASKS_ENABLED: "true",
  };
  const saved = Object.keys(env).map((name) =>
    [name, Deno.env.get(name)] as const
  );
  const originalFetch = globalThis.fetch;
  const calls: string[] = [];
  try {
    for (const [name, value] of Object.entries(env)) Deno.env.set(name, value);
    globalThis.fetch = (resource, request) => {
      const address = new URL(String(resource));
      if (address.origin !== env.SUPABASE_URL) {
        throw new Error("Unexpected provider request");
      }
      if (address.pathname === "/auth/v1/user") {
        return Promise.resolve(Response.json({
          id: "10000000-0000-4000-8000-000000000001",
          app_metadata: { provider: "google" },
        }));
      }
      const payload = JSON.parse(String(request?.body));
      calls.push(payload.p_action);
      return Promise.resolve(Response.json(
        payload.p_action === "status" ? { linked: true } : {},
      ));
    };
    const request = (route: string, service: string) =>
      googleRequest(
        new Request(env.SUPABASE_URL + "/functions/v1/google/" + route, {
          method: "POST",
          headers: { authorization: "Bearer " + "test".repeat(20) },
          body: JSON.stringify({ service }),
        }),
      );
    for (const route of ["start", "sync", "queue", "targets", "resolve"]) {
      if ((await request(route, "calendar")).status !== 503) {
        throw new Error("Paused service accepted route " + route);
      }
    }
    const calendar = await (await request("status", "calendar")).json();
    const tasks = await (await request("status", "tasks")).json();
    if (!calendar.linked || calendar.available || !tasks.available) {
      throw new Error("Pause state was not isolated to Calendar");
    }
    if (
      (await request("disconnect", "calendar")).status !== 200 ||
      calls.join(",") !== "status,status,credential,disconnect"
    ) {
      throw new Error("Paused service could not disconnect cleanly");
    }
  } finally {
    globalThis.fetch = originalFetch;
    for (const [name, value] of saved) {
      if (value == null) Deno.env.delete(name);
      else Deno.env.set(name, value);
    }
  }
});
