#!/bin/sh
# 出厂默认设置：只改 LAN 地址。
# 放在 /etc/uci-defaults/，首次开机由 /etc/init.d/boot 的 uci_apply_defaults() 执行一次。

# ---- LAN 地址 ----
# For 24.10 and earlier, the 'netmask' will default to '255.255.255.0':
# lan_ip_address="192.168.1.1"
#
# But, make sure to use CIDR notation for 25.12 and later:
lan_ip_address="192.168.2.1/24"

# log potential errors
# 用脚本专属文件名，避免与 uci-defaults 里其他脚本共用 /tmp/setup.log 互相截断。
exec >/tmp/zzzz-custom.log 2>&1

# Configure LAN
# More options: https://openwrt.org/docs/guide-user/base-system/basic-networking
if [ -n "$lan_ip_address" ]; then
	uci set network.lan.ipaddr="$lan_ip_address"
	uci commit network
fi

# 必须返回 0：uci-defaults 只在脚本退出码为 0 时把它删掉。
# 返回非 0 会留在 /etc/uci-defaults/ 里每次开机重跑，把用户后来改的 LAN 地址反复改回去。
exit 0
