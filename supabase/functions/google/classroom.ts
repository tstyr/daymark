import { json, type Row, type Save, StatusError } from "./provider.ts";

const root = "https://classroom.googleapis.com/v1";
const drive = "https://www.googleapis.com/drive/v3/files";
const maxPdfSize = 20 * 1024 * 1024;

async function list(
  path: string,
  key: string,
  parameters: Record<string, string>,
  headers: HeadersInit,
): Promise<Row[]> {
  const rows: Row[] = [];
  const query = new URLSearchParams({ pageSize: "100", ...parameters });
  for (let page = 0; page < 100; page++) {
    const response = await json(
      await fetch(`${root}/${path}?${query}`, {
        headers,
        signal: AbortSignal.timeout(12_000),
      }),
    ) as Record<string, unknown>;
    const items = response[key];
    if (Array.isArray(items)) rows.push(...items);
    if (typeof response.nextPageToken !== "string" || !response.nextPageToken) {
      return rows;
    }
    query.set("pageToken", response.nextPageToken);
  }
  throw new StatusError(503);
}

function googleLink(value: unknown, hosts: string[]): string | undefined {
  if (typeof value !== "string" || value.length > 2048) return;
  const url = URL.parse(value);
  if (
    url?.protocol === "https:" && !url.username && !url.password &&
    hosts.includes(url.hostname)
  ) return url.href;
}

function due(work: Row) {
  const date = work.dueDate as Row | undefined;
  if (
    !date || typeof date.year !== "number" ||
    typeof date.month !== "number" || typeof date.day !== "number"
  ) return {};
  const raw = work.dueTime as Row | undefined;
  const time = new Date(Date.UTC(
    date.year,
    date.month - 1,
    date.day,
    raw ? Number(raw.hours ?? 0) : 23,
    raw ? Number(raw.minutes ?? 0) : 59,
    Number(raw?.seconds ?? 0),
  )).toISOString();
  return { due: time };
}

export function mapAssignment(course: Row, work: Row, submission?: Row) {
  if (
    typeof course.id !== "string" || typeof work.id !== "string" ||
    work.workType !== "ASSIGNMENT" || work.state !== "PUBLISHED"
  ) return;
  const materials = Array.isArray(work.materials) ? work.materials : [];
  const attachments = materials.slice(0, 20).flatMap<Row>((material: Row) => {
    const shared = material.driveFile as { driveFile?: Row } | undefined;
    const file = shared?.driveFile;
    const id = file?.id;
    if (file && typeof id === "string" && /^[\w-]{1,200}$/.test(id)) {
      return [{
        id,
        title: String(file.title || "Google Drive").slice(0, 240),
        url: googleLink(file.alternateLink, [
          "drive.google.com",
          "docs.google.com",
        ]) ?? `https://drive.google.com/open?id=${id}`,
      }];
    }
    const link = (material.link ?? material.youtubeVideo ?? material.form) as
      | Row
      | undefined;
    const url = link &&
        typeof (link.url ?? link.alternateLink ?? link.formUrl) === "string"
      ? URL.parse(String(link.url ?? link.alternateLink ?? link.formUrl))
      : null;
    return url?.protocol === "https:" && !url.username && !url.password &&
        url.href.length <= 2048
      ? [{
        id: undefined,
        title: String(link?.title || url.hostname).slice(0, 240),
        url: url.href,
      }]
      : [];
  });
  const state = String(submission?.state ?? "");
  const done = state === "TURNED_IN" || state === "RETURNED";
  return {
    course: course.id,
    work: work.id,
    payload: {
      title: String(work.title || "Classroom").trim().slice(0, 240) ||
        "Classroom",
      details: String(work.description ?? "").slice(0, 6000),
      classroomCourse: String(course.name || "Google Classroom").slice(0, 240),
      classroomUrl: googleLink(work.alternateLink, ["classroom.google.com"]),
      classroomStatus: state,
      classroomLate: submission?.late === true,
      classroomMaterials: attachments,
      externalId: work.id,
      readOnly: true,
      done,
      ...due(work),
    },
  };
}

export async function importClassroom(accessToken: string, save: Save) {
  const headers = { authorization: `Bearer ${accessToken}` };
  const courses = await list("courses", "courses", {
    studentId: "me",
    courseStates: "ACTIVE",
    fields: "nextPageToken,courses(id,name)",
  }, headers);
  const assignments: NonNullable<ReturnType<typeof mapAssignment>>[] = [];
  for (let offset = 0; offset < courses.length; offset += 5) {
    const batch = await Promise.all(
      courses.slice(offset, offset + 5).map(async (course) => {
        const path = `courses/${
          encodeURIComponent(String(course.id))
        }/courseWork`;
        const [work, submissions] = await Promise.all([
          list(path, "courseWork", {
            courseWorkStates: "PUBLISHED",
            fields:
              "nextPageToken,courseWork(id,title,description,alternateLink,state,workType,dueDate,dueTime,materials)",
          }, headers),
          list(`${path}/-/studentSubmissions`, "studentSubmissions", {
            userId: "me",
            fields: "nextPageToken,studentSubmissions(courseWorkId,state,late)",
          }, headers),
        ]);
        const byWork = new Map(
          submissions.map((row) => [row.courseWorkId, row]),
        );
        return work.flatMap((row) => {
          const assignment = mapAssignment(course, row, byWork.get(row.id));
          return assignment ? [assignment] : [];
        });
      }),
    );
    for (const items of batch) assignments.push(...items);
  }
  const body = { assignments };
  if (new TextEncoder().encode(JSON.stringify(body)).length > 8 * 1024 * 1024) {
    throw new StatusError(413);
  }
  await save("snapshot", body);
}

export async function classroomPdf(file: string, accessToken: string) {
  const headers = { authorization: `Bearer ${accessToken}` };
  const url = `${drive}/${encodeURIComponent(file)}`;
  const response = await fetch(
    `${url}?supportsAllDrives=true&fields=mimeType,size,capabilities(canDownload),trashed`,
    { headers, signal: AbortSignal.timeout(12_000) },
  );
  const metadata = await json(response) as {
    mimeType?: string;
    size?: string;
    trashed?: boolean;
    capabilities?: { canDownload?: boolean };
  };
  if (metadata.trashed || !metadata.capabilities?.canDownload) {
    throw new StatusError(403);
  }
  if (metadata.mimeType !== "application/pdf") throw new StatusError(415);
  const size = Number(metadata.size);
  if (!Number.isSafeInteger(size) || size < 5 || size > maxPdfSize) {
    throw new StatusError(413);
  }
  const download = await fetch(`${url}?supportsAllDrives=true&alt=media`, {
    headers,
    signal: AbortSignal.timeout(45_000),
  });
  if (!download.ok || !download.body) throw new StatusError(download.status);
  let length = 0;
  const limited = download.body.pipeThrough(
    new TransformStream({
      transform(chunk: Uint8Array, controller) {
        length += chunk.byteLength;
        if (length > maxPdfSize) controller.error(new StatusError(413));
        else controller.enqueue(chunk);
      },
    }),
  );
  return new Response(limited, {
    headers: {
      "cache-control": "no-store",
      "content-type": "application/octet-stream",
      "x-content-type-options": "nosniff",
    },
  });
}
