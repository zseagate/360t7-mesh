#!/bin/sh
# 给 Turbo ACC (luci-app-turboacc) 打 DNS 保护补丁，避免它破坏 mihomo 的 DNS 链路。
#
# 背景：/etc/init.d/turboacc 的 change_dns()/revert_dns() 会改写 dnsmasq 的
# server / noresolv。revert_dns() 尤其危险：它会把 noresolv 改回 0 并删掉
# turboacc 自己的 127.0.0.1#5333；老版本实现甚至 delete 掉整个 server 列表，
# 连带删掉 mihomo 的 127.0.0.1#1053，导致 DNS 绕过代理或整网 DNS 挂。
# 只要在 LuCI 保存一次 Turbo ACC（ucitrack 触发 reload -> stop/start）就会中招。
#
# 本补丁：
#   1) change_dns() 开头：dnsmasq 上游已含 127.0.0.1#1053 时直接 return（拒绝 DNS 缓存劫持）
#   2) revert_dns() 开头：只有存在 turboacc 自己的 127.0.0.1#5333 时才回退，否则 return
#   3) 恢复 start() 中 dns_caching=0 分支被注释掉的 revert_dns 调用（已有 guard，安全）
#
# 用法（路由器上，root）：sh patch-turboacc-dns.sh
# 幂等；原文件备份为 /etc/init.d/turboacc.bak-dns-guard
# 注意：sysupgrade 会重置 /etc/init.d/turboacc，升级后需重跑本脚本。

set -e

F=/etc/init.d/turboacc
[ -f "$F" ] || { echo "missing $F"; exit 1; }
[ -f "$F.bak-dns-guard" ] || cp "$F" "$F.bak-dns-guard"

TMP=/tmp/turboacc.patch.$$

# 1) guard change_dns
if ! grep -q "mihomo-guard-change" "$F"; then
	awk '
	/^change_dns\(\)[ \t]*\{$/ {
		print
		print "\tcase \"$(uci -q get dhcp.@dnsmasq[0].server)\" in *127.0.0.1#1053*) logger -t turboacc \"dns_caching skipped: mihomo DNS chain active\"; return 0 ;; esac # mihomo-guard-change"
		next
	}
	{ print }
	' "$F" > "$TMP"
	sh -n "$TMP"
	cat "$TMP" > "$F"          # 原地覆盖，保留 +x 执行位（不要用 mv！）
	rm -f "$TMP"
fi

# 2) guard revert_dns
if ! grep -q "mihomo-guard-revert" "$F"; then
	awk '
	/^revert_dns\(\)[ \t]*\{$/ {
		print
		print "\tcase \"$(uci -q get dhcp.@dnsmasq[0].server)\" in *127.0.0.1#5333*) ;; *) return 0 ;; esac # mihomo-guard-revert"
		next
	}
	{ print }
	' "$F" > "$TMP"
	sh -n "$TMP"
	cat "$TMP" > "$F"
	rm -f "$TMP"
fi

# 3) restore the guarded revert_dns call in start()'s dns_caching=0 branch
sed -i 's|^\t\t# revert_dns disabled.*$|\t\trevert_dns|' "$F"

sh -n "$F" || { echo "SYNTAX_FAIL"; exit 1; }
chmod +x "$F"
echo "PATCH_OK"
grep -n "mihomo-guard" "$F"
grep -n "revert_dns" "$F"
