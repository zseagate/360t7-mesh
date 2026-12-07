#!/bin/sh
# wan-watchdog — WAN 断网自愈 + 日志快照
#
# 由 cron 每分钟调用（见 /etc/crontabs/root）：
#   * * * * * /usr/bin/wan-watchdog.sh
#
# 功能：
#   1. 检测默认路由是否存在，不存在则 ifup wan 自愈
#   2. 每 5 分钟把 syslog 快照到 overlay（断电后仍在）
#   3. 所有检测结果写入 /overlay/wan-watch.log（保留最近 400 行）

LOG=/overlay/wan-watch.log
snap() {
  {
    echo "=== $(date) [$1]"
    ip -4 addr show wan 2>/dev/null | grep inet
    ip route show default 2>/dev/null
    echo "load: $(cat /proc/loadavg)"
    df -h / 2>/dev/null | tail -1
    pgrep -af "mihomo|udhcpc" 2>/dev/null | grep -v grep | head -3
  } >> "$LOG"
  tail -n 400 "$LOG" > "$LOG.tmp" 2>/dev/null && mv "$LOG.tmp" "$LOG"
}

if ! ip route show default | grep -q "^default"; then
  snap "WAN_DOWN->heal"
  ifup wan 2>/dev/null
  sleep 5
  if ip route show default | grep -q "^default"; then snap "healed"; else snap "heal_failed"; fi
else
  snap "ok"
fi

case $(date +%M) in
  00|05|10|15|20|25|30|35|40|45|50|55)
    logread >> /overlay/syslog-snap.log 2>/dev/null
    tail -n 3000 /overlay/syslog-snap.log > /overlay/syslog-snap.log.tmp 2>/dev/null && mv /overlay/syslog-snap.log.tmp /overlay/syslog-snap.log
    ;;
esac
