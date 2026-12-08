#!/usr/bin/env python3
# Fase 0: buktikan kuota Claude bisa dibaca dari token app desktop.
# Tidak menyimpan apa pun ke disk. Token tidak pernah dicetak utuh dan tidak lewat argv.
# Kripto: Electron safeStorage v10 = PBKDF2-HMAC-SHA1(saltysalt, 1003, 16) + AES-128-CBC, IV 16x 0x20
# (sumber: fcamblor/mac-ai-trackers docs/vendors/claude-desktop.md, diverifikasi 2026-10-17)
import base64, datetime, hashlib, json, os, subprocess, sys, time

def red(t):
    return f"{t[:7]}...{t[-4:]}" if len(t) > 16 else "***"

def stop(msg):
    sys.exit(f"STOP: {msg}")

# [1] config.json + key
cfg = None
for d in ("Claude", "Claude-3p"):
    p = os.path.expanduser(f"~/Library/Application Support/{d}/config.json")
    if not os.path.exists(p):
        print(f"[1] {p}: tidak ada"); continue
    has = "oauth:tokenCacheV2" in json.load(open(p))
    print(f"[1] {p}: ada, key oauth:tokenCacheV2 {'ADA' if has else 'TIDAK ada'}")
    if has:
        cfg = p; break
if not cfg:
    stop("oauth:tokenCacheV2 tidak ditemukan")

# [3a] password safeStorage dari Keychain (prompt izin muncul di sini)
r = subprocess.run(["security", "find-generic-password", "-s", "Claude Safe Storage", "-w"], capture_output=True)
if r.returncode:
    stop(f"Keychain 'Claude Safe Storage' gagal dibaca (exit {r.returncode}): {r.stderr.decode().strip()}")
pw = r.stdout.rstrip(b"\n")
print("[3] Keychain 'Claude Safe Storage': terbaca")

# [3b] dekripsi
raw = base64.b64decode(json.load(open(cfg))["oauth:tokenCacheV2"])
if raw[:3] != b"v10":
    stop(f"prefix bukan v10 (dapat {raw[:3]!r})")
key = hashlib.pbkdf2_hmac("sha1", pw, b"saltysalt", 1003, 16)
r = subprocess.run(["openssl", "enc", "-d", "-aes-128-cbc", "-K", key.hex(), "-iv", "20" * 16],
                   input=raw[3:], capture_output=True)
if r.returncode:
    stop(f"dekripsi gagal: {r.stderr.decode().strip()[:200]}")
try:
    cache = json.loads(r.stdout)
except ValueError:
    stop("hasil dekripsi bukan JSON (kunci/parameter salah?)")
print(f"[3] dekripsi OK, {len(cache)} entri token")

# entri yang punya scope user:inference (entri user:profile saja tidak bisa baca usage)
ent = [v for k, v in cache.items() if "user:inference" in k]
if not ent:
    stop("tidak ada entri dengan scope user:inference; scope yang ada: "
         + "; ".join(k.rsplit(":", 1)[-1] for k in cache))
tok, exp = ent[0]["token"], ent[0].get("expiresAt", 0)
mins = (exp / 1000 - time.time()) / 60
print(f"[3] token {red(tok)}, kedaluwarsa dalam {mins:.0f} menit")
if mins <= 0:
    stop("token kedaluwarsa - buka app Claude, tunggu sebentar, jalankan lagi")

# [4] panggil endpoint; header Authorization lewat stdin supaya token tidak muncul di `ps`
r = subprocess.run(["curl", "-sS", "--max-time", "5", "-w", "\n%{http_code}", "-H", "@-",
                    "-H", "anthropic-beta: oauth-2025-04-20",
                    "https://api.anthropic.com/api/oauth/usage"],
                   input=f"Authorization: Bearer {tok}\n".encode(), capture_output=True)
body, _, code = r.stdout.decode().rpartition("\n")
if r.returncode or code != "200":
    stop(f"HTTP {code or '-'} curl exit {r.returncode}: {(body or r.stderr.decode()).replace(tok, red(tok))[:300]}")
u = json.loads(body)
print("[4] HTTP 200")
print(json.dumps({k: u.get(k) for k in ("five_hour", "seven_day")}, indent=2))
for k in ("five_hour", "seven_day"):
    w = u.get(k) or {}
    at = w.get("resets_at")
    local = datetime.datetime.fromisoformat(at).astimezone().strftime("%a %d %b %H:%M") if at else "-"
    print(f"    {k}: {w.get('utilization')}% terpakai, reset {local} (waktu lokal)")
