#!/usr/bin/env bash
# 抓取電子名片後端（Apps Script）各客戶統計，加密後輸出 data.enc。
# 用途：營運總覽頁改讀這份同源快取（用 OP_KEY 加密），避免：
#   1) 瀏覽器即時直連 Apps Script 時因該端點間歇性卡死（~50-60% 成功率）而整頁轉圈
#   2) 客戶統計明文放在 public repo 而外洩
# 由 .github/workflows/refresh.yml 定時執行。
set -u

EXEC="${EXEC_URL:-https://script.google.com/macros/s/AKfycbz6-2txbuJk2l3xJCWM7KoemrFPM-rpZuxvcd2A8Jk126LTu5qhBZgup7dicVsA3649/exec}"
KEY="${OP_KEY:-}"
if [ -z "$KEY" ]; then echo "OP_KEY missing" >&2; exit 1; fi

# 客戶清單（與 index.html 的 DEFAULTS 同步）
SLUGS="chunmei tc-fez-glass be robert quanzhi cavin carolyn ethan movenpick-sofa linmu jerrywu cc glazier jet juhui liferenew"

# 抓一個 query，最多重試 4 次（吸收 Apps Script 的間歇卡死）
fetch() {
  local q="$1" b=""
  for _ in 1 2 3 4; do
    b=$(curl -sL --http1.1 -m 15 "$EXEC?$q&key=$KEY" || true)
    if printf '%s' "$b" | grep -q '"ok":true'; then printf '%s' "$b"; return 0; fi
    sleep 1
  done
  return 1
}
export -f fetch
export EXEC KEY

tmpdir="$(mktemp -d)"

# 並行抓取（每客戶一個 job，內含 stats + errs）
for s in $SLUGS; do
  (
    d="$(fetch "stats=$s" || true)"
    e="$(fetch "errs=$s" || true)"
    printf '"%s":{"d":%s,"e":%s}' "$s" "${d:-null}" "${e:-null}" > "$tmpdir/$s"
  ) &
done
wait

tmp="$tmpdir/all.json"
printf '{"updated":%s,"rows":{' "$(date +%s)000" > "$tmp"
first=1
for s in $SLUGS; do
  [ $first -eq 0 ] && printf ',' >> "$tmp"
  first=0
  cat "$tmpdir/$s" >> "$tmp"
done
printf '}}\n' >> "$tmp"

# 用 OP_KEY 加密（openssl PBKDF2 + AES-256-CBC），輸出 base64 到 data.enc
openssl enc -aes-256-cbc -pbkdf2 -iter 100000 -salt -pass env:OP_KEY -in "$tmp" -out data.enc -base64
rm -rf "$tmpdir" data.json
echo "wrote data.enc ($(wc -c < data.enc) bytes)"
