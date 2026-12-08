#!/bin/bash
# Kuota Claude untuk Touch Bar. Persen = TERPAKAI (sama seperti di app).
#   claude-usage.sh          -> cetak satu baris: "5h 4% · 7d 17%"
#   claude-usage.sh tap      -> (dari tombol MTMR) tampilkan angka + warna di tombol, lalu balik ke logo
#   claude-usage.sh notify   -> (dari Quick Action Touch Bar bawaan) tampilkan sebagai notifikasi macOS
#   claude-usage.sh install  -> pasang/perbarui tombol di items.json MTMR (backup sekali ke items.json.bak-claude)
# Sekali jalan = baca token dari app desktop + satu request. Tidak menyimpan token.
# Kripto (safeStorage v10) dan alasannya: lihat phase0.py.
exec /usr/bin/python3 -I - "$@" <<'PY'
import base64, hashlib, json, os, plistlib, re, shutil, subprocess, sys, time

MODE = sys.argv[1] if len(sys.argv) > 1 else ""
STALE = "token basi - buka app Claude"
PRESET = os.path.expanduser("~/Library/Application Support/MTMR/items.json")
APP = os.environ.get("CLAUDE_APP", "/Applications/Claude.app")
SHOW = float(os.environ.get("CLAUDE_TB_SECONDS", "8"))  # lama angka tampil di Touch Bar
os.environ["PATH"] = os.environ.get("PATH", "") + ":/usr/bin:/bin"  # MTMR jalan dengan PATH minim
# objek tombol kita (boleh berisi satu level { } seperti "image") dikenali dari argumen "claude-usage.sh tap"
BTN = re.compile(r'\{(?:[^{}]|\{[^{}]*\})*claude-usage\.sh tap(?:[^{}]|\{[^{}]*\})*\}')

def icon():
    try:
        name = plistlib.load(open(f"{APP}/Contents/Info.plist", "rb"))["CFBundleIconFile"]
    except (OSError, KeyError, ValueError):
        return None
    p = f"{APP}/Contents/Resources/{name}" + ("" if name.endswith(".icns") else ".icns")
    return p if os.path.exists(p) else None

def button(title="", bg=None):
    b = {"type": "staticButton", "title": title}
    ic = icon()
    if ic:
        b["image"] = {"filePath": ic}  # MTMR mengecilkan ke 24x24
    elif not title:
        b["title"] = "Claude"  # ikon app tidak ketemu
    if bg:
        b["background"] = bg
    b.update(action="shellScript", executablePath="/bin/bash",
             shellArguments=["-c", "exec ~/bin/claude-usage.sh tap"])
    return json.dumps(b, ensure_ascii=False)

def set_button(obj):
    # tulis di tempat (bukan rename): MTMR memantau inode file ini dan reload tiap kali ditulis
    with open(PRESET, "r+", encoding="utf-8") as f:
        new, n = BTN.subn(lambda m: obj, f.read(), count=1)
        if n:
            f.seek(0); f.write(new); f.truncate()
    return n

if MODE == "install":
    if not os.path.exists(PRESET):
        sys.exit("STOP: items.json tidak ada - buka MTMR sekali dulu")
    if not os.path.exists(PRESET + ".bak-claude"):
        shutil.copy2(PRESET, PRESET + ".bak-claude")
    if not icon():
        print(f"catatan: ikon {APP} tidak ketemu, tombol pakai tulisan 'Claude'")
    if set_button(button()):
        sys.exit("tombol diperbarui")
    txt = open(PRESET, encoding="utf-8").read()
    end = txt.rindex("]")
    head = txt[:end].rstrip()
    sep = "" if head.endswith((",", "[")) else ","  # MTMR menerima trailing comma dan komentar
    with open(PRESET, "r+", encoding="utf-8") as f:
        f.write(head + sep + "\n  " + button() + "\n" + txt[end:]); f.truncate()
    sys.exit("terpasang. backup: " + PRESET + ".bak-claude")

def done(s, bg=None):
    if MODE == "tap":
        set_button(button(s, bg)); time.sleep(SHOW); set_button(button())
    elif MODE == "notify":
        # teks lewat argv AppleScript, bukan disisipkan ke kode, supaya tanda kutip aman
        run(["osascript", "-e", "on run argv", "-e", 'display notification (item 1 of argv) with title "Claude"',
             "-e", "end run", s])
    else:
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
use = {k: (u.get(k) or {}).get("utilization") for k in ("five_hour", "seven_day")}
pct = {k: "?" if v is None else f"{v:.0f}%" for k, v in use.items()}  # data hilang -> "?", jangan pernah 0%
worst = max((v for v in use.values() if v is not None), default=None)
bg = None if worst is None else "#2E7D32" if worst < 50 else "#B26A00" if worst < 80 else "#C62828"
done(f"5h {pct['five_hour']} · 7d {pct['seven_day']}", bg)
PY
