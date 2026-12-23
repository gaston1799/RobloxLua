const status = document.getElementById("status");
const list = document.getElementById("servers");
const key = document.getElementById("key");
const save = document.getElementById("save");
const sync = document.getElementById("sync");

function render(result) {
  list.replaceChildren();
  if (!result) { status.textContent = "Enter the team key, then sync."; return; }
  if (!result.ok) { status.textContent = result.message; return; }
  const common = result.common;
  const when = new Date(result.checkedAt).toLocaleTimeString();
  if (!common.complete) {
    status.textContent = `Account ${result.account} synced at ${when}. Waiting for team lists (${common.received}/${common.expected}).`;
    return;
  }
  status.textContent = `Account ${result.account} synced at ${when}. Shared servers: ${common.servers.length}.`;
  for (const server of common.servers) {
    const item = document.createElement("li");
    const label = server.id === common.preferred_id ? "Preferred — " : server.team_owned ? "Team-owned — " : "";
    const notes = [];
    if (server.team_live) notes.push("team live");
    if (typeof server.playing === "number") notes.push(`${server.playing} playing`);
    const detail = notes.length ? ` — ${notes.join(", ")}` : "";
    item.textContent = `${label}${server.name} (${server.id})${detail}`;
    list.appendChild(item);
  }
}

async function doSync() {
  save.disabled = true;
  sync.disabled = true;
  status.textContent = "Checking Roblox and the team coordinator…";
  try { render(await chrome.runtime.sendMessage({ type: "sync" })); }
  catch { render({ ok: false, message: "Could not reach the extension background worker." }); }
  finally { save.disabled = false; sync.disabled = false; }
}
save.addEventListener("click", async () => {
  if (key.value) await chrome.storage.local.set({ teamToken: key.value.trim() });
  key.value = "";
  await doSync();
});
sync.addEventListener("click", doSync);
chrome.storage.local.get("lastStatus").then(saved => render(saved.lastStatus));

chrome.storage.local.get("lastLaunchStatus").then(saved => {
  const entry = saved.lastLaunchStatus;
  if (!entry) return;
  const note = document.createElement("p");
  note.textContent = `Last launch: ${entry.stage} at ${new Date(entry.checkedAt).toLocaleTimeString()}`;
  document.body.appendChild(note);
});
