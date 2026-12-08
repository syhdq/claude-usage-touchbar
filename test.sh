#!/bin/bash
# Uji claude-usage.sh tanpa Mac/akun asli: Keychain, config, dan API dipalsukan.
# Jalan di macOS atau Linux (butuh python3 di /usr/bin, openssl). Pakai: ./test.sh
set -u
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/home/Library/Application Support/Claude"
TOK=sk-ant-oat01-SECRETSECRETSECRETabcd
NOW=$(/usr/bin/python3 -c 'import time;print(int(time.time()*1000))')
mk() { # $1 = expiresAt (ms)
  key=$(/usr/bin/python3 -c "import hashlib;print(hashlib.pbkdf2_hmac('sha1',b'pw',b'saltysalt',1003,16).hex())")
  ct=$( { printf v10; printf '{"x:user:profile":{"token":"p"},"x:user:inference user:profile":{"token":"%s","expiresAt":%s}}' "$TOK" "$1" |
        openssl enc -aes-128-cbc -K "$key" -iv 20202020202020202020202020202020; } | openssl base64 -A)
  printf '{"oauth:tokenCacheV2":"%s"}' "$ct" > "$T/home/Library/Application Support/Claude/config.json"
}
printf '#!/bin/sh\necho pw\n' > "$T/bin/security"
cat > "$T/bin/curl" <<'EOF'
#!/bin/sh
case "$*" in *SECRET*) echo "TOKEN DI ARGV"; exit 0;; esac
grep -q SECRETSECRET || { echo "header token tidak ada"; exit 0; }
case "$MODE" in
  timeout) exit 28;;
  401) printf '{}\n401';;
  partial) printf '{"five_hour":{"utilization":3.2}}\n200';;
  mid) printf '{"five_hour":{"utilization":4.0},"seven_day":{"utilization":50.0}}\n200';;
  high) printf '{"five_hour":{"utilization":80.0},"seven_day":{"utilization":16.6}}\n200';;
  *) printf '{"five_hour":{"utilization":4.0},"seven_day":{"utilization":16.6}}\n200';;
esac
EOF
printf '#!/bin/sh\nfor a; do last=$a; done; echo "$last" > "$T/notif"\n' > "$T/bin/osascript"
chmod +x "$T/bin/"*
fail=0
check() { # $1 = mode, $2 = expiresAt, $3 = output yang diharapkan
  mk "$2"
  got=$(MODE=$1 HOME="$T/home" PATH="$T/bin:$PATH" bash "$(dirname "$0")/claude-usage.sh")
  [ "$got" = "$3" ] && echo "ok   $1" || { echo "FAIL $1: '$got' != '$3'"; fail=1; }
}
check ok      $((NOW+3600000)) "5h 4% · 7d 17%"
check partial $((NOW+3600000)) "5h 3% · 7d ?"
check 401     $((NOW+3600000)) "token basi - buka app Claude"
check timeout $((NOW+3600000)) "-"
check expired $((NOW-1000))    "token basi - buka app Claude"

mk $((NOW+3600000)); MODE=ok T="$T" HOME="$T/home" PATH="$T/bin:$PATH" bash "$(dirname "$0")/claude-usage.sh" notify
[ "$(cat "$T/notif" 2>/dev/null)" = "5h 4% · 7d 17%" ] && echo "ok   notify" || { echo "FAIL notify"; fail=1; }
# install + tap pada preset ber-komentar (seperti bawaan MTMR), dengan Claude.app palsu
M="$T/home/Library/Application Support/MTMR"; mkdir -p "$M" "$T/Claude.app/Contents/Resources"
printf '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIconFile</key><string>icon</string></dict></plist>' > "$T/Claude.app/Contents/Info.plist"
touch "$T/Claude.app/Contents/Resources/icon.icns"
export CLAUDE_APP="$T/Claude.app" CLAUDE_TB_SECONDS=1
U="$(dirname "$0")/claude-usage.sh"
# tombol versi lama (datar, judul "Claude") harus ikut diperbarui
printf '[\n  { "type": "escape", "title": "x{}", "image": { "base64": "AA" } },\n  // komentar\n  { "type": "dnd" },\n]\n' > "$M/items.json"
cp "$M/items.json" "$T/asli.json"
HOME="$T/home" bash "$U" install 2>&1 | grep -q terpasang || { echo "FAIL install"; fail=1; }
HOME="$T/home" bash "$U" install 2>&1 | grep -q diperbarui || { echo "FAIL install ulang"; fail=1; }
[ "$(grep -c 'claude-usage.sh tap' "$M/items.json")" = 1 ] || { echo "FAIL tombol dobel"; fail=1; }
cmp -s "$M/items.json.bak-claude" "$T/asli.json" || { echo "FAIL backup"; fail=1; }
grep -q '"title": "", "image": {"filePath": "'"$T"'/Claude.app/Contents/Resources/icon.icns"}' "$M/items.json" \
  && echo "ok   logo" || { echo "FAIL logo"; cat "$M/items.json"; fail=1; }
ino=$(ls -i "$M/items.json" | cut -d' ' -f1)
tap() { # $1 = mode API, $2 = warna yang diharapkan, $3 = judul yang diharapkan
  mk $((NOW+3600000))
  MODE=$1 HOME="$T/home" PATH="$T/bin:$PATH" bash "$U" tap &
  sleep 0.6
  grep -q "\"title\": \"$3\", \"image\".*\"background\": \"$2\"" "$M/items.json" && grep -q '"title": "x{}"' "$M/items.json" \
    && echo "ok   tap $1 $2" || { echo "FAIL tap $1"; cat "$M/items.json"; fail=1; }
  wait
  grep -q '"title": "", "image"' "$M/items.json" && ! grep -q background "$M/items.json" \
    && echo "ok   tap $1 balik" || { echo "FAIL tap $1 balik"; fail=1; }
}
tap ok   "#2E7D32" "5h 4% · 7d 17%"
tap mid  "#B26A00" "5h 4% · 7d 50%"
tap high "#C62828" "5h 80% · 7d 17%"
[ "$(ls -i "$M/items.json" | cut -d' ' -f1)" = "$ino" ] || { echo "FAIL inode berubah (MTMR tidak reload)"; fail=1; }
# upgrade dari tombol versi lama
cp "$T/asli.json" "$M/items.json"
printf '[ { "type": "staticButton", "title": "Claude",\n "action": "shellScript", "executablePath": "/bin/bash",\n "shellArguments": ["-c", "exec ~/bin/claude-usage.sh tap"] } ]\n' > "$M/items.json"
HOME="$T/home" bash "$U" install 2>&1 | grep -q diperbarui && grep -q '"image"' "$M/items.json" \
  && echo "ok   upgrade tombol lama" || { echo "FAIL upgrade"; fail=1; }
cp "$M/items.json.bak-claude" "$M/items.json"; cmp -s "$M/items.json" "$T/asli.json" && echo "ok   restore" || { echo "FAIL restore"; fail=1; }
exit $fail
