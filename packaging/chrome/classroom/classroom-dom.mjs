// Chrome runs this function in an isolated world on a rendered page.
export async function readClassroom(mode) {
  const todo = /^\/(?:u\/\d+\/)?a\/not-turned-in\/all\/?$/;
  const detail = /^\/(?:u\/\d+\/)?c\/([\w-]+)\/(a|sa|mc)\/([\w-]+)\/details\/?$/;
  const current = new URL(location.href);
  if (current.origin !== "https://classroom.google.com" ||
      !(mode === "list" ? todo : detail).test(current.pathname)) {
    return { status: "sign-in" };
  }
  const clean = (value) => value?.normalize("NFKC").replace(/\s+/g, " ").trim() ?? "";
  const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
  const headings = /^(今日|今週|次の週|翌週|それ以降|today|this week|next week|later)$/i;
  const headingText = (el) => clean(el.innerText || el.textContent);
  const canonical = (value) => {
    if (!value) return null;
    try {
      const url = new URL(value, current.origin);
      if (url.origin !== current.origin || !detail.test(url.pathname)) return null;
      url.search = "";
      url.hash = "";
      return url.href;
    } catch {
      return null;
    }
  };

  if (mode === "list") {
    // Expand only the dated sections in the extension's background tab.
    const revealed = new Map();
    const expandedLists = new Set();
    for (let attempt = 0; attempt < 15; attempt++) {
      const labels = [...document.querySelectorAll("h2,[role=heading]")]
        .filter((el) => headings.test(headingText(el)));
      const urls = new Set();
      let ready = labels.length >= 3;
      for (const label of labels) {
        const region = label.closest("[data-expandable-region]");
        const header = label.closest("[data-id]");
        if (!region || !header || !region.contains(header)) {
          ready = false;
          continue;
        }
        const toggle = [...header.querySelectorAll("button[aria-expanded],[role=button][aria-expanded]")]
          .find((el) => !el.hasAttribute("aria-controls") || el.getAttribute("aria-controls") === region.id);
        const count = clean(toggle?.getAttribute("aria-label")).match(/\d+$/)?.[0]
          ?? headingText(header).match(/\d+/)?.[0];
        if (count === "0") continue;
        const showAll = [...region.querySelectorAll("button,[role=button]")]
          .find((el) => el.getClientRects().length && /^(すべて表示|すべて見る|view all|see all)$/i.test(headingText(el)));
        if (showAll && !expandedLists.has(showAll)) {
          expandedLists.add(showAll);
          showAll.click();
          ready = false;
          continue;
        }
        const links = new Set();
        for (const el of region.querySelectorAll("a[href],[role=link][data-href],[role=link][data-url]")) {
          const link = canonical(el.getAttribute("href") ?? el.getAttribute("data-href") ?? el.getAttribute("data-url"));
          if (link) links.add(link);
        }
        if (!links.size || (count && links.size < Number(count))) {
          ready = false;
          if (region.getAttribute("data-expanded") !== "true" && toggle?.getAttribute("aria-expanded") !== "true") {
            const last = revealed.get(header);
            if (last === undefined || attempt - last >= 3) {
              revealed.set(header, attempt);
              (last === undefined && toggle ? toggle : header).click();
            }
          }
        }
        for (const link of links) urls.add(link);
      }
      if (ready || (attempt === 14 && urls.size)) {
        return { status: "ok", urls: [...urls], incomplete: !ready };
      }
      await delay(400);
    }
    return { status: "list-unavailable" };
  }

  // The detail page includes the real due time, even when ToDo shows a date only.
  const dueLabel = /^(?:提出期限|期限|due(?: date)?)(?:\s|:)/i;
  for (let attempt = 0; attempt < 24; attempt++) {
    const main = document.querySelector("[detail-view-container-id] [role=main]") ??
      document.querySelector("main,[role=main]") ?? document.body;
    const assignment = main?.querySelector("[data-stream-item-id]") ?? main;
    const heading = assignment?.querySelector("h1,[role=heading][aria-level='1']") ?? main?.querySelector("h1");
    const title = (heading?.textContent || document.title || "")
      .replace(/\s+[-–]\s+(?:Google )?Classroom$/i, "").replace(/\s+/g, " ").trim();
    const metadata = Array.from(assignment?.children ?? [], (el) =>
      clean(Array.from(el.childNodes)
        .filter((node) => node.nodeType === Node.TEXT_NODE)
        .map((node) => node.textContent).join(" ")));
    const lines = (main?.innerText ?? "").split(/\r?\n/).map(clean);
    const line = metadata.find((value) => dueLabel.test(value)) ??
      lines.find((value) => dueLabel.test(value));
    if (line && title && !/^classroom$/i.test(title)) {
      const raw = line.replace(/^(?:提出期限|期限|due(?: date)?)(?:\s|:)+/i, "");
      if (/^(期限なし|なし|no due date|none)$/i.test(raw)) return { status: "no-deadline" };
      const ja = /(?:(20\d{2})年\s*)?(\d{1,2})月\s*(\d{1,2})日/.exec(raw);
      const iso = /\b(20\d{2})[-/](\d{1,2})[-/](\d{1,2})\b/.exec(raw);
      const relative = /^(今日|本日|明日|today\b|tomorrow\b)/i.exec(raw);
      let year, month, day;
      const now = new Date();
      if (relative) {
        const tomorrow = /^(明日|tomorrow)$/i.test(relative[1]);
        const date = new Date(now.getFullYear(), now.getMonth(), now.getDate() + Number(tomorrow));
        year = date.getFullYear();
        month = date.getMonth() + 1;
        day = date.getDate();
      } else if (ja || iso) {
        const match = ja ?? iso;
        year = match[1] ? Number(match[1]) : now.getFullYear();
        month = Number(match[2]);
        day = Number(match[3]);
        if (!match[1] && new Date(year, month - 1, day).getTime() < now.getTime() - 15552000000) year++;
      } else {
        return { status: "date-unavailable" };
      }
      const clock = /(午前|午後)?\s*(\d{1,2}):(\d{2})\s*(AM|PM)?/i.exec(raw);
      let hours = Number(clock?.[2] ?? 0);
      const minutes = Number(clock?.[3] ?? 0);
      if (clock?.[1] || clock?.[4]) {
        const afternoon = /^(午後|PM)$/i.test(clock[1] ?? clock[4]);
        if (hours < 1 || hours > 12) return { status: "date-unavailable" };
        hours = hours % 12 + (afternoon ? 12 : 0);
      }
      const local = new Date(year, month - 1, day, hours, minutes);
      if (local.getMonth() + 1 !== month || local.getDate() !== day ||
          hours > 23 || minutes > 59) return { status: "date-unavailable" };
      const pad = (value) => String(value).padStart(2, "0");
      const match = detail.exec(current.pathname);
      const url = `${current.origin}/c/${match[1]}/${match[2]}/${match[3]}/details`;
      return {
        status: "ok",
        item: { title: title.slice(0, 240), url, day: `${year}-${pad(month)}-${pad(day)}`, due: clock ? local.toISOString() : null },
      };
    }
    if (lines.some((value) => /^(期限なし|no due date)$/i.test(value))) return { status: "no-deadline" };
    await delay(350);
  }
  return { status: "date-unavailable" };
}
