"""Small LAN rendezvous for the WIP Roblox team. Set WIP_TEAM_TOKEN before launch."""
import argparse
import hmac
import json
import math
import os
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

TOKEN = os.environ.get("WIP_TEAM_TOKEN", "")
STATE_FILE = Path(__file__).with_name("team-roster.json")
LOCK = threading.RLock()
roster = {"leader": None, "members": {}}
presence = {}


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
        if not self.authorized():
            return self.reply(401, {"error": "unauthorized"})
        if self.path != "/state":
            return self.reply(404, {"error": "not found"})
        with LOCK:
            now = time.monotonic()
            live = {uid: {**p, "age": now - p["at"]} for uid, p in presence.items() if now - p["at"] < 20}
            leader = live.get(roster["leader"])
            ready = bool(leader and leader["ready"] and roster["members"] and all(
                uid in live and live[uid]["ready"] and live[uid]["place"] == leader["place"]
                and live[uid]["job"] == leader["job"] for uid in roster["members"]))
            self.reply(200, {"roster": roster, "leader_location": leader, "presence": live, "all_ready": ready})

    def do_POST(self):
        global roster
        if not self.authorized():
            return self.reply(401, {"error": "unauthorized"})
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= 16384:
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
                elif self.path == "/heartbeat":
                    uid = str(data.get("user_id", ""))
                    place, job, ready = data.get("place"), data.get("job"), data.get("ready")
                    if uid not in roster["members"] or type(place) is not int or place <= 0 or not isinstance(job, str) or not 1 <= len(job) <= 100 or type(ready) is not bool:
                        raise ValueError("invalid or unregistered heartbeat")
                    debug = data.get("debug")
                    if debug is not None:
                        if not isinstance(debug, dict) or type(debug.get("bot")) is not bool or type(debug.get("follow")) is not bool or not isinstance(debug.get("phase"), str) or len(debug["phase"]) > 100:
                            raise ValueError("invalid debug status")
                    observations = data.get("observations")
                    if observations is not None:
                        if not isinstance(observations, dict) or len(observations) > len(roster["members"]):
                            raise ValueError("invalid observations")
                        for target, position in observations.items():
                            if target not in roster["members"] or not isinstance(position, list) or len(position) != 3 or any(type(x) not in (int, float) or not math.isfinite(x) or abs(x) > 1e7 for x in position):
                                raise ValueError("invalid observed position")
                    presence[uid] = {"place": place, "job": job, "ready": ready, "at": time.monotonic(), "debug": debug, "observations": observations}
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
