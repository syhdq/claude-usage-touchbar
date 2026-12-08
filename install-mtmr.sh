#!/bin/bash
# Tambah tombol "Claude" ke Touch Bar MTMR. Backup dulu ke items.json.bak-claude (sekali, tidak ditimpa).
# Balikin: cp ~/Library/Application\ Support/MTMR/items.json.bak-claude ~/Library/Application\ Support/MTMR/items.json
exec /usr/bin/python3 -I - <<'PY'
import os, shutil, sys
p = os.path.expanduser("~/Library/Application Support/MTMR/items.json")
if not os.path.exists(p):
    sys.exit("STOP: items.json tidak ada - buka MTMR sekali dulu")
txt = open(p, encoding="utf-8").read()
if "claude-usage.sh tap" in txt:
    sys.exit("sudah terpasang, tidak diubah")
if not os.path.exists(p + ".bak-claude"):
    shutil.copy2(p, p + ".bak-claude")
btn = ('{ "type": "staticButton", "title": "Claude",\n'
       '    "action": "shellScript", "executablePath": "/bin/bash",\n'
       '    "shellArguments": ["-c", "exec ~/bin/claude-usage.sh tap"] }')
end = txt.rindex("]")
head = txt[:end].rstrip()
sep = "" if head.endswith((",", "[")) else ","  # MTMR menerima trailing comma dan komentar
with open(p, "r+", encoding="utf-8") as f:  # tulis di tempat supaya MTMR langsung reload
    f.write(head + sep + "\n  " + btn + "\n" + txt[end:]); f.truncate()
print("terpasang. backup:", p + ".bak-claude")
PY
