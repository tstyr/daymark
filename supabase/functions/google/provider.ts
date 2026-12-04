export type SyncService = "calendar" | "tasks";
export type Service = SyncService | "classroom" | "classroom-files";
export type Row = Record<string, unknown>;
export type Save = (action: string, data?: Row) => Promise<unknown>;

export class StatusError extends Error {
  constructor(readonly status: number) {
    super("Request failed");
  }
}

export const authScopes: Record<Service, string[]> = {
  calendar: [
    "https://www.googleapis.com/auth/calendar.calendarlist.readonly",
    "https://www.googleapis.com/auth/calendar.events",
  ],
  tasks: ["https://www.googleapis.com/auth/tasks"],
  classroom: [
    "https://www.googleapis.com/auth/classroom.courses.readonly",
    "https://www.googleapis.com/auth/classroom.coursework.me.readonly",
  ],
  "classroom-files": ["https://www.googleapis.com/auth/drive.readonly"],
};

export function hasGrantedScopes(service: Service, scopes = ""): boolean {
  const granted = new Set(scopes.split(/\s+/));
  if (
    granted.has(
      "https://www.googleapis.com/auth/classroom.student-submissions.me.readonly",
    )
  ) {
    granted.add(
      "https://www.googleapis.com/auth/classroom.coursework.me.readonly",
    );
  }
  return authScopes[service].every((scope) => granted.has(scope));
}

export async function json(response: Response): Promise<unknown> {
  if (!response.ok) throw new StatusError(response.status);
  if (response.status === 204) return null;
  const text = await response.text();
  return text ? JSON.parse(text) : null;
}

export function base64(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes));
}

export function base64url(bytes: Uint8Array): string {
  return base64(bytes).replaceAll("+", "-").replaceAll("/", "_").replace(
    /=+$/,
    "",
  );
}

export async function digest(value: string): Promise<string> {
  return base64url(
    new Uint8Array(
      await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value)),
    ),
  );
}

export function randomValue(): string {
  return base64url(crypto.getRandomValues(new Uint8Array(32)));
}

const calendarRoot = "https://www.googleapis.com/calendar/v3";
const taskRoot = "https://tasks.googleapis.com/tasks/v1";
const enc = encodeURIComponent;

type Collection = { id: string; label: string; writable: boolean };
type Page = { items?: Row[]; nextPageToken?: string; nextSyncToken?: string };
type Incoming = {
  externalId: string;
  etag: string;
  deleted: boolean;
  payload?: Row;
  parent?: string;
};

export function mapEvent(event: Row, collection: Collection): Incoming {
  const externalId = String(event.id);
  const when = event.start as Row | undefined;
  const until = event.end as Row | undefined;
  const deleted = event.status === "cancelled" || !when || !until;
  return {
    externalId,
    etag: String(event.etag ?? ""),
    deleted,
    payload: deleted ? undefined : {
      title: String(event.summary || "Untitled event").slice(0, 240),
      details: String(event.description ?? "").slice(0, 4000),
      allDay: typeof when.date === "string",
      start: when.date ?? when.dateTime,
      end: until.date ?? until.dateTime,
      externalId,
      externalInstance: typeof event.recurringEventId === "string",
      readOnly: !collection.writable || event.locked === true ||
        !["default", undefined].includes(event.eventType as string | undefined),
      calendarName: collection.label,
    },
  };
}

export function mapTask(task: Row, collection: Collection): Incoming {
  const externalId = String(task.id);
  return {
    externalId,
    etag: String(task.etag ?? ""),
    deleted: task.deleted === true,
    parent: typeof task.parent === "string" ? task.parent : undefined,
    payload: task.deleted === true ? undefined : {
      title: String(task.title || "Untitled task").slice(0, 240),
      details: taskNote(String(task.notes ?? "")).slice(0, 4000),
      date: typeof task.due === "string" ? task.due.slice(0, 10) : null,
      done: task.status === "completed",
      completedAt: task.completed ?? null,
      externalId,
      externalPosition: task.position ?? "",
      parentId: null,
      calendarName: collection.label,
      readOnly: !!task.assignmentInfo,
    },
  };
}

const taskExportSuffix =
  /\n\n\[Daymark sync: ([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})\]$/;
const calendarExportId =
  /^dm([0-9a-f]{8})([0-9a-f]{4})([0-9a-f]{4})([0-9a-f]{4})([0-9a-f]{12})$/;

function taskNote(value: string) {
  return value.replace(taskExportSuffix, "");
}

function outboundRecord(service: SyncService, row: Row): string | undefined {
  if (service === "tasks") {
    return taskExportSuffix.exec(String(row.notes ?? ""))?.[1];
  }
  return calendarExportId.exec(String(row.id))?.slice(1).join("-");
}

function eventBody(payload: Row): Row {
  const dateKey = payload.allDay ? "date" : "dateTime";
  return {
    summary: payload.title,
    description: payload.details ?? "",
    start: { [dateKey]: payload.start },
    end: { [dateKey]: payload.end },
  };
}

function taskBody(payload: Row): Row {
  return {
    title: payload.title,
    notes: payload.details ?? "",
    due: payload.date ? `${payload.date}T00:00:00.000Z` : null,
    status: payload.done ? "completed" : "needsAction",
    ...(payload.done && payload.completedAt
      ? { completed: payload.completedAt }
      : {}),
  };
}

export async function synchronize(
  service: SyncService,
  token: string,
  save: Save,
  request: typeof fetch = fetch,
) {
  const checked = new Set<string>();
  const auth = { authorization: `Bearer ${token}` };
  const root = service === "calendar" ? calendarRoot : taskRoot;
  async function api(
    path: string,
    query: Record<string, string> = {},
    method = "GET",
    body?: Row,
    etag?: string,
  ) {
    const url = new URL(root + path);
    url.search = new URLSearchParams(query).toString();
    return json(
      await request(url, {
        method,
        headers: {
          ...auth,
          ...(body ? { "content-type": "application/json" } : {}),
          ...(etag ? { "if-match": etag } : {}),
        },
        body: body ? JSON.stringify(body) : undefined,
        signal: AbortSignal.timeout(12000),
      }),
    );
  }
  async function pages(
    path: string,
    query: Record<string, string>,
    each: (row: Row) => Promise<void>,
  ) {
    let syncToken: string | undefined;
    let pageToken: string | undefined;
    const visited = new Set<string>();
    do {
      const page = await api(path, {
        ...query,
        ...(pageToken ? { pageToken } : {}),
      }) as Page;
      for (const row of page.items ?? []) {
        if (typeof row.id === "string") await each(row);
      }
      syncToken = page.nextSyncToken ?? syncToken;
      pageToken = page.nextPageToken;
      if (pageToken && (visited.has(pageToken) || visited.size >= 100)) {
        throw new StatusError(503);
      }
      if (pageToken) visited.add(pageToken);
    } while (pageToken);
    return syncToken;
  }
  const collections: Collection[] = [];
  if (service === "calendar") {
    await pages(
      "/users/me/calendarList",
      { maxResults: "250" },
      async (row) => {
        if (row.deleted !== true) {
          collections.push({
            id: String(row.id),
            label: String(
              row.summaryOverride ?? row.summary ?? "Google Calendar",
            ).slice(0, 240),
            writable: row.accessRole === "owner" || row.accessRole === "writer",
          });
        }
      },
    );
  } else {
    await pages("/users/@me/lists", { maxResults: "100" }, async (row) => {
      collections.push({
        id: String(row.id),
        label: String(row.title ?? "Google Tasks").slice(0, 240),
        writable: true,
      });
    });
  }
  await save("exports:prune", {
    seen: collections.map((collection) => collection.id),
  });
  for (const collection of collections) {
    const common = { collection: collection.id };
    const path = service === "calendar"
      ? `/calendars/${enc(collection.id)}/events`
      : `/lists/${enc(collection.id)}/tasks`;
    const cursor = await save("cursor", common) as {
      cursor: string;
      writable: boolean;
      label: string;
    } | null;
    const now = new Date();
    const exports = (await save("exports:list", common) ?? []) as {
      id: string;
      awaiting: boolean;
    }[];
    const unresolved = new Set(
      exports.filter((item) => item.awaiting).map((item) => item.id),
    );
    const recovered = new Set<string>();
    const seen: Record<string, boolean> = Object.create(null);
    const delayed: Incoming[] = [];
    const mapper = service === "calendar" ? mapEvent : mapTask;
    const read = async (row: Row) => {
      const incoming = mapper(row, collection);
      seen[incoming.externalId] = true;
      const localId = outboundRecord(service, row);
      if (localId && unresolved.has(localId) && !incoming.deleted) {
        const linked = await save("exports:confirm", {
          ...common,
          ...incoming,
          localId,
        });
        if (linked) {
          recovered.add(localId);
          return;
        }
      }
      if (incoming.parent && !incoming.deleted) delayed.push(incoming);
      else await save("incoming", { ...common, ...incoming });
    };
    const stable = cursor && cursor.writable === collection.writable &&
        cursor.label === collection.label
      ? cursor.cursor
      : null;
    let next: string | undefined;
    let full = !stable || (service === "tasks" && unresolved.size !== 0);
    if (service === "calendar") {
      const options = {
        maxResults: "2500",
        showDeleted: "true",
        singleEvents: "true",
      };
      if (stable) {
        try {
          next = await pages(path, { ...options, syncToken: stable }, read);
        } catch (error) {
          if (!(error instanceof StatusError) || error.status !== 410) {
            throw error;
          }
          full = true;
        }
      }
      if (full) {
        const ago = new Date(+now - 90 * 86400000);
        const horizon = new Date(+now + 365 * 86400000);
        next = await pages(path, {
          ...options,
          timeMin: ago.toISOString(),
          timeMax: horizon.toISOString(),
        }, read);
      }
      if (!next) throw new StatusError(503);
    } else {
      await pages(path, {
        showCompleted: "true",
        showDeleted: "true",
        showHidden: "true",
        maxResults: "100",
        ...(!full && stable ? { updatedMin: stable } : {}),
      }, read);
      next = new Date(+now - 5 * 60_000).toISOString();
    }
    // Google Tasks exposes only one nesting level. Parent rows are persisted first.
    for (const row of delayed) await save("incoming", { ...common, ...row });
    if (full && service === "tasks") {
      const missing = await save("missing", { ...common, seen }) as string[];
      for (const externalId of missing) {
        await save("incoming", { ...common, externalId, deleted: true });
      }
    }
    if (collection.writable) {
      for (const { id: localId } of exports) {
        if (recovered.has(localId)) continue;
        const claim = await save("exports:claim", { ...common, localId }) as {
          state: "send" | "awaiting";
          payload: Row;
          deleted?: boolean;
        } | null;
        if (!claim) continue;
        if (service === "tasks" && claim.state === "awaiting") continue;
        let remote: Row | null = null;
        try {
          if (service === "calendar") {
            const id = "dm" + localId.replaceAll("-", "");
            const itemPath = path + "/" + id;
            if (claim.state === "awaiting") {
              try {
                remote = await api(itemPath) as Row;
              } catch (error) {
                if (!(error instanceof StatusError) || error.status !== 404) {
                  throw error;
                }
              }
            }
            if (!remote && !claim.deleted) {
              try {
                remote = await api(path, {}, "POST", {
                  ...eventBody(claim.payload),
                  id,
                }) as Row;
              } catch (error) {
                if (!(error instanceof StatusError) || error.status !== 409) {
                  throw error;
                }
                remote = await api(itemPath) as Row;
              }
            }
          } else {
            const payload = taskBody(claim.payload);
            payload.notes = taskNote(String(payload.notes ?? "")) +
              "\n\n[Daymark sync: " + localId + "]";
            remote = await api(path, {}, "POST", payload) as Row;
          }
        } catch (error) {
          // Provider rejections are explicit. A timeout or 5xx could have created a Task.
          if (
            error instanceof StatusError &&
            [400, 401, 403, 404, 429].includes(error.status)
          ) {
            await save("exports:release", { ...common, localId });
          }
          throw error;
        }
        if (remote) {
          const mapped = mapper(remote, collection);
          if (!mapped.deleted) {
            await save("exports:confirm", { ...common, ...mapped, localId });
          }
        }
      }
      const pending = await save("pending", common) as Row[];
      for (const row of pending) {
        const externalId = String(row.external_id);
        if (checked.has(`${collection.id}/${externalId}`)) continue;
        const payload = row.payload as Row;
        const writePath = `${path}/${enc(externalId)}`;
        const source = row.remote_snapshot as Row | null;
        const shape = service === "calendar" ? eventBody : taskBody;
        const deleted = !!row.deleted_at;
        let updated: Row | null = null;
        try {
          if (service === "tasks" && !deleted && !source) continue;
          if (service === "tasks") {
            // Confirm the remote state immediately before writing an endpoint without reliable If-Match.
            const remote = await api(writePath) as Row;
            if (String(remote.etag ?? "") !== row.etag) {
              await save("incoming", {
                ...common,
                ...mapTask(remote, collection),
              });
              continue;
            }
          }
          if (deleted) {
            await api(
              writePath,
              {},
              "DELETE",
              undefined,
              service === "calendar" ? String(row.etag) : undefined,
            );
          } else if (
            source &&
            JSON.stringify(shape(source)) === JSON.stringify(shape(payload))
          ) {
            await save("pushed", {
              ...common,
              externalId,
              version: row.version,
              etag: row.etag,
              payload: source,
              deleted: false,
            });
            continue;
          } else {
            updated = await api(
              writePath,
              {},
              "PATCH",
              shape(payload),
              service === "calendar" ? String(row.etag) : undefined,
            ) as Row;
          }
        } catch (error) {
          if (
            !(error instanceof StatusError) ||
            ![404, 410, 412].includes(error.status)
          ) throw error;
          if (error.status === 412) {
            const remote = await api(writePath) as Row;
            await save("incoming", {
              ...common,
              ...mapper(remote, collection),
            });
          } else {
            await save("incoming", { ...common, externalId, deleted: true });
          }
          continue;
        }
        checked.add(`${collection.id}/${externalId}`);
        const mapped = updated ? mapper(updated, collection) : null;
        if (mapped?.payload && payload.parentId) {
          mapped.payload.parentId = payload.parentId;
        }
        await save("pushed", {
          ...common,
          externalId,
          version: row.version,
          etag: mapped?.etag ?? row.etag,
          deleted,
          payload: mapped?.payload,
        });
      }
    }
    await save("checkpoint", {
      ...common,
      cursor: next,
      label: collection.label,
      writable: collection.writable,
    });
  }
}
