#!/usr/bin/env python3
"""Fetch music and sound effects for the launch video from HeyGen.

  python3 heygen.py music NAME "PROMPT" [BPM]   one instrumental track, saved as raw/NAME.mp3
  python3 heygen.py sounds "QUERY" [N]          list sound effects matching QUERY
  python3 heygen.py get URL NAME                download a sound to raw/NAME

The key is read from ~/.config/unhinged-video/heygen.env and never printed.
"""
import json
import os
import sys
import urllib.parse
import urllib.request
import uuid

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = "https://api.heygen.com"


def key():
    for line in open(os.path.expanduser("~/.config/unhinged-video/heygen.env")):
        if line.startswith("HEYGEN_API_KEY="):
            return line.split("=", 1)[1].strip()
    sys.exit("no HEYGEN_API_KEY")


def call(method, path, body=None, extra=None):
    req = urllib.request.Request(BASE + path, method=method, data=json.dumps(body).encode() if body is not None else None)
    req.add_header("X-Api-Key", key())
    req.add_header("Accept", "application/json")
    if body is not None:
        req.add_header("Content-Type", "application/json")
    for k, v in (extra or {}).items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=300) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        sys.exit(f"HTTP {e.code}: {e.read().decode()[:600]}")


def save(url, name):
    path = os.path.join(HERE, "raw", name)
    with urllib.request.urlopen(url, timeout=300) as r, open(path, "wb") as out:
        out.write(r.read())
    print("saved", path, os.path.getsize(path), "bytes")


cmd = sys.argv[1]
if cmd == "music":
    name, prompt = sys.argv[2], sys.argv[3]
    body = {"model": "lyria-3-pro", "prompt": prompt, "duration_seconds": 30, "instrumental": True, "intensity": 2}
    if len(sys.argv) > 4:
        body["bpm"] = int(sys.argv[4])
    res = call("POST", "/v3/audio/music", body, {"Idempotency-Key": str(uuid.uuid4())})
    data = res.get("data", res)
    print(json.dumps({k: v for k, v in data.items() if k != "audio_url"}, indent=1)[:600])
    url = data.get("audio_url") or (data.get("audio") or {}).get("url")
    if url:
        save(url, name + ".mp3")
    else:
        print(json.dumps(res)[:1200])
elif cmd == "sounds":
    q = urllib.parse.urlencode({"query": sys.argv[2], "type": "sound_effects", "limit": int(sys.argv[3]) if len(sys.argv) > 3 else 5})
    res = call("GET", "/v3/audio/sounds?" + q)
    items = res.get("data", res)
    if isinstance(items, dict):
        items = items.get("sounds") or items.get("items") or items.get("results") or [items]
    for it in items:
        print(json.dumps({k: (v if not isinstance(v, str) or len(v) < 200 else v[:200] + "...") for k, v in it.items()}))
elif cmd == "get":
    save(sys.argv[2], sys.argv[3])
