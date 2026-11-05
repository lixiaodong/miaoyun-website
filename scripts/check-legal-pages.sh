#!/usr/bin/env bash
# 法律页闸门：把 App 可能产出的每一个协议页 URL 都打一遍。
#
# 为什么要有这个脚本（BUG-059，2026-11-05）：
#   繁體协议页 10-29 只传了境外站，境内站两个页面 404 了 7 天没人发现。
#   客户端代码里的注释写着"两边都传了"—— 那是**推断**，不是实测。
#   这一类缺口的共同点是：**没人会去打那个 URL**。只有把地区 × 语言的组合
#   穷举出来逐个打，才会撞上来。
#
# 为什么不并进 release.sh：协议页不随版本变，跟 APK 发版耦在一起只会让
#   「发个版顺手覆盖掉线上手改过的页面」变成新的事故源（线上 index.html /
#   invite.html / download.html 与本仓就是不一致的，download.html 还由
#   release.sh 按版本现改）。闸门只读，不写生产。
#
# 口径来源（三处必须一致，改任一处都要回来改这里）：
#   iOS      MiaoYanKit/Sources/MiaoYanCore/Config/LegalPages.swift
#   Android  app/src/main/java/com/aiinput/keyboard/common/LegalPages.kt
#   本脚本
# ⚠️ 两个站**不对称**，这不是笔误：
#   越南语用户协议 境内叫 agreement-vi、境外叫 terms-vi；
#   英文 境内是 *-cn-en（国内那套文本的英译）、境外是 *-en（境外站自己的文本）。
set -uo pipefail

CN="https://miaoyanzhixin.com"
OS="https://miaoyan.co"
FAIL=0

# ⚠️ 不要写成 `code=$(curl ... || echo 000)`：curl 失败时**自己已经打了一个 `000`**，
#    `||` 再补一个，拿到的是 `000000`（反向用例里当场打出来过）。
#    curl 失败就用它打出来的那个，空了才兜底成 000。
# `000` 是"连都没连上"，不是"页面不存在"。越南→这两个站的链路本来就会偶发超时，
# 第 2/2 步要打上百次，几乎必有一两次掉。一个会被网络抖动搞红的闸门，
# 等于训练所有人忽略它 —— 所以 000 要重试，只有拿到**确定的**非 200 才判失败。
http_code() {
  local out i
  for i in 1 2 3; do
    out="$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "$1")"
    [[ -n "$out" && "$out" != "000" ]] && { printf '%s' "$out"; return; }
    sleep 2
  done
  printf '%s' "${out:-000}"
}

probe() {  # $1=站点URL $2=文件名 $3=人看的说明
  local code
  code="$(http_code "$1/$2")"
  if [[ "$code" == "200" ]]; then
    printf '  ✓ %-18s %-20s %s\n' "${1#https://}" "$2" "$3"
  else
    printf '  ✗ %-18s %-20s %s  → HTTP %s\n' "${1#https://}" "$2" "$3" "$code"
    FAIL=1
  fi
}

echo "▶ 1/2 App 能产出的全部协议页 URL（地区 × 语言 × 页面）"
# 境内（cn / vn flavor，iOS 的 region == .cn）
probe "$CN" privacy.html        "简体 · 隐私政策"
probe "$CN" terms.html          "简体 · 用户协议"
probe "$CN" privacy-hant.html   "繁體 · 隐私政策"
probe "$CN" terms-hant.html     "繁體 · 用户协议"
probe "$CN" privacy-vi.html     "越南语 · 隐私政策"
probe "$CN" agreement-vi.html   "越南语 · 用户协议（境内就叫 agreement-vi）"
probe "$CN" privacy-cn-en.html  "英文 · 隐私政策（国内文本的英译）"
probe "$CN" terms-cn-en.html    "英文 · 用户协议（国内文本的英译）"
# 境外（global flavor，iOS 的 region == .overseas）
probe "$OS" privacy.html        "简体 · 隐私政策"
probe "$OS" terms.html          "简体 · 用户协议"
probe "$OS" privacy-hant.html   "繁體 · 隐私政策"
probe "$OS" terms-hant.html     "繁體 · 用户协议"
probe "$OS" privacy-vi.html     "越南语 · 隐私政策"
probe "$OS" terms-vi.html       "越南语 · 用户协议（境外叫 terms-vi）"
probe "$OS" privacy-en.html     "英文 · 隐私政策"
probe "$OS" terms-en.html       "英文 · 用户协议"

echo "▶ 2/2 页面内部的相对链接（死链同样是用户看得见的）"
# 两站各自只扫自己真有的页面（不存在的直接跳过——哪些该有已经由 1/2 守住了）
PAGES=(privacy.html terms.html privacy-hant.html terms-hant.html privacy-vi.html
       agreement-vi.html terms-vi.html privacy-cn-en.html terms-cn-en.html
       privacy-en.html terms-en.html index.html invite.html download.html
       delete-account.html)
for host in "$CN" "$OS"; do
  for page in "${PAGES[@]}"; do
    [[ "$(http_code "$host/$page")" == "200" ]] || continue
    for link in $(curl -s --max-time 15 "$host/$page" \
        | grep -oE 'href="/?[A-Za-z0-9._-]+\.html"' \
        | grep -oE '[A-Za-z0-9._-]+\.html' | sort -u); do
      code="$(http_code "$host/$link")"
      [[ "$code" == "200" ]] || { printf '  ✗ %s 的 %s 里链到 %s → HTTP %s\n' \
        "${host#https://}" "$page" "$link" "$code"; FAIL=1; }
    done
  done
done
[[ $FAIL == 0 ]] && echo "  ✓ 两站所有页面内部链接均可达"

if [[ $FAIL == 0 ]]; then
  echo "✅ 法律页闸门通过"
else
  echo "❌ 法律页闸门未通过 —— 上面带 ✗ 的 URL 是用户真的会点到的"
  exit 1
fi
