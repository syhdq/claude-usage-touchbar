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
  *) printf '{"five_hour":{"utilization":4.0},"seven_day":{"utilization":16.6}}\n200';;
esac
EOF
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

# install-mtmr.sh + mode tap pada preset ber-komentar (seperti bawaan MTMR)
M="$T/home/Library/Application Support/MTMR"; mkdir -p "$M"
printf '[\n  { "type": "escape", "title": "x{}" },\n  // komentar\n  { "type": "dnd" },\n]\n' > "$M/items.json"
cp "$M/items.json" "$T/asli.json"
HOME="$T/home" bash "$(dirname "$0")/install-mtmr.sh" >/dev/null
HOME="$T/home" bash "$(dirname "$0")/install-mtmr.sh" 2>&1 | grep -q "sudah terpasang" || { echo "FAIL install dua kali"; fail=1; }
cmp -s "$M/items.json.bak-claude" "$T/asli.json" || { echo "FAIL backup"; fail=1; }
ino=$(ls -i "$M/items.json" | cut -d' ' -f1)
mk $((NOW+3600000))
MODE=ok CLAUDE_TB_SECONDS=1 HOME="$T/home" PATH="$T/bin:$PATH" bash "$(dirname "$0")/claude-usage.sh" tap &
sleep 0.6
grep -q '"title": "5h 4% · 7d 17%"' "$M/items.json" && grep -q '"title": "x{}"' "$M/items.json" \
  && echo "ok   tap tampil" || { echo "FAIL tap tampil"; cat "$M/items.json"; fail=1; }
wait
grep -q '"title": "Claude"' "$M/items.json" && echo "ok   tap balik" || { echo "FAIL tap balik"; fail=1; }
[ "$(ls -i "$M/items.json" | cut -d' ' -f1)" = "$ino" ] || { echo "FAIL inode berubah (MTMR tidak reload)"; fail=1; }
cp "$M/items.json.bak-claude" "$M/items.json"; cmp -s "$M/items.json" "$T/asli.json" && echo "ok   restore" || { echo "FAIL restore"; fail=1; }
exit $fail
