"""Private, one-shot YASNO client. Requests enter on stdin, never argv."""
import json
import os
import sys
import secrets
import tempfile
from datetime import datetime, timedelta
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import urlopen
from zoneinfo import ZoneInfo

KYIV = ZoneInfo("Europe/Kyiv")
BASE = "https://app.yasno.ua/api/blackout-service/public/shutdowns/"
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "caelestia/plugins/electricity-monitor.local.json"
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "caelestia/electricity-monitor.cache.json"
FIELDS = ("city", "street", "house")
DEFAULT = dict(enabled=False, interval=5, showAddress=False, city=None, street=None, house=None)


def read(path, default):
    try:
        return json.loads(path.read_text())
    except FileNotFoundError:
        return default


def write(path, value):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, prefix=path.name + ".", delete=False) as tmp:
        try:
            json.dump(value, tmp)
            tmp.flush()
            os.replace(tmp.name, path)
        finally:
            Path(tmp.name).unlink(missing_ok=True)


def get(path, params=None):
    url = BASE + path + ("?" + urlencode(params) if params else "")
    with urlopen(url, timeout=10) as response:
        return json.load(response)


def params(cfg, depth):
    return {"regionId": 3, "dsoId": 301, **{k + "Id": cfg[k]["id"] for k in FIELDS[:depth]}}


def normalize(data):
    slots = []
    days = []
    for key in ("today", "tomorrow"):
        day = data.get(key)
        if not day:
            continue
        start = datetime.fromisoformat(day["date"]).astimezone(KYIV).replace(hour=0, minute=0, second=0, microsecond=0)
        finish = start + timedelta(days=1)
        days.append(dict(start=start.timestamp(), end=finish.timestamp(), status=day["status"]))
        rows = day["slots"] if day["status"] == "ScheduleApplies" else []
        if day["status"] == "NoOutages":
            rows = [dict(start=0, end=1440, type="NotPlanned")]
        for row in rows:
            a, b = row["start"], row["end"]
            if not 0 <= a < b <= 1440:
                raise ValueError()
            slots.append(dict(start=(start + timedelta(minutes=a)).timestamp(),
                              clock=(start + timedelta(minutes=a)).strftime("%H:%M"),
                              end=(start + timedelta(minutes=b)).timestamp(), type=row["type"]))
    now = datetime.now(KYIV)
    return dict(days=days, slots=slots, fetched=int(now.timestamp()), clock=now.strftime("%H:%M"))


def run(req):
    cfg = DEFAULT | read(CONFIG, {})
    op = req["op"]
    address = [cfg[k] for k in FIELDS]
    if op == "load":
        cache = read(CACHE, {}) if cfg["enabled"] else {}
        return dict(cfg=cfg, data=cache.get("data", {}) if cfg.get("cacheKey") and cache.get("key") == cfg["cacheKey"] else {})
    if op == "save":
        previous_key = cfg.get("cacheKey")
        cfg = DEFAULT | {k: req["cfg"][k] for k in DEFAULT}
        if not 1 <= cfg["interval"] <= 120:
            raise ValueError()
        cfg["cacheKey"] = previous_key if previous_key and address == [cfg[k] for k in FIELDS] else secrets.token_hex(16)
        write(CONFIG, cfg)
        return run({"op": "load"})
    if not cfg["enabled"]:
        return {}
    if op == "search":
        depth = FIELDS.index(req["field"])
        query = req["query"].strip()
        if not query:
            return dict(options=[])
        rows = get("addresses/v2/" + ("cities", "streets", "houses")[depth],
                   params(cfg, depth) | {"query": query})
        return dict(options=[dict(id=r["id"], value=r["value"]) for r in rows[:30]])
    if op != "refresh" or not all(address):
        return {}
    group = get("addresses/v2/group", params(cfg, 3))
    if isinstance(group, dict):
        key = str(group["group"]) + "." + str(group.get("subgroup") or 0)
    else:
        key = str(group) + ".0"
    table = get("regions/3/dsos/301/planned-outages")
    if key not in table and key.endswith(".0"):
        key = key[:-2]
    data = normalize(table[key])
    write(CACHE, dict(key=cfg["cacheKey"], data=data))
    return dict(data=data)


if __name__ == "__main__":
    try:
        print(json.dumps(run(json.loads(sys.stdin.readline()))))
    except Exception:
        print('{"error":true}')
