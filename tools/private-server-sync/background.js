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
        // Player count lets the coordinator prefer an instance with nobody live in it.
        if (Number.isInteger(row.playing) && row.playing >= 0 && row.playing <= 1000) entry.playing = row.playing;
        // A running instance may expose its JobId in row.id. Never forward accessCode.
        if (typeof row.id === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(row.id)
            && !/^00000000-0000-0000-0000-000000000000$/i.test(row.id)) entry.job_id = row.id.toLowerCase();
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

// Runs in the authenticated Roblox page. Sensitive values never leave this page.
async function launchOnRobloxPage(serverId, placeId, expectedUserId) {
  try {
    const accountResponse = await fetch("https://users.roblox.com/v1/users/authenticated", { credentials: "include", cache: "no-store" });
    if (!accountResponse.ok) return { ok: false, stage: "account check", status: accountResponse.status };
    const account = await accountResponse.json();
    if (String(account.id) !== expectedUserId) return { ok: false, stage: "wrong browser account" };
    let cursor = null;
    const seen = new Set();
    let found = null;
    for (let page = 0; page < 100; page++) {
      const url = new URL(`https://games.roblox.com/v1/games/${placeId}/private-servers`);
      url.searchParams.set("limit", "100");
      if (cursor) url.searchParams.set("cursor", cursor);
      const response = await fetch(url, { credentials: "include", cache: "no-store" });
      if (!response.ok) return { ok: false, stage: "server list", status: response.status };
      const data = await response.json();
      if (!Array.isArray(data.data) || !("nextPageCursor" in data)) return { ok: false, stage: "server list schema" };
      const matches = data.data.filter(row => String(row.vipServerId ?? row.privateServerId) === serverId);
      if (matches.length > 1 || (matches.length && found)) return { ok: false, stage: "duplicate server" };
      if (matches.length) found = matches[0];
      cursor = data.nextPageCursor;
      if (!cursor) break;
      if (typeof cursor !== "string" || seen.has(cursor)) return { ok: false, stage: "server list cursor" };
      seen.add(cursor);
      if (page === 99) return { ok: false, stage: "server list incomplete" };
    }
    if (!found || typeof found.accessCode !== "string" || !found.accessCode) return { ok: false, stage: "server access unavailable" };
    const options = { method: "POST", credentials: "include", headers: { "Content-Type": "application/json" } };
    let response = await fetch("https://auth.roblox.com/v1/authentication-ticket/", options);
    if (response.status === 403) {
      const csrf = response.headers.get("x-csrf-token");
      if (!csrf) return { ok: false, stage: "authentication", status: response.status };
      options.headers["x-csrf-token"] = csrf;
      response = await fetch("https://auth.roblox.com/v1/authentication-ticket/", options);
    }
    const ticket = response.headers.get("rbx-authentication-ticket");
    if (!response.ok || !ticket) return { ok: false, stage: "authentication", status: response.status };
    const launch = new URL("https://www.roblox.com/Game/PlaceLauncher.ashx");
    launch.searchParams.set("request", "RequestPrivateGame");
    launch.searchParams.set("placeId", String(placeId));
    launch.searchParams.set("accessCode", found.accessCode);
    launch.searchParams.set("linkCode", "");
    const protocol = `roblox-player:1+launchmode:play+gameinfo:${ticket}+launchtime:${Date.now()}+placelauncherurl:${encodeURIComponent(launch.toString())}+browsertrackerid:0+robloxLocale:en_us+gameLocale:en_us`;
    const frame = document.createElement("iframe");
    frame.hidden = true;
    frame.setAttribute("src", protocol);
    document.body.appendChild(frame);
    setTimeout(() => frame.remove(), 10000);
    return { ok: true, stage: "launcher handed off" };
  } catch { return { ok: false, stage: "browser launch error" }; }
}

async function waitForTab(tabId) {
  for (let i = 0; i < 30; i++) {
    const tab = await chrome.tabs.get(tabId);
    if (tab.status === "complete") return;
    await new Promise(resolve => setTimeout(resolve, 1000));
  }
  throw new Error("Roblox page did not finish loading.");
}

async function maybeLaunch(result) {
  if (!result?.ok || !result.common?.complete) return;
  const saved = await chrome.storage.local.get(["teamToken", "lastLaunch"]);
  const state = await getJson(`${COORDINATOR}/state`, lanOptions(saved.teamToken));
  const leader = state.leader_location;
  const requested = leader?.debug?.launchPrivate;
  const selected = result.common.servers?.[0];
  if (String(state.roster?.leader) !== result.account || state.all_present !== true || !leader?.ready
      || leader.place !== PLACE || leader.debug?.privateTest !== true || !/^\d{1,20}$/.test(String(requested || ""))
      || !selected || selected.id !== requested || selected.job_conflict || (selected.job_id && selected.job_id === leader.job)) return;
  if (saved.lastLaunch?.serverId === requested && Date.now() - saved.lastLaunch.at < 90000) return;
  await chrome.storage.local.set({ lastLaunch: { serverId: requested, at: Date.now() } });
  let tab;
  try {
    tab = await chrome.tabs.create({ url: `https://www.roblox.com/games/${PLACE}/`, active: false });
    await waitForTab(tab.id);
    // Refresh authorization just before executing the launch after page load.
    const current = await getJson(`${COORDINATOR}/state`, lanOptions(saved.teamToken));
    if (current.all_present !== true || String(current.roster?.leader) !== result.account
        || current.leader_location?.place !== PLACE || current.leader_location?.debug?.privateTest !== true
        || current.leader_location?.debug?.launchPrivate !== requested) return;
    const results = await chrome.scripting.executeScript({ target: { tabId: tab.id }, world: "MAIN", func: launchOnRobloxPage, args: [requested, PLACE, result.account] });
    const outcome = results?.[0]?.result || { ok: false, stage: "no launch response" };
    await chrome.storage.local.set({ lastLaunchStatus: { ...outcome, checkedAt: Date.now() } });
    if (outcome.ok) await new Promise(resolve => setTimeout(resolve, 8000));
  } catch { await chrome.storage.local.set({ lastLaunchStatus: { ok: false, stage: "extension launch error", checkedAt: Date.now() } }); }
  finally { if (tab?.id != null) await chrome.tabs.remove(tab.id).catch(() => {}); }
}

let currentSync = null;
function runSync() {
  if (!currentSync) currentSync = sync().finally(() => { currentSync = null; });
  return currentSync;
}
chrome.runtime.onInstalled.addListener(() => chrome.alarms.create(ALARM, { periodInMinutes: 0.5 }));
chrome.runtime.onStartup.addListener(() => chrome.alarms.create(ALARM, { periodInMinutes: 0.5 }));
chrome.alarms.onAlarm.addListener(alarm => { if (alarm.name === ALARM) runSync().then(maybeLaunch).catch(() => {}); });
chrome.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  if (message?.type !== "sync") return;
  runSync().then(sendResponse, error => sendResponse({ ok: false, message: String(error?.message || "Sync failed") }));
  return true;
});
