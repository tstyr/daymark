(function () {
  if (!("serviceWorker" in navigator) || !window.isSecureContext) return;
  const base = new URL(document.baseURI);
  const here = new URL(location.href);
  if (here.pathname !== base.pathname && here.pathname !== new URL("index.html", base).pathname) return;
  if (here.searchParams.has("code") || here.searchParams.has("error")) return;
  const ja = navigator.language.startsWith("ja");
  let installPrompt;

  const banner = document.createElement("aside");
  banner.style.cssText = "position:fixed;top:max(8px,env(safe-area-inset-top));right:12px;z-index:10000;display:flex;gap:8px;align-items:center;max-width:calc(100% - 24px);padding:8px 12px;border:1px solid CanvasText;border-radius:10px;background:Canvas;color:CanvasText;font:14px system-ui";
  function show(text, action, onClick) {
    const message = document.createElement("span");
    message.textContent = text;
    message.setAttribute("role", "status");
    const button = document.createElement("button");
    button.type = "button";
    button.textContent = action;
    button.onclick = onClick;
    banner.replaceChildren(message, button);
    if (!banner.isConnected) document.body.append(banner);
  }

  addEventListener("beforeinstallprompt", (event) => {
    event.preventDefault();
    installPrompt = event;
    if (banner.isConnected) return;
    show("Daymark", ja ? "インストール" : "Install", async () => {
      const prompt = installPrompt;
      installPrompt = null;
      banner.remove();
      if (prompt) await prompt.prompt();
    });
  });
  addEventListener("appinstalled", () => {
    installPrompt = null;
    banner.remove();
  });

  navigator.serviceWorker.register(new URL("service-worker.js", base), {
    scope: base.pathname, updateViaCache: "none",
  }).then((registration) => {
    function updateReady() {
      show(ja ? "更新できます。Daymarkのタブやウィンドウをすべて閉じてから開き直してください。" :
        "An update is ready. Close all Daymark tabs and windows, then reopen the app.",
        ja ? "閉じる" : "Dismiss", () => banner.remove());
    }
    if (registration.waiting && navigator.serviceWorker.controller) updateReady();
    registration.addEventListener("updatefound", () => {
      const worker = registration.installing;
      if (!worker) return;
      worker.addEventListener("statechange", () => {
        if (worker.state === "installed" && navigator.serviceWorker.controller) updateReady();
      });
    });
  }).catch(() => {
    // A build without its validated asset index still runs online.
  });
})();
