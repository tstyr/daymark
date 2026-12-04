import { type Row, StatusError } from "./provider.ts";

export const extensionOrigin =
  "chrome-extension://nbblnhoeamcoiofecnnnommkpgjpmgai";
const classroomUrl =
  /^https:\/\/classroom\.google\.com\/c\/[\w-]+\/(?:a|sa|mc)\/[\w-]+\/details$/;
const dayPattern = /^20\d\d-\d\d-\d\d$/;
const utcPattern = /^20\d\d-\d\d-\d\dT\d\d:\d\d:\d\d\.\d\d\dZ$/;

async function assignmentId(url: string) {
  const namespace = new Uint8Array([
    0x6b,
    0xa7,
    0xb8,
    0x11,
    0x9d,
    0xad,
    0x11,
    0xd1,
    0x80,
    0xb4,
    0x00,
    0xc0,
    0x4f,
    0xd4,
    0x30,
    0xc8,
  ]);
  const name = new TextEncoder().encode(`daymark:classroom-import:${url}`);
  const input = new Uint8Array(namespace.length + name.length);
  input.set(namespace);
  input.set(name, namespace.length);
  const hash = new Uint8Array(await crypto.subtle.digest("SHA-1", input));
  hash[6] = (hash[6] & 0x0f) | 0x50;
  hash[8] = (hash[8] & 0x3f) | 0x80;
  const hex = Array.from(
    hash.slice(0, 16),
    (byte) => byte.toString(16).padStart(2, "0"),
  ).join("");
  return [
    hex.slice(0, 8),
    hex.slice(8, 12),
    hex.slice(12, 16),
    hex.slice(16, 20),
    hex.slice(20),
  ].join("-");
}

function timestamp(value: string) {
  const date = new Date(value);
  return Number.isFinite(date.getTime()) ? date.toISOString() : null;
}

export async function normalizeBrowserAssignments(input: unknown) {
  if (!Array.isArray(input) || input.length > 50) throw new StatusError(400);
  const unique = new Map<string, Row>();
  for (const row of input) {
    if (!row || typeof row !== "object") throw new StatusError(400);
    const { url, title, day, due } = row as Row;
    if (
      typeof url !== "string" || url.length > 384 || !classroomUrl.test(url) ||
      typeof title !== "string" || !title.trim() || title.length > 240 ||
      typeof day !== "string" || !dayPattern.test(day) ||
      timestamp(`${day}T00:00:00.000Z`) !== `${day}T00:00:00.000Z` ||
      (due !== null && (typeof due !== "string" || !utcPattern.test(due) ||
        timestamp(due) !== due ||
        Math.abs(Date.parse(due) - Date.parse(day)) > 48 * 3600000))
    ) throw new StatusError(400);
    unique.set(url, {
      id: await assignmentId(url),
      url,
      title: title.trim(),
      day,
      due,
    });
  }
  return [...unique.values()];
}
