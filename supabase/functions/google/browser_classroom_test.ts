import { normalizeBrowserAssignments } from "./browser_classroom.ts";
import { StatusError } from "./provider.ts";

const assignment = {
  title: "Synthetic classwork",
  day: "2026-12-06",
  due: "2026-12-06T14:59:00.000Z",
  url: "https://classroom.google.com/c/course/a/work/details",
};

Deno.test("browser and manual imports identify the same assignment", async () => {
  const [row, duplicate] = await normalizeBrowserAssignments([
    assignment,
    { ...assignment, day: "2026-12-07", due: null },
  ]);
  if (
    duplicate || row.id !== "040a96f8-29e8-503c-b2de-490815632916" ||
    row.day !== "2026-12-07" || row.due !== null
  ) {
    throw new Error("Expected one assignment with the updated deadline");
  }
});

Deno.test("browser import rejects invalid deadlines and outside links", async () => {
  for (
    const fields of [
      { url: "https://example.com/c/course/a/work/details" },
      { url: assignment.url + "?account=1" },
      { day: "2026-02-30" },
      { due: "2026-12-19T14:59:00.000Z" },
    ]
  ) {
    try {
      await normalizeBrowserAssignments([{ ...assignment, ...fields }]);
    } catch (error) {
      if (error instanceof StatusError) continue;
      throw error;
    }
    throw new Error("Invalid assignment was accepted");
  }
});
