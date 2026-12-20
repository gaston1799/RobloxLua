const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const path = require("node:path");

const source = fs.readFileSync(path.join(__dirname, "private-server-sync", "background.js"), "utf8");
function setup(scenario = "ok") {
  const state = { teamToken: "local-team-key", lastUserId: "1" };
  const calls = [];
  const event = { addListener() {} };
  const chrome = {
    storage: { local: {
      async get(keys) { return Object.fromEntries(keys.map(key => [key, state[key]])); },
      async set(values) { Object.assign(state, values); },
    } },
    alarms: { create() {}, onAlarm: event },
    runtime: { onInstalled: event, onStartup: event, onMessage: event },
  };
  const fetch = async (url, options) => {
    calls.push({ url, options });
    const u = new URL(url);
    let status = 200, body;
    if (u.hostname === "users.roblox.com") {
      assert.equal(options.credentials, "include");
      status = scenario === "unauthorized" ? 401 : 200;
      body = { id: 1 };
    } else if (u.hostname === "games.roblox.com") {
      assert.equal(options.credentials, "include");
      if (scenario === "unknown-schema") body = { data: [{ id: "not-numeric", accessCode: "never-send" }], nextPageCursor: null };
      else if (scenario === "missing-cursor") body = { data: [{ vipServerId: 42, name: "A" }] };
      else if (!u.searchParams.has("cursor")) body = { data: [{ vipServerId: 42, name: "A", owner: { id: 1, name: "owner" }, accessCode: "never-send" }], nextPageCursor: "next" };
      else body = { data: [{ vipServerId: 43, name: "B", owner: { id: 2, type: "Group" }, accessCode: "never-send" }], nextPageCursor: null };
    } else {
      assert.equal(options.credentials, "omit");
      assert.equal(options.headers.Authorization, "Bearer local-team-key");
      if (u.pathname === "/state") body = { roster: { members: { "1": 0 } } };
      else if (u.pathname === "/private-servers" && options.method === "GET") body = { complete: true, servers: [], received: 1, expected: 1 };
      else body = { ok: true };
    }
    return { ok: status === 200, status, async json() { return body; } };
  };
  const context = { chrome, fetch, URL, Date, Map, Set, String, Number, Error, Object };
  vm.runInNewContext(source + "\nglobalThis.__sync = sync;", context);
  return { sync: context.__sync, calls, state };
}

test("paginates and sends only account, numeric server IDs and names", async () => {
  const x = setup();
  const result = await x.sync();
  assert.equal(result.ok, true);
  assert.equal(result.submitted, 2);
  const posted = x.calls.find(c => c.url.endsWith("/private-servers") && c.options.method === "POST");
  assert.deepEqual(JSON.parse(posted.options.body), {
    user_id: "1", place: 5712833750, complete: true,
    servers: [{ id: "42", name: "A", owner_id: "1" }, { id: "43", name: "B" }],
  });
  assert.ok(!posted.options.body.includes("never-send"));
});

for (const scenario of ["unauthorized", "unknown-schema", "missing-cursor"]) {
  test(`${scenario} invalidates prior results and never submits a partial list`, async () => {
    const x = setup(scenario);
    const result = await x.sync();
    assert.equal(result.ok, false);
    assert.ok(x.calls.some(c => c.url.endsWith("/private-servers/invalidate")));
    assert.ok(!x.calls.some(c => c.url.endsWith("/private-servers") && c.options.method === "POST"));
  });
}
