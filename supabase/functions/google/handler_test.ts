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
