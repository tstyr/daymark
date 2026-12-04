const pair = document.querySelector("#pair");
const status = document.querySelector("#status");
const source = document.querySelector("#source");
const sync = document.querySelector("#sync");
const forget = document.querySelector("#forget");
const labels = {
  unpaired: "Daymark の「設定 → アカウントと同期」で発行したコードを入力してください。",
  paired: "Classroom の ToDo で「割り当て済み」を開き、同期元に設定してください。",
  "invalid-code": "Daymark から発行した 43 文字のコードを入力してください。",
  "choose-todo": "Classroom の ToDo で「割り当て済み」を開いてください。",
  "todo-closed": "同期元に設定した Classroom の ToDo タブを開いてください。",
  "sign-in": "Classroom のタブで学校アカウントのログインを確認してください。",
  reconnect: "Daymark の接続コードを発行し直してください。",
  rate: "直前の同期が済んでいます。少し待つと再試行できます。",
  "list-unavailable": "ToDo から課題リンクを確認できませんでした。",
  "date-unavailable": "Classroom の課題の締切を確認できませんでした。",
  "send-failed": "Daymark への送信に失敗しました。",
  unavailable: "Classroom または Daymark に接続できませんでした。",
};

function show(value) {
  if (value.status === "ok") {
    const date = new Date(value.at).toLocaleString("ja-JP");
    const incomplete = value.unread || value.incomplete;
    status.textContent = `${date} · 確認 ${value.received} 件、追加 ${value.added} 件、更新 ${value.updated} 件${incomplete ? "（一部未確認）" : ""}`;
  } else {
    status.textContent = labels[value.status] ?? "Classroom の ToDo を開いている間、15 分ごとに確認します。";
  }
}

async function refresh() {
  const value = await chrome.runtime.sendMessage({ action: "status" });
  pair.hidden = value.paired === true && value.last?.status !== "reconnect";
  source.disabled = !value.paired;
  sync.disabled = !value.paired || !value.hasSource;
  forget.hidden = !value.paired;
  show(value.last ?? { status: value.paired ? (value.hasSource ? "ready" : "paired") : "unpaired" });
}

async function act(message) {
  status.textContent = "処理中…";
  source.disabled = sync.disabled = true;
  try {
    const response = await chrome.runtime.sendMessage(message);
    await refresh();
    show(response);
  } catch {
    show({ status: "unavailable" });
  }
}

pair.addEventListener("submit", async (event) => {
  event.preventDefault();
  const input = pair.elements.code;
  const code = input.value.trim();
  input.value = "";
  await act({ action: "pair", code });
});
source.addEventListener("click", () => void act({ action: "source" }));
sync.addEventListener("click", () => void act({ action: "sync" }));
forget.addEventListener("click", () => void act({ action: "forget" }));
await refresh().catch(() => show({ status: "unavailable" }));
