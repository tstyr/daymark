import { readClassroom } from "./classroom-dom.mjs";

const period = 15;
const alarmName = "daymark-classroom-sync";
const endpoint = "https://daymark.hakaa.dev/functions/v1/google/browser-import";
const googleClassroom = "https://classroom.google.com";
const todoPath = /^\/(?:u\/\d+\/)?a\/not-turned-in\/all\/?$/;
const assignmentPath = /^\/(?:u\/\d+\/)?c\/[\w-]+\/(?:a|sa|mc)\/[\w-]+\/details$/;
const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

const ready = chrome.storage.local.setAccessLevel({ accessLevel: "TRUSTED_CONTEXTS" });
const target = (raw, pattern) => {
  try {
    const url = new URL(raw);
    return url.origin === googleClassroom && pattern.test(url.pathname)
      ? url.origin + url.pathname.replace(/\/$/, "")
      : null;
  } catch {
    return null;
  }
};

async function ensureSchedule() {
  await ready;
  if (!await chrome.alarms.get(alarmName)) {
    await chrome.alarms.create(alarmName, { periodInMinutes: period });
  }
}

chrome.runtime.onInstalled.addListener(() => void ensureSchedule());
chrome.runtime.onStartup.addListener(() => void ensureSchedule());
chrome.alarms.onAlarm.addListener(({ name }) => {
  if (name === alarmName) void run();
});

async function readInBackground(url, mode) {
  const tab = await chrome.tabs.create({ url, active: false });
  const pattern = mode === "list" ? todoPath : assignmentPath;
  try {
    for (let attempt = 0; attempt < 25; attempt++) {
      const current = await chrome.tabs.get(tab.id);
      const loaded = target(current.url, pattern);
      if (current.status === "complete" && !loaded) return { status: "sign-in" };
      if (loaded && (current.status === "complete" || (mode === "detail" && attempt >= 5))) {
        const result = await readTab(tab.id, mode);
        if (mode === "detail" && result.status === "date-unavailable") {
          // Classroom can defer rendering the assignment until the tab is selected.
          return await readSelectedDetail(tab);
        }
        return result;
      }
      await delay(400);
    }
    return mode === "detail" ? await readSelectedDetail(tab) : { status: "page-unavailable" };
  } finally {
    await chrome.tabs.remove(tab.id).catch(() => {});
  }
}

async function readSelectedDetail(tab) {
  const [previous] = await chrome.tabs.query({ windowId: tab.windowId, active: true });
  await chrome.tabs.update(tab.id, { active: true });
  try {
    return await readTab(tab.id, "detail");
  } finally {
    const current = await chrome.tabs.get(tab.id).catch(() => null);
    if (current?.active && previous && previous.id !== tab.id) {
      await chrome.tabs.update(previous.id, { active: true }).catch(() => {});
    }
  }
}

async function readTab(tabId, mode) {
  const [answer] = await chrome.scripting.executeScript({
    target: { tabId },
    func: readClassroom,
    args: [mode],
    world: "ISOLATED",
  });
  return answer?.result ?? { status: "page-unavailable" };
}

let running = null;

function run() {
  if (!running) running = sync().finally(() => { running = null; });
  return running;
}

async function sync() {
  await ensureSchedule();
  const { token, source, cursor = 0 } = await chrome.storage.local.get(["token", "source", "cursor"]);
  const finish = async (status, details = {}) => {
    const last = { status, ...details, at: Date.now() };
    await chrome.storage.local.set({ last });
    return last;
  };
  if (!token) return finish("unpaired");
  if (!source) return finish("choose-todo");
  const browserTabs = await chrome.tabs.query({ url: "https://classroom.google.com/*" });
  const sourceTab = browserTabs.find((tab) => target(tab.url, todoPath) === source);
  if (!sourceTab) {
    return finish("todo-closed");
  }
  try {
    let list = await readInBackground(source, "list");
    if (list.status === "list-unavailable") list = await readTab(sourceTab.id, "list");
    if (list.status !== "ok") return finish(list.status);
    const items = [];
    const urls = list.urls.sort();
    const offset = cursor < urls.length ? cursor : 0;
    const batch = urls.slice(offset, offset + 50);
    const until = Date.now() + 90_000;
    let checked = 0;
    let unread = 0;
    for (const candidate of batch) {
      const url = target(candidate, assignmentPath);
      if (!url) continue;
      const detail = await readInBackground(url, "detail");
      if (detail.status === "sign-in") return finish(detail.status);
      if (detail.status === "ok") items.push(detail.item);
      else if (detail.status !== "no-deadline") unread++;
      checked++;
      if (Date.now() >= until) break;
    }
    const next = offset + checked;
    const advance = () => chrome.storage.local.set({ cursor: next < urls.length ? next : 0 });
    if (unread && !items.length) {
      await advance();
      return finish("date-unavailable", { unread });
    }
    const current = await chrome.storage.local.get(["token", "source"]);
    if (current.token !== token || current.source !== source) return { status: "choose-todo" };
    const response = await fetch(endpoint, {
      method: "POST",
      headers: { authorization: "Bearer " + token, "content-type": "application/json" },
      body: JSON.stringify({ items }),
      credentials: "omit",
      redirect: "error",
      signal: AbortSignal.timeout(20_000),
    });
    if (response.status === 401) return finish("reconnect");
    if (response.status === 429) return finish("rate");
    if (!response.ok) return finish("send-failed");
    const report = await response.json();
    await advance();
    return finish("ok", { added: report.added, updated: report.updated, received: report.received, unread, incomplete: list.incomplete || checked < urls.length });
  } catch {
    return finish("unavailable");
  }
}

chrome.runtime.onMessage.addListener((message, sender, respond) => {
  if (sender.id !== chrome.runtime.id || sender.url !== chrome.runtime.getURL("popup.html")) return false;
  (async () => {
    await ready;
    if (message.action === "pair") {
      if (!/^[\w-]{43}$/.test(message.code)) return { status: "invalid-code" };
      await chrome.storage.local.set({ token: message.code, last: null, cursor: 0 });
      return { status: "paired" };
    }
    if (message.action === "source") {
      const tab = (await chrome.tabs.query({ active: true, currentWindow: true }))[0];
      const source = target(tab?.url, todoPath);
      if (!source) return { status: "choose-todo" };
      await chrome.storage.local.set({ source, cursor: 0 });
      return run();
    }
    if (message.action === "sync") return run();
    if (message.action === "forget") {
      await chrome.storage.local.remove(["token", "source", "last", "cursor"]);
      return { status: "unpaired" };
    }
    const { token, source, last } = await chrome.storage.local.get(["token", "source", "last"]);
    return { status: "ready", paired: Boolean(token), hasSource: Boolean(source), last };
  })().then(respond, () => respond({ status: "unavailable" }));
  return true;
});
