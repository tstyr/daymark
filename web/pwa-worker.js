const scope = new URL(self.registration.scope);
const prefix = "daymark-static:" + scope.pathname + ":";
const name = prefix + DAYMARK_PWA.revision;
const resources = new Map(DAYMARK_PWA.assets.map(([path, hash]) => [new URL(path, scope).href, hash]));
const shell = new URL("index.html", scope).href;

self.addEventListener("install", (event) => {
  event.waitUntil((async () => {
    const cache = await caches.open(name);
    const entries = [...resources];
    try {
      for (let offset = 0; offset < entries.length; offset += 4) {
        await Promise.all(entries.slice(offset, offset + 4).map(async ([url, expected]) => {
          const response = await fetch(url, {cache: "reload", credentials: "omit", redirect: "error"});
          if (!response.ok) throw new Error("Static asset unavailable");
          const digest = await crypto.subtle.digest("SHA-256", await response.clone().arrayBuffer());
          const actual = Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
          if (actual !== expected) throw new Error("Static asset revision changed during installation");
          await cache.put(url, response);
        }));
      }
    } catch (error) {
      await caches.delete(name);
      throw error;
    }
  })());
});

self.addEventListener("activate", (event) => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) {
      if (key.startsWith(prefix) && key !== name) await caches.delete(key);
    }
    await self.clients.claim();
  })());
});

self.addEventListener("fetch", (event) => {
  const request = event.request;
  if (request.method !== "GET" || request.headers.has("Authorization")) return;
  const url = new URL(request.url);
  if (url.origin !== scope.origin) return;
  let asset = url.href;
  if (request.mode === "navigate") {
    const start = url.pathname === scope.pathname || url.pathname === new URL(shell).pathname;
    const views = ["today", "tasks", "study", "focus"];
    const recognized = !url.search || (
      [...url.searchParams].length === 1 && views.includes(url.searchParams.get("view"))
    );
    if (!start || !recognized) return;
    asset = shell;
  }
  // The generated allowlist contains only build artifacts. API and OAuth URLs
  // pass through the browser even while the shell is available offline.
  if (!resources.has(asset)) return;
  event.respondWith((async () => {
    const cache = await caches.open(name);
    return (await cache.match(asset)) || fetch(request);
  })());
});
