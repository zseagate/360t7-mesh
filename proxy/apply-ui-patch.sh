#!/bin/sh
# apply-ui-patch — 修补 metacubexd 面板 JS，使 ?secret= 直连可用
#
# 背景：metacubexd v1.278.1 的 wRaCi-60.js 在没有配置 endpoint 时，
#   API 请求走相对路径 /ui/version（404），左下角 "Core" 版本号丢失。
#   且路由守卫会把 ?secret= 链接重定向到 /。
#
# 本脚本打两个补丁：
#   1. 路由守卫：允许 ?secret= 链接绕过重定向
#   2. API 工厂：无 endpoint 时用 location.origin 作 base + 从 URL 读 secret
#
# 用法：
#   sh apply-ui-patch.sh            # 自动查找并修补
#   sh apply-ui-patch.sh FILE       # 指定 JS 文件
#
# 注意：metacubexd 升级后 UI 会重新解压，需重新运行本脚本。

set -eu

UI_DIR=/etc/mihomo/ui
FILE="${1:-}"

# 自动查找 _nuxt 目录下的 wRaCi-60.js（或任意含 endpoint 的大 JS）
if [ -z "$FILE" ]; then
  for f in "$UI_DIR"/_nuxt/*.js; do
    [ -f "$f" ] || continue
    if grep -q 'URLSearchParams.*window\.location\.search.*secret' "$f" 2>/dev/null; then
      FILE="$f"
      break
    fi
    # 未修补的文件：含 endpointList 但不含 secret 直连逻辑
    if grep -q 'endpointList' "$f" 2>/dev/null && \
       ! grep -q 'URLSearchParams.*window\.location\.search' "$f" 2>/dev/null; then
      FILE="$f"
      break
    fi
  done
fi

[ -n "$FILE" ] && [ -f "$FILE" ] || { echo "找不到 metacubexd JS 文件，请手动指定：sh apply-ui-patch.sh <path>"; exit 1; }

echo "目标文件: $FILE"

# 补丁 1：路由守卫——允许 ?secret= 绕过重定向
# 原始: &&!t)return lp(`/`,{replace:!0})
# 修补: &&!t&&!(typeof window<`u`&&new URLSearchParams(window.location.search).get(`secret`)))return lp(`/`,{replace:!0})
PATCH1_SEARCH='e.path===`/setup`)&&!t)return lp(`/`,{replace:!0})'
PATCH1_REPLACE='e.path===`/setup`)\&\&!t\&\&!(typeof window<`u`\&\&new URLSearchParams(window.location.search).get(`secret`)))return lp(`/`,{replace:!0})'

if grep -qF "$PATCH1_REPLACE" "$FILE" 2>/dev/null; then
  echo "  [skip] 补丁 1 已应用"
elif grep -qF "$PATCH1_SEARCH" "$FILE" 2>/dev/null; then
  sed -i "s#${PATCH1_SEARCH}#${PATCH1_REPLACE}#" "$FILE"
  echo "  [ok] 补丁 1 已应用（路由守卫放行 ?secret=）"
else
  echo "  [warn] 补丁 1 未找到匹配模式（UI 版本可能已变，需手动检查）"
fi

# 补丁 2：API 工厂——无 endpoint 时用 location.origin + 从 URL 读 secret
# 原始: if(!e){let n=new Headers;return hM.create({prefix:``,headers:n,timeout:5e3})}
# 修补: if(!e){let n=(typeof window<`u`?new URLSearchParams(window.location.search):null)?.get(`secret`)||``,r=new Headers;n&&r.set(`Authorization`,`Bearer ${n}`);return hM.create({prefix:typeof window<`u`?window.location.origin:``,headers:r,timeout:5e3})}
PATCH2_SEARCH='if(!e){let n=new Headers;return hM.create({prefix:``,headers:n,timeout:5e3})}'
PATCH2_REPLACE='if(!e){let n=(typeof window<`u`?new URLSearchParams(window.location.search):null)?.get(`secret`)||``,r=new Headers;n\&\&r.set(`Authorization`,`Bearer ${n}`);return hM.create({prefix:typeof window<`u`?window.location.origin:``,headers:r,timeout:5e3})}'

if grep -qF "$PATCH2_REPLACE" "$FILE" 2>/dev/null; then
  echo "  [skip] 补丁 2 已应用"
elif grep -qF "$PATCH2_SEARCH" "$FILE" 2>/dev/null; then
  sed -i "s#${PATCH2_SEARCH}#${PATCH2_REPLACE}#" "$FILE"
  echo "  [ok] 补丁 2 已应用（API base + secret 直连）"
else
  echo "  [warn] 补丁 2 未找到匹配模式（UI 版本可能已变，需手动检查）"
fi

echo "完成。请刷新面板验证。"
