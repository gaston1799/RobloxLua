"""EXP / level calculator for the Toy Dinos bots.

Rule measured in game: exp required for the next level = Level * 1000, so the
cumulative exp at level L with `cur` progress into the level is:
    cumulative(L, cur) = 1000 * (L-1) * L / 2 + cur

Live mode (default) reads the coordinator log ring and reports every account
that has `exp` lines: current level/exp, observed exp rate (M/s) and the ETA
to the target levels. Manual mode computes from --level/--cur/--rate.

Examples:
  python tools/exp-calculator.py
  python tools/exp-calculator.py --targets 5000 10000 20000 30000 50000
  python tools/exp-calculator.py --level 3845 --cur 2800314 --rate 3.0 --target 30000
"""
import argparse
import json
import pathlib
import re
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
COORD = "http://192.168.7.93:18765"
EXP_RE = re.compile(r"^\S+ x=-?\d+ z=-?\d+ L=\S+ lvl=(\d+) exp=(\d+)/(\d+)")
METRIC_RE = re.compile(r"lvl=(\d+) rate=([\d.]+)M/s")


def cumulative(level, cur=0.0):
    return 1000.0 * (level - 1) * level / 2 + cur


def required_to(level, cur, target):
    if target <= level:
        return 0.0
    return cumulative(target) - cumulative(level, cur)


def fmt_duration(seconds):
    if seconds <= 0:
        return "now"
    hours = seconds / 3600.0
    if hours < 1:
        return f"{seconds / 60:.0f}m"
    if hours < 48:
        return f"{hours:.1f}h"
    return f"{hours / 24:.1f}d"


def print_table(level, cur, rate, targets):
    print(f"  level {level:,}  exp {cur:,}/{level * 1000:,}  rate {rate / 1e6:.2f} M/s  "
          f"total exp {cumulative(level, cur) / 1e9:.2f} B")
    for target in sorted(targets):
        need = required_to(level, cur, target)
        eta = fmt_duration(need / rate) if rate > 0 else "?"
        print(f"    -> {target:>7,}: {need / 1e9:>9.2f} B   {eta}")


def live(args):
    token = (ROOT / "tools" / "team-key.txt").read_text().strip()
    req = urllib.request.Request(COORD + "/logs?since=0", headers={"Authorization": "Bearer " + token})
    data = json.loads(urllib.request.urlopen(req, timeout=15).read().decode())
    users = {}
    for entry in data.get("logs", []):
        text = entry.get("text", "")
        if entry.get("tag") == "exp":
            m = EXP_RE.match(text)
            if m:
                u = users.setdefault(entry["user"], {"samples": []})
                u["samples"].append((entry["at"], int(m.group(1)), int(m.group(2)), int(m.group(3))))
        elif entry.get("tag") == "metric":
            m = METRIC_RE.search(text)
            if m:
                u = users.setdefault(entry["user"], {"samples": []})
                u["rate"] = float(m.group(2)) * 1e6
    if not users:
        print("no exp lines in the coordinator log ring yet")
        return
    for uid, u in users.items():
        samples = u["samples"]
        if not samples:
            continue
        t, lvl, cur, reqv = samples[-1]
        window = [x for x in samples if t - x[0] <= 1200] or samples
        rate = u.get("rate")
        if len(window) >= 2:
            t0, l0, c0, _ = window[0]
            t1, l1, c1, _ = window[-1]
            if t1 > t0:
                rate2 = (cumulative(l1, c1) - cumulative(l0, c0)) / (t1 - t0)
                if rate2 > 0:
                    rate = rate2
        print(f"[{uid}]")
        if rate and rate > 0:
            print_table(lvl, cur, rate, args.targets)
        else:
            print(f"  level {lvl:,}  exp {cur:,}/{reqv:,}  (no rate yet)")
        print()


def manual(args):
    if not args.level or not args.rate:
        raise SystemExit("manual mode needs --level and --rate")
    print(f"[manual]")
    print_table(args.level, args.cur, args.rate * 1e6, args.targets)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--targets", type=int, nargs="+", default=[5000, 10000, 20000, 30000, 50000])
    parser.add_argument("--level", type=int)
    parser.add_argument("--cur", type=int, default=0)
    parser.add_argument("--rate", type=float, help="exp rate in M/s (manual mode)")
    args = parser.parse_args()
    if args.level:
        manual(args)
    else:
        live(args)
