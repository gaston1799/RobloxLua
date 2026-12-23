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
      else if (!u.searchParams.has("cursor")) body = { data: [{ id: "11111111-1111-4111-8111-111111111111", vipServerId: 42, name: "A", owner: { id: 1, name: "owner" }, playing: 0, accessCode: "never-send" }], nextPageCursor: "next" };
      else body = { data: [{ vipServerId: 43, name: "B", owner: { id: 2, type: "Group" }, playing: 7, accessCode: "never-send" }, { vipServerId: 44, name: "C", playing: -3 }], nextPageCursor: null };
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
  assert.equal(result.submitted, 3);
  const posted = x.calls.find(c => c.url.endsWith("/private-servers") && c.options.method === "POST");
  assert.deepEqual(JSON.parse(posted.options.body), {
    user_id: "1", place: 5712833750, complete: true,
    servers: [{ id: "42", name: "A", owner_id: "1", job_id: "11111111-1111-4111-8111-111111111111", playing: 0 }, { id: "43", name: "B", playing: 7 }, { id: "44", name: "C" }],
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

function launchSetup(overrides = {}) {
  const initial = { teamToken: "local-key", lastLaunch: overrides.lastLaunch };
  const actions = [];
  const leader = { ready: true, place: 5712833750, job: "current-job", debug: { privateTest: true, launchPrivate: "42" } };
  const state = { all_present: true, roster: { leader: "1" }, leader_location: leader, ...overrides.state };
  const event = { addListener() {} };
  const chrome = {
    storage: { local: { async get(keys) { return Object.fromEntries(keys.map(k => [k, initial[k]])); }, async set(v) { Object.assign(initial, v); } } },
    alarms: { create() {}, onAlarm: event },
    runtime: { onInstalled: event, onStartup: event, onMessage: event },
    tabs: { async create(o) { actions.push({type:"create", options:o}); return {id:5}; }, async get() { return {status:"complete"}; }, async remove(id) { actions.push({type:"remove", id}); } },
    scripting: { async executeScript(o) { actions.push({type:"execute", args:o.args}); return [{result:{ok:false, stage:"simulated"}}]; } },
  };
  const fetch = async (url, options) => ({ok:true, status:200, async json() { return state; }});
  const context = { chrome, fetch, URL, Date, Map, Set, String, Number, Error, Object, Promise, setTimeout };
  vm.runInNewContext(source + "\nglobalThis.__maybe = maybeLaunch;", context);
  const result = {ok:true, account:"1", common:{complete:true, servers:[{id:"42", job_id:null}]}, ...overrides.result};
  return {run:()=>context.__maybe(result),actions,initial};
}

test("only the leader can launch the selected server after all accounts are present", async () => {
  const x = launchSetup();
  await x.run();
  assert.deepEqual(x.actions.map(a=>a.type), ["create","execute","remove"]);
  assert.deepEqual(Array.from(x.actions[1].args), ["42", 5712833750, "1"]);
  await x.run();
  assert.equal(x.actions.length, 3, "repeated requests are throttled");
});
for (const [label, options] of [
  ["missing team", {state:{all_present:false}}],
  ["wrong account", {result:{account:"2"}}],
  ["no test request", {state:{leader_location:{ready:true,place:5712833750,debug:{privateTest:false,launchPrivate:"42"}}}}],
  ["different selected server", {result:{common:{complete:true,servers:[{id:"43"}]}}}],
  ["incomplete lists", {result:{common:{complete:false,servers:[]}}}],
  ["already in target", {result:{common:{complete:true,servers:[{id:"42",job_id:"current-job"}]}}}],
]) test(`${label} must never start Roblox`, async()=>{
  const x=launchSetup(options); await x.run(); assert.equal(x.actions.length,0);
});

function pageSetup(mode = "ok") {
  const actions=[];
  const headers = values => ({get(name) {return values[name] || null;}});
  let authCalls=0;
  const fetch=async (url, options)=>{
    url=String(url);
    if(url.includes("users.roblox.com")) return {ok:true,status:200,async json(){return {id:mode==="wrong-user"?2:1}}};
    if(url.includes("games.roblox.com")) return {ok:true,status:200,async json(){return {data:mode==="no-access"?[]:[{vipServerId:42,accessCode:"fake-code"}],nextPageCursor:null}}};
    authCalls++;
    if(mode==="auth-denied") return {ok:false,status:403,headers:headers({})};
    if(authCalls===1) return {ok:false,status:403,headers:headers({"x-csrf-token":"fake-csrf"})};
    return {ok:true,status:200,headers:headers({"rbx-authentication-ticket":"fake-ticket"})};
  };
  const document={createElement(){return {hidden:false,setAttribute(name,value){actions.push({name,value})},remove(){}}},body:{appendChild(){}}};
  const event={addListener(){}};
  const context={fetch,document,URL,Date,Set,String,Number,Error,Object,Promise,setTimeout(){},chrome:{runtime:{onInstalled:event,onStartup:event,onMessage:event},alarms:{onAlarm:event}}};
  vm.runInNewContext(source+"\nglobalThis.__page=launchOnRobloxPage;",context);
  return {run:()=>context.__page("42",5712833750,"1"),actions};
}
test("page launcher uses a fresh ticket locally and builds private-server protocol",async()=>{
 const x=pageSetup(); const result=await x.run(); assert.equal(result.ok,true,JSON.stringify(result)); assert.equal(x.actions.length,1);
 const protocol=x.actions[0].value; assert.ok(protocol.startsWith("roblox-player:")); assert.ok(protocol.includes("fake-ticket"));
 assert.ok(decodeURIComponent(protocol).includes("accessCode=fake-code")); assert.ok(!JSON.stringify(result).includes("fake-"));
});
for(const mode of ["wrong-user","no-access","auth-denied"]) test(`${mode} is rejected before handoff`,async()=>{
 const x=pageSetup(mode); const result=await x.run(); assert.equal(result.ok,false); assert.equal(x.actions.length,0);
});

