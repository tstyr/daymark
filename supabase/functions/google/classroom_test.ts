import { classroomPdf, importClassroom, mapAssignment } from "./classroom.ts";
import { hasGrantedScopes, StatusError } from "./provider.ts";

function equal(actual: unknown, expected: unknown) {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(
      `Expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`,
    );
  }
}

const course = { id: "course", name: "数学" };
const assignment = {
  id: "work",
  title: "練習問題",
  state: "PUBLISHED",
  workType: "ASSIGNMENT",
  dueDate: { year: 2026, month: 12, day: 3 },
  dueTime: { hours: 14, minutes: 59 },
  alternateLink: "https://classroom.google.com/a/example",
  materials: [
    { driveFile: { driveFile: { id: "print", title: "問題.pdf" } } },
    { link: { url: "https://example.com/guide", title: "資料" } },
    { link: { url: "javascript:alert(1)" } },
  ],
};

Deno.test("Google's Classroom scope alias retains both read-only permissions", () => {
  const coursework =
    "https://www.googleapis.com/auth/classroom.student-submissions.me.readonly";
  const courses = "https://www.googleapis.com/auth/classroom.courses.readonly";
  equal(hasGrantedScopes("classroom", `${coursework} ${courses}`), true);
  equal(hasGrantedScopes("classroom", coursework), false);
});

Deno.test("Classroom assignments keep UTC deadlines, status and accessible attachment references", () => {
  const result = mapAssignment(course, assignment, {
    state: "RETURNED",
    late: true,
  });
  equal(result?.payload.due, "2026-12-03T14:59:00.000Z");
  equal(result?.payload.classroomStatus, "RETURNED");
  equal(result?.payload.classroomLate, true);
  equal(result?.payload.done, true);
  equal(result?.payload.classroomMaterials.map((file) => file.title), [
    "問題.pdf",
    "資料",
  ]);
  equal(mapAssignment(course, { ...assignment, state: "DRAFT" }), undefined);
  equal(
    mapAssignment(course, { ...assignment, dueTime: undefined })?.payload.due,
    "2026-12-03T23:59:00.000Z",
  );
  equal(mapAssignment(course, assignment)?.payload.classroomStatus, "");
});

Deno.test("Classroom imports all course pages and commits only a complete snapshot", async () => {
  const actual = globalThis.fetch;
  let externalFailure = false;
  let snapshots = 0;
  globalThis.fetch = (input) => {
    const url = new URL(String(input));
    if (url.pathname === "/v1/courses") {
      equal(url.searchParams.get("studentId"), "me");
      return Promise.resolve(
        Response.json(
          url.searchParams.has("pageToken")
            ? { courses: [course] }
            : { courses: [], nextPageToken: "another" },
        ),
      );
    }
    if (url.pathname.endsWith("/-/studentSubmissions")) {
      equal(url.searchParams.get("userId"), "me");
      return Promise.resolve(
        externalFailure ? new Response(null, { status: 503 }) : Response.json({
          studentSubmissions: [{ courseWorkId: "work", state: "TURNED_IN" }],
        }),
      );
    }
    return Promise.resolve(Response.json({ courseWork: [assignment] }));
  };
  try {
    const save = (action: string, data?: Record<string, unknown>) => {
      snapshots++;
      equal(action, "snapshot");
      equal(
        (data?.assignments as { payload: { classroomStatus: string } }[])[0]
          .payload.classroomStatus,
        "TURNED_IN",
      );
      return Promise.resolve(null);
    };
    await importClassroom("test-token", save);
    externalFailure = true;
    try {
      await importClassroom("test-token", save);
      throw new Error("Expected API failure");
    } catch (error) {
      if (!(error instanceof StatusError) || error.status !== 503) throw error;
    }
    equal(snapshots, 1);
  } finally {
    globalThis.fetch = actual;
  }
});

Deno.test("Classroom PDF preview checks the Google MIME type before streaming", async () => {
  const actual = globalThis.fetch;
  let mime = "application/pdf";
  let downloads = 0;
  globalThis.fetch = (input) => {
    if (new URL(String(input)).searchParams.get("alt") === "media") {
      downloads++;
      return Promise.resolve(new Response("%PDF-1.0"));
    }
    return Promise.resolve(
      Response.json({
        mimeType: mime,
        size: "8",
        capabilities: { canDownload: true },
      }),
    );
  };
  try {
    const preview = await classroomPdf("print", "test-token");
    equal(await preview.text(), "%PDF-1.0");
    equal(preview.headers.get("cache-control"), "no-store");
    mime = "text/html";
    try {
      await classroomPdf("print", "test-token");
      throw new Error("Expected a rejected file type");
    } catch (error) {
      if (!(error instanceof StatusError) || error.status !== 415) throw error;
    }
    equal(downloads, 1);
  } finally {
    globalThis.fetch = actual;
  }
});
