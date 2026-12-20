const PLACE = 5712833750;
const COORDINATOR = "http://192.168.7.93:18765";
const ALARM = "wip-private-server-sync";

async function getJson(url, options = {}) {
  const response = await fetch(url, { ...options, cache: "no-store" });
  if (!response.ok) throw new Error(`Request to ${new URL(url).hostname} failed (${response.status})`);
  return response.json();
}

function lanOptions(token, body) {
  return {
    method: body ? "POST" : "GET",
    credentials: "omit",
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    ...(body ? { body: JSON.stringify(body) } : {}),
  };
}

async function invalidate(token, uid) {
  if (!uid) return;
  try {
    await getJson(`${COORDINATOR}/private-servers/invalidate`, lanOptions(token, { user_id: uid, place: PLACE }));
  } catch { /* The coordinator may be offline. Existing data expires. */ }
}

async function sync() {
  const saved = await chrome.storage.local.get(["teamToken", "lastUserId"]);
  const token = saved.teamToken;
  if (!token) throw new Error("Enter the LAN team key first.");
  let userId = saved.lastUserId;
  try {
    const user = await getJson("https://users.roblox.com/v1/users/authenticated", { credentials: "include" });
    if (!Number.isSafeInteger(user.id) || user.id <= 0) throw new Error("Roblox returned an invalid account ID.");
    userId = String(user.id);
    if (saved.lastUserId && saved.lastUserId !== userId) await invalidate(token, saved.lastUserId);
    await chrome.storage.local.set({ lastUserId: userId });
    const state = await getJson(`${COORDINATOR}/state`, lanOptions(token));
    if (!Object.prototype.hasOwnProperty.call(state.roster?.members || {}, userId)) {
      throw new Error("The signed-in Roblox account is not in the published team roster.");
    }
    const servers = new Map();
    let cursor = null;
    const visited = new Set();
    let complete = false;
    for (let page = 0; page < 100; page++) {
      const url = new URL(`https://games.roblox.com/v1/games/${PLACE}/private-servers`);
      url.searchParams.set("limit", "100");
      if (cursor) url.searchParams.set("cursor", cursor);
      const result = await getJson(url.href, { credentials: "include" });
      if (!Array.isArray(result.data) || !Object.prototype.hasOwnProperty.call(result, "nextPageCursor")) {
        throw new Error("Roblox returned an unexpected or incomplete server list.");
      }
      for (const row of result.data) {
        const value = row.vipServerId ?? row.privateServerId ?? row.id;
        if ((typeof value === "number" && !Number.isSafeInteger(value)) || !/^\d{1,20}$/.test(String(value)) || /^0+$/.test(String(value))) {
          throw new Error("Roblox did not provide a supported private-server ID.");
        }
        const id = String(value);
        const name = typeof row.name === "string" ? row.name.slice(0, 100) : `Private server ${id}`;
        const entry = { id, name };
        const owner = row.owner;
        const ownerValue = owner && typeof owner === "object" && (!owner.type || String(owner.type).toLowerCase() === "user") ? owner.id : null;
        if ((typeof ownerValue === "string" || (typeof ownerValue === "number" && Number.isSafeInteger(ownerValue)))
            && /^\d{1,20}$/.test(String(ownerValue)) && !/^0+$/.test(String(ownerValue))) {
          entry.owner_id = String(ownerValue);
        }
        servers.set(id, entry);
        if (servers.size > 1000) throw new Error("Private-server list exceeds the supported limit.");
      }
      const next = result.nextPageCursor;
      if (next === null || next === undefined || next === "") { complete = true; break; }
      if (typeof next !== "string" || visited.has(next)) throw new Error("Roblox returned an invalid page cursor.");
      visited.add(next);
      cursor = next;
    }
    if (!complete) throw new Error("Private-server list is incomplete; no list was submitted.");
    // Only stable server IDs, display names and owner IDs are sent to the LAN. Never send
    // the Roblox response itself: it may contain access codes or other data.
    await getJson(`${COORDINATOR}/private-servers`, lanOptions(token, {
      user_id: userId, place: PLACE, complete: true, servers: [...servers.values()],
    }));
    const common = await getJson(`${COORDINATOR}/private-servers?place=${PLACE}`, lanOptions(token));
    const status = { ok: true, account: userId, submitted: servers.size, common, checkedAt: Date.now() };
    await chrome.storage.local.set({ lastStatus: status });
    return status;
  } catch (error) {
    await invalidate(token, userId);
    const status = { ok: false, message: String(error?.message || "Sync failed"), checkedAt: Date.now() };
    await chrome.storage.local.set({ lastStatus: status });
    return status;
  }
}

let currentSync = null;
function runSync() {
  if (!currentSync) currentSync = sync().finally(() => { currentSync = null; });
  return currentSync;
}
chrome.runtime.onInstalled.addListener(() => chrome.alarms.create(ALARM, { periodInMinutes: 5 }));
chrome.runtime.onStartup.addListener(() => chrome.alarms.create(ALARM, { periodInMinutes: 5 }));
chrome.alarms.onAlarm.addListener(alarm => { if (alarm.name === ALARM) runSync().catch(() => {}); });
chrome.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  if (message?.type !== "sync") return;
  runSync().then(sendResponse, error => sendResponse({ ok: false, message: String(error?.message || "Sync failed") }));
  return true;
});
