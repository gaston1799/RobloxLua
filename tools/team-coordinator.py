"""Small LAN rendezvous for the WIP Roblox team. Set WIP_TEAM_TOKEN before launch."""
import argparse
import hmac
import json
import math
import os
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

TOKEN = os.environ.get("WIP_TEAM_TOKEN", "")
STATE_FILE = Path(__file__).with_name("team-roster.json")
EXTENSION_ZIP = Path(__file__).with_name("private-server-sync.zip")
LOCK = threading.RLock()
roster = {"leader": None, "members": {}}
presence = {}
private_lists = {}  # (place, user id) -> complete, temporary list; never contains auth cookies
PRIVATE_LIST_TTL = 660
logs = []  # recent diagnostic log entries from the bots (bounded ring buffer)
log_seq = 0
restart_seq = 0
restart = {"seq": 0, "at": None, "by": None}  # broadcast restart-dungeon requests
LOG_LIMIT = 20000
LOG_TEXT_LIMIT = 8000


def validate_roster(value):
    if not isinstance(value, dict) or not isinstance(value.get("members"), dict):
        raise ValueError("members must be an object")
    members = value["members"]
    if not 1 <= len(members) <= 30:
        raise ValueError("select between 1 and 30 accounts")
    indices = []
    for user_id, index in members.items():
        if not isinstance(user_id, str) or not user_id.isdigit() or int(user_id) <= 0:
            raise ValueError("invalid user ID")
        if type(index) is not int or not 0 <= index <= 29:
            raise ValueError("invalid index")
        indices.append(index)
    if len(indices) != len(set(indices)):
        raise ValueError("each account needs a unique index")
    leader = str(value.get("leader", ""))
    if leader not in members:
        raise ValueError("leader must be a selected account")
    return {"leader": leader, "members": members}


if STATE_FILE.exists():
    try:
        roster = validate_roster(json.loads(STATE_FILE.read_text(encoding="utf-8")))
    except (ValueError, OSError) as exc:
        print(f"Ignoring invalid saved roster: {exc}", flush=True)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def reply(self, code, obj):
        data = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def authorized(self):
        return hmac.compare_digest(self.headers.get("Authorization", ""), "Bearer " + TOKEN)

    def do_GET(self):
        if self.path == "/downloads/private-server-sync.zip":
            try:
                data = EXTENSION_ZIP.read_bytes()
            except OSError:
                return self.reply(404, {"error": "extension archive unavailable"})
            self.send_response(200)
            self.send_header("Content-Type", "application/zip")
            self.send_header("Content-Disposition", 'attachment; filename="private-server-sync.zip"')
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(data)
            return
        if not self.authorized():
            return self.reply(401, {"error": "unauthorized"})
        parsed = urlsplit(self.path)
        if parsed.path == "/private-servers":
            params = parse_qs(parsed.query)
            values = params.get("place", [])
            if len(values) != 1 or not values[0].isdigit() or int(values[0]) <= 0:
                return self.reply(400, {"error": "invalid place"})
            place = int(values[0])
            with LOCK:
                now = time.monotonic()
                members = roster["members"]
                snapshots = {uid: private_lists.get((place, uid)) for uid in members}
                missing = [uid for uid, data in snapshots.items() if not data or now - data["at"] > PRIVATE_LIST_TTL]
                if not members or missing:
                    return self.reply(200, {"complete": False, "received": len(members) - len(missing), "expected": len(members), "servers": []})
                ids = None
                for data in snapshots.values():
                    current = set(data["servers"])
                    ids = current if ids is None else ids & current
                first = next(iter(snapshots.values()))["servers"]
                # Roster members that are currently live inside a server of this place.
                live_jobs = {p["job"] for uid, p in presence.items()
                             if uid in members and p["place"] == place and now - p["at"] < 20}
                servers = []
                for server_id in ids or ():
                    owners = {data["servers"][server_id]["owner_id"] for data in snapshots.values() if data["servers"][server_id]["owner_id"] is not None}
                    owner = next(iter(owners)) if len(owners) == 1 else None
                    jobs = {data["servers"][server_id]["job_id"] for data in snapshots.values() if data["servers"][server_id]["job_id"] is not None}
                    job = next(iter(jobs)) if len(jobs) == 1 else None
                    counts = [data["servers"][server_id].get("playing") for data in snapshots.values()]
                    counts = [count for count in counts if count is not None]
                    playing = max(counts) if counts else None
                    servers.append({"id": server_id, "name": first[server_id]["name"], "owner_id": owner, "team_owned": owner in members if owner else False, "owner_conflict": len(owners) > 1, "job_id": job, "job_conflict": len(jobs) > 1, "playing": playing, "team_live": bool(job and job in live_jobs)})
                # Prefer a server the team is already in, then a running shared server
                # with nobody live in it (no mutuals in the instance), then one with
                # players, then a team-owned one. A non-bot keeper may be the only
                # player holding the instance open. Unknown counts sort with players.
                servers.sort(key=lambda server: (not server["team_live"], server["playing"] != 0, not bool(server["job_id"]), not server["team_owned"], int(server["id"])))
                preferred = servers[0]["id"] if servers else None
                return self.reply(200, {"complete": True, "received": len(members), "expected": len(members), "preferred_id": preferred, "servers": servers})
        if parsed.path == "/logs":
            params = parse_qs(parsed.query)
            values = params.get("since", ["0"])
            if len(values) != 1 or not values[0].isdigit():
                return self.reply(400, {"error": "invalid since"})
            since = int(values[0])
            with LOCK:
                return self.reply(200, {"logs": [entry for entry in logs if entry["seq"] > since], "latest": log_seq})
        if self.path != "/state":
            return self.reply(404, {"error": "not found"})
        with LOCK:
            now = time.monotonic()
            live = {uid: {**p, "age": now - p["at"]} for uid, p in presence.items() if now - p["at"] < 20}
            leader = live.get(roster["leader"])
            ready = bool(leader and leader["ready"] and roster["members"] and all(
                uid in live and live[uid]["ready"] and live[uid]["place"] == leader["place"]
                and live[uid]["job"] == leader["job"] for uid in roster["members"]))
            all_present = bool(leader and leader["ready"] and roster["members"] and all(uid in live and live[uid]["ready"] for uid in roster["members"]))
            self.reply(200, {"roster": roster, "leader_location": leader, "presence": live, "all_ready": ready, "all_present": all_present, "restart": dict(restart)})

    def do_POST(self):
        global roster, log_seq, restart_seq
        if not self.authorized():
            return self.reply(401, {"error": "unauthorized"})
        try:
            length = int(self.headers.get("Content-Length", "0"))
            limit = 131072 if self.path == "/private-servers" else 16384
            if not 0 < length <= limit:
                raise ValueError("invalid body length")
            data = json.loads(self.rfile.read(length))
            with LOCK:
                if self.path == "/roster":
                    new = validate_roster(data)
                    tmp = STATE_FILE.with_suffix(".tmp")
                    tmp.write_text(json.dumps(new), encoding="utf-8")
                    tmp.replace(STATE_FILE)
                    roster = new
                    presence.clear()
                    private_lists.clear()
                elif self.path == "/roster/join":
                    uid = data.get("user_id")
                    if not isinstance(uid, str) or not uid.isdigit() or int(uid) <= 0:
                        raise ValueError("invalid user ID")
                    already = uid in roster["members"]
                    if uid not in roster["members"]:
                        used = set(roster["members"].values())
                        index = next((i for i in range(30) if i not in used), None)
                        if index is None:
                            raise ValueError("roster is full")
                        new = {"leader": roster["leader"] or uid, "members": {**roster["members"], uid: index}}
                        new = validate_roster(new)
                        tmp = STATE_FILE.with_suffix(".tmp")
                        tmp.write_text(json.dumps(new), encoding="utf-8")
                        tmp.replace(STATE_FILE)
                        roster = new
                        private_lists.clear()
                    return self.reply(200, {"ok": True, "index": roster["members"][uid], "leader": roster["leader"], "already": already})
                elif self.path == "/private-servers/invalidate":
                    uid = str(data.get("user_id", ""))
                    place = data.get("place")
                    if uid not in roster["members"] or type(place) is not int or place <= 0:
                        raise ValueError("invalid account or place")
                    private_lists.pop((place, uid), None)
                elif self.path == "/private-servers":
                    uid = str(data.get("user_id", ""))
                    place, servers = data.get("place"), data.get("servers")
                    if uid not in roster["members"] or type(place) is not int or place <= 0 or data.get("complete") is not True or not isinstance(servers, list) or len(servers) > 1000:
                        raise ValueError("invalid or incomplete private-server list")
                    clean = {}
                    for server in servers:
                        if not isinstance(server, dict) or not {"id", "name"} <= set(server) or set(server) - {"id", "name", "owner_id", "job_id", "playing"}:
                            raise ValueError("server must contain only id, name and optional owner_id, job_id and playing")
                        sid, name = server["id"], server["name"]
                        if not isinstance(sid, str) or not sid.isdigit() or len(sid) > 20 or int(sid) <= 0 or not isinstance(name, str) or len(name) > 100 or sid in clean:
                            raise ValueError("invalid or duplicate private server")
                        playing = server.get("playing")
                        if playing is not None and (type(playing) is not int or not 0 <= playing <= 1000):
                            raise ValueError("invalid player count")
                        owner = server.get("owner_id")
                        if owner is not None and (not isinstance(owner, str) or not owner.isdigit() or len(owner) > 20 or int(owner) <= 0):
                            raise ValueError("invalid owner ID")
                        job = server.get("job_id")
                        if job is not None:
                            if not isinstance(job, str):
                                raise ValueError("invalid instance ID")
                            try:
                                parsed_job = uuid.UUID(job)
                            except (ValueError, AttributeError):
                                raise ValueError("invalid instance ID")
                            if parsed_job.int == 0 or str(parsed_job) != job.lower():
                                raise ValueError("invalid instance ID")
                            job = str(parsed_job)
                        clean[sid] = {"name": name, "owner_id": owner, "job_id": job, "playing": playing}
                    private_lists[(place, uid)] = {"at": time.monotonic(), "servers": clean}
                elif self.path == "/log":
                    uid = str(data.get("user_id", ""))
                    tag, text = data.get("tag"), data.get("text")
                    if uid not in roster["members"] or not isinstance(tag, str) or not 1 <= len(tag) <= 64 or not isinstance(text, str) or not 1 <= len(text) <= LOG_TEXT_LIMIT:
                        raise ValueError("invalid log entry")
                    log_seq += 1
                    logs.append({"seq": log_seq, "at": round(time.time(), 3), "user": uid, "tag": tag, "text": text})
                    if len(logs) > LOG_LIMIT:
                        del logs[:-LOG_LIMIT]
                elif self.path == "/restart":
                    uid = str(data.get("user_id", ""))
                    if uid not in roster["members"]:
                        raise ValueError("invalid account")
                    restart_seq += 1
                    restart["seq"] = restart_seq
                    restart["at"] = round(time.time(), 3)
                    restart["by"] = uid
                    log_seq += 1
                    logs.append({"seq": log_seq, "at": restart["at"], "user": uid, "tag": "restart",
                                 "text": "restart dungeon requested seq=" + str(restart_seq)})
                    if len(logs) > LOG_LIMIT:
                        del logs[:-LOG_LIMIT]
                    return self.reply(200, {"ok": True, "seq": restart_seq})
                elif self.path == "/heartbeat":
                    uid = str(data.get("user_id", ""))
                    place, job, ready = data.get("place"), data.get("job"), data.get("ready")
                    if uid not in roster["members"] or type(place) is not int or place <= 0 or not isinstance(job, str) or not 1 <= len(job) <= 100 or type(ready) is not bool:
                        raise ValueError("invalid or unregistered heartbeat")
                    debug = data.get("debug")
                    if debug is not None:
                        if not isinstance(debug, dict) or type(debug.get("bot")) is not bool or type(debug.get("follow")) is not bool or not isinstance(debug.get("phase"), str) or len(debug["phase"]) > 100:
                            raise ValueError("invalid debug status")
                        if any(key in debug and type(debug[key]) is not bool for key in ("allowPublic", "privateTest", "inDungeon")):
                            raise ValueError("invalid debug toggle")
                        if "launchPrivate" in debug and (not isinstance(debug["launchPrivate"], str) or not debug["launchPrivate"].isdigit() or len(debug["launchPrivate"]) > 20 or int(debug["launchPrivate"]) <= 0):
                            raise ValueError("invalid private launch request")
                    observations = data.get("observations")
                    if observations is not None:
                        if not isinstance(observations, dict) or len(observations) > len(roster["members"]):
                            raise ValueError("invalid observations")
                        for target, position in observations.items():
                            if target not in roster["members"] or not isinstance(position, list) or len(position) != 3 or any(type(x) not in (int, float) or not math.isfinite(x) or abs(x) > 1e7 for x in position):
                                raise ValueError("invalid observed position")
                    # Optional join target: the server the leader wants followers to enter.
                    # Followers try it first and fall back to the leader's current job.
                    target = data.get("target")
                    if target is not None:
                        if uid != roster["leader"]:
                            raise ValueError("only the leader may set a join target")
                        tplace, tjob = (target.get("place"), target.get("job")) if isinstance(target, dict) else (None, None)
                        if type(tplace) is not int or tplace <= 0 or not isinstance(tjob, str) or not 1 <= len(tjob) <= 100:
                            raise ValueError("invalid join target")
                        target = {"place": tplace, "job": tjob}
                    presence[uid] = {"place": place, "job": job, "ready": ready, "at": time.monotonic(), "debug": debug, "observations": observations, "target": target}
                else:
                    return self.reply(404, {"error": "not found"})
            self.reply(200, {"ok": True})
        except (ValueError, TypeError, json.JSONDecodeError, OSError) as exc:
            self.reply(400, {"error": str(exc)})


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8765)
    args = parser.parse_args()
    if len(TOKEN) < 16:
        parser.error("set WIP_TEAM_TOKEN to a shared secret of at least 16 characters")
    print(f"Team coordinator listening on {args.host}:{args.port}", flush=True)
    ThreadingHTTPServer((args.host, args.port), Handler).serve_forever()


