import {
  digest,
  mapEvent,
  mapTask,
  randomValue,
  type Row,
  synchronize,
} from "./provider.ts";

function check(condition: unknown, message: string) {
  if (!condition) throw new Error(message);
}

Deno.test("OAuth state and PKCE verifier use 256 bits and a deterministic one-way digest", async () => {
  const first = randomValue();
  const second = randomValue();
  check(first !== second && /^[\w-]{43}$/.test(first), "invalid random values");
  check(
    await digest("abc") === "ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0",
    "invalid SHA-256 encoding",
  );
});

Deno.test("Google task due date and provider editing restrictions are mapped", () => {
  const mapped = mapTask({
    id: "item",
    title: "Sample task",
    due: "2026-12-02T00:00:00.000Z",
    assignmentInfo: { kind: "synthetic" },
    status: "completed",
    parent: "parent",
  }, { id: "list", writable: true, label: "Sample list" });
  check(
    mapped.parent === "parent" && mapped.payload?.date === "2026-12-02" &&
      mapped.payload.readOnly === true &&
      mapped.payload.done === true,
    "task fields were misinterpreted",
  );
});

Deno.test("Calendar retains all-day end dates and read-only status", () => {
  const mapped = mapEvent({
    id: "event",
    summary: "Synthetic",
    start: { date: "2026-12-02" },
    end: { date: "2026-12-03" },
  }, { id: "calendar", writable: false, label: "Sample calendar" });
  check(
    mapped.payload?.allDay === true && mapped.payload.end === "2026-12-03" &&
      mapped.payload.readOnly,
    "event field mismatch",
  );
  check(
    mapEvent({ id: "removed", status: "cancelled" }, {
      id: "calendar",
      writable: true,
      label: "Sample calendar",
    }).deleted,
    "cancelled event must map to a deletion",
  );
});

Deno.test("Calendar restarts an expired cursor and advances it after all pages", async () => {
  const calls: URL[] = [];
  const persisted: Array<{ action: string; data: Row }> = [];
  const mock = ((raw: string | URL | Request) => {
    const url = raw instanceof URL ? raw : new URL(String(raw));
    calls.push(url);
    if (url.pathname.endsWith("calendarList")) {
      return Promise.resolve(Response.json({
        items: [{ id: "primary", summary: "Sample", accessRole: "owner" }],
      }));
    }
    if (url.searchParams.has("syncToken")) {
      return Promise.resolve(new Response(null, { status: 410 }));
    }
    if (!url.searchParams.has("pageToken")) {
      return Promise.resolve(Response.json({ nextPageToken: "second" }));
    }
    return Promise.resolve(Response.json({
      nextSyncToken: "new",
      items: [
        {
          id: "sample",
          summary: "Synthetic event",
          start: { date: "2026-12-02" },
          end: { date: "2026-12-03" },
        },
      ],
    }));
  }) as typeof fetch;
  await synchronize("calendar", "synthetic", async (action, data = {}) => {
    persisted.push({ action, data });
    if (action === "cursor") {
      return { cursor: "expired", writable: true, label: "Sample" };
    }
    if (action === "pending") return [];
    return null;
  }, mock);
  check(
    calls.length === 4 && calls[2].searchParams.has("timeMin") &&
      calls[3].searchParams.get("pageToken") === "second",
    "wrong pages",
  );
  check(
    persisted.some((call) =>
      call.action === "incoming" && call.data.externalId === "sample"
    ) &&
      persisted.at(-1)?.data.cursor === "new",
    "checkpoint preceded the incoming record",
  );
});

Deno.test("Calendar recovers a previously submitted event using the original stable ID", async () => {
  const localId = "aaaaaaaa-0000-4000-8000-000000000001";
  const externalId = "dmaaaaaaaa000040008000000000000001";
  let inserted = 0;
  let confirmed = "";
  const options = {
    title: "Sample event",
    allDay: true,
    start: "2026-12-02",
    end: "2026-12-03",
  };
  const request = ((raw: string | URL, init?: RequestInit) => {
    const url = new URL(raw);
    if (url.pathname.endsWith("calendarList")) {
      return Promise.resolve(
        Response.json({
          items: [{ id: "test-calendar", accessRole: "owner" }],
        }),
      );
    }
    if (init?.method === "POST") {
      inserted++;
      const event = JSON.parse(String(init.body)) as Row;
      check(
        event.id === externalId,
        "Calendar requires a deterministic remote ID",
      );
      return Promise.resolve(new Response(null, { status: 409 }));
    }
    if (url.pathname.endsWith(externalId)) {
      return Promise.resolve(Response.json({
        id: externalId,
        etag: "sample",
        summary: options.title,
        start: { date: options.start },
        end: { date: options.end },
      }));
    }
    return Promise.resolve(Response.json({ nextSyncToken: "marker" }));
  }) as typeof fetch;
  await synchronize("calendar", "synthetic", async (action, row = {}) => {
    if (action === "pending") return [];
    if (action === "exports:list") return [{ id: localId, awaiting: false }];
    if (action === "exports:claim") return { state: "send", payload: options };
    if (action === "exports:confirm") {
      check(
        row.localId === localId,
        "sample item must be linked to its original ID",
      );
      confirmed = String(row.externalId);
    }
    return null;
  }, request);
  check(
    inserted === 1 && confirmed === externalId,
    "duplicate rejection should recover the remote event",
  );
});

Deno.test("Tasks retries readback without submitting another write after an ambiguous timeout", async () => {
  const localId = "bbbbbbbb-0000-4000-8000-000000000001";
  let sent = 0;
  let claimed = false;
  let insertedTask: Row | null = null;
  let linked = false;
  const request = ((raw: string | URL, init?: RequestInit) => {
    const url = new URL(raw);
    if (url.pathname.endsWith("/lists")) {
      return Promise.resolve(
        Response.json({ items: [{ id: "task-list", title: "Sample list" }] }),
      );
    }
    if (init?.method === "POST") {
      sent++;
      insertedTask = {
        id: "google-task",
        etag: "sample",
        ...JSON.parse(String(init.body)),
      };
      return Promise.reject(
        new DOMException("Simulated timeout after committing", "TimeoutError"),
      );
    }
    return Promise.resolve(
      Response.json({ items: insertedTask ? [insertedTask] : [] }),
    );
  }) as typeof fetch;
  const save = async (action: string, row: Row = {}) => {
    if (action === "cursor") {
      return {
        cursor: "2026-12-01T00:00:00Z",
        writable: true,
        label: "Sample list",
      };
    }
    if (action === "pending" || action === "missing") return [];
    if (action === "exports:list") return [{ id: localId, awaiting: claimed }];
    if (action === "exports:claim") {
      check(!claimed, "already submitted item was claimed again");
      claimed = true;
      return {
        state: "send",
        payload: {
          title: "Sample task",
          details: "Synthetic note",
          date: "2026-12-02",
        },
      };
    }
    if (action === "exports:release") {
      throw new Error("ambiguous writes cannot be retried");
    }
    if (action === "incoming") {
      throw new Error("recognizable result would have been duplicated locally");
    }
    if (action === "exports:confirm") {
      check(
        row.localId === localId && row.externalId === "google-task",
        "wrong external identity",
      );
      check(
        (row.payload as Row).details === "Synthetic note",
        "marker leaked into Daymark",
      );
      linked = true;
      return { status: "sent" };
    }
    return null;
  };
  try {
    await synchronize("tasks", "synthetic", save, request);
    throw new Error("expected the simulated timeout");
  } catch (error) {
    check(
      error instanceof DOMException && error.name === "TimeoutError",
      "wrong failure",
    );
  }
  await synchronize("tasks", "synthetic", save, request);
  check(
    sent === 1 && linked,
    "only one Google task should exist after recovery",
  );
});

Deno.test("Tasks reads deltas and writes dates without app-only deadlines", async () => {
  const baseTask = {
    id: "task-synthetic",
    etag: "initial",
    title: "Synthetic task",
    notes: "Note",
    due: "2026-12-02T00:00:00.000Z",
    status: "needsAction",
  };
  const list = { id: "list-synthetic", label: "Sample list", writable: true };
  const remote = mapTask(baseTask, list).payload!;
  const writes: Row[] = [];
  const readFilters: URLSearchParams[] = [];
  const persisted: string[] = [];
  const request = ((raw: string | URL | Request, options?: RequestInit) => {
    const url = raw instanceof URL ? raw : new URL(String(raw));
    if (url.pathname.endsWith("/lists")) {
      return Promise.resolve(
        Response.json({ items: [{ id: list.id, title: list.label }] }),
      );
    }
    if (options?.method === "PATCH") {
      const payload = JSON.parse(String(options.body)) as Row;
      writes.push(payload);
      return Promise.resolve(
        Response.json({ ...baseTask, ...payload, etag: "updated" }),
      );
    }
    if (url.pathname.endsWith("/tasks")) {
      readFilters.push(url.searchParams);
      return Promise.resolve(
        Response.json({ items: [{ id: "deleted-synthetic", deleted: true }] }),
      );
    }
    return Promise.resolve(Response.json(baseTask));
  }) as typeof fetch;
  const since = "2026-12-01T00:00:00Z";
  await synchronize("tasks", "synthetic", async (action, data = {}) => {
    persisted.push(action);
    if (action === "cursor") {
      return { cursor: since, label: list.label, writable: true };
    }
    if (action === "pending") {
      return [{
        id: "local-synthetic",
        version: 2,
        etag: baseTask.etag,
        external_id: baseTask.id,
        remote_snapshot: remote,
        payload: {
          ...remote,
          date: "2026-12-03",
          due: "2026-12-04T12:00:00Z",
          estimate: 45,
        },
      }];
    }
    if (action === "incoming") {
      check(
        data.deleted && data.externalId === "deleted-synthetic" &&
          !Object.hasOwn(JSON.parse(JSON.stringify(data)), "payload"),
        "missing deletion",
      );
    }
    if (action === "pushed") {
      check(
        data.version === 2 && data.etag === "updated",
        "missing push result",
      );
    }
    return null;
  }, request);
  check(
    readFilters[0].get("updatedMin") === since &&
      readFilters[0].get("showDeleted") === "true",
    "missing delta filters",
  );
  check(
    writes.length === 1 && writes[0].due === "2026-12-03T00:00:00.000Z",
    "wrong provider date",
  );
  check(
    !("estimate" in writes[0]) && persisted.at(-1) === "checkpoint",
    "app-only fields or cursor order incorrect",
  );
});

Deno.test("Calendar sends linked edits and deletes with the last observed ETag", async () => {
  const original = {
    id: "changed",
    etag: '"version-1"',
    summary: "Original",
    start: { date: "2026-12-03" },
    end: { date: "2026-12-04" },
  };
  const collection = { id: "calendar", label: "Calendar", writable: true };
  const source = mapEvent(original, collection).payload!;
  const writes: { method: string; etag: string | null }[] = [];
  const request = ((raw: string | URL | Request, options?: RequestInit) => {
    const url = new URL(String(raw));
    if (url.pathname.endsWith("/calendarList")) {
      return Promise.resolve(Response.json({
        items: [{
          id: collection.id,
          summary: collection.label,
          accessRole: "owner",
        }],
      }));
    }
    if (options?.method === "PATCH" || options?.method === "DELETE") {
      writes.push({
        method: options.method,
        etag: new Headers(options.headers).get("if-match"),
      });
      if (options.method === "DELETE") {
        return Promise.resolve(new Response(null, { status: 204 }));
      }
      const body = JSON.parse(String(options.body));
      return Promise.resolve(
        Response.json({ ...original, ...body, etag: '"version-2"' }),
      );
    }
    return Promise.resolve(Response.json({
      items: [{ id: "remote-cancelled", status: "cancelled" }],
      nextSyncToken: "next",
    }));
  }) as typeof fetch;
  const pushed: Row[] = [];
  const incoming: Row[] = [];
  await synchronize("calendar", "synthetic", async (action, data = {}) => {
    if (action === "cursor") {
      return { cursor: "prior", label: collection.label, writable: true };
    }
    if (action === "pending") {
      return [
        {
          external_id: original.id,
          etag: original.etag,
          version: 2,
          remote_snapshot: source,
          payload: { ...source, title: "Edited" },
        },
        {
          external_id: "deleted",
          etag: '"delete-version"',
          version: 3,
          deleted_at: "2026-12-03T00:00:00Z",
          remote_snapshot: source,
          payload: source,
        },
      ];
    }
    if (action === "pushed") pushed.push(data);
    if (action === "incoming") incoming.push(data);
    return null;
  }, request);
  check(
    writes.length === 2 &&
      writes[0].method === "PATCH" && writes[0].etag === original.etag &&
      writes[1].method === "DELETE" && writes[1].etag === '"delete-version"',
    "writes did not preserve concurrency protection",
  );
  check(
    pushed.length === 2 &&
      (pushed[0].payload as Row).title === "Edited" &&
      pushed[0].etag === '"version-2"' && pushed[1].deleted === true,
    "outbound changes were not recorded",
  );
  check(
    incoming.length === 1 &&
      incoming[0].externalId === "remote-cancelled" &&
      incoming[0].deleted === true &&
      !Object.hasOwn(JSON.parse(JSON.stringify(incoming[0])), "payload"),
    "a cancelled Google event was not imported as deleted",
  );
});
