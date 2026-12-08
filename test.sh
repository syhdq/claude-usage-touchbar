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
exit $fail
