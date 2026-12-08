#!/bin/bash
# Satu baris kuota Claude: "5h 4% · 7d 17%" (persen TERPAKAI, sama seperti di app).
# Sekali jalan = baca token dari app desktop + satu request. Tidak menyimpan apa pun.
# Kripto (safeStorage v10) dan alasannya: lihat phase0.py.
exec /usr/bin/python3 -I - <<'PY'
import base64, hashlib, json, os, subprocess, sys, time

STALE = "token basi - buka app Claude"
os.environ["PATH"] = os.environ.get("PATH", "") + ":/usr/bin:/bin"  # MTMR jalan dengan PATH minim

def done(s):
    sys.stdout.buffer.write((s + "\n").encode())  # UTF-8 walau locale-nya C
    sys.exit(0)

def run(cmd, data=None):
    return subprocess.run(cmd, input=data, capture_output=True)

for d in ("Claude", "Claude-3p"):
    try:
        blob = json.load(open(os.path.expanduser(f"~/Library/Application Support/{d}/config.json"))).get("oauth:tokenCacheV2")
    except (OSError, ValueError):
        blob = None
    if blob:
        break
else:
    done("err: app Claude belum login")

r = run(["security", "find-generic-password", "-s", "Claude Safe Storage", "-w"])
if r.returncode:
    done("err: keychain")
raw = base64.b64decode(blob)
if raw[:3] != b"v10":
    done("err: format token")
key = hashlib.pbkdf2_hmac("sha1", r.stdout.rstrip(b"\n"), b"saltysalt", 1003, 16)
r = run(["openssl", "enc", "-d", "-aes-128-cbc", "-K", key.hex(), "-iv", "20" * 16], raw[3:])
try:
    cache = json.loads(r.stdout)
except ValueError:
    done("err: dekripsi")

ent = [v for k, v in cache.items() if "user:inference" in k]
if not ent:
    done(STALE)
ent = max(ent, key=lambda v: v.get("expiresAt", 0))
if ent.get("expiresAt", 0) / 1000 <= time.time():
    done(STALE)

# token lewat stdin (-H @-), bukan argv, supaya tidak terlihat di `ps`
r = run(["curl", "-sS", "--max-time", "5", "-w", "\n%{http_code}", "-H", "@-",
         "-H", "anthropic-beta: oauth-2025-04-20", "https://api.anthropic.com/api/oauth/usage"],
        f"Authorization: Bearer {ent['token']}\n".encode())
body, _, code = r.stdout.decode(errors="replace").rpartition("\n")
if r.returncode:
    done("-")  # timeout 5 detik / jaringan
if code == "401":
    done(STALE)
if code != "200":
    done(f"err: http {code}")

u = json.loads(body)
def pct(k):
    v = (u.get(k) or {}).get("utilization")
    return "?" if v is None else f"{v:.0f}%"  # data hilang -> "?", jangan pernah 0%
done(f"5h {pct('five_hour')} · 7d {pct('seven_day')}")
PY
