#!/bin/sh
# 出厂默认设置：仅将 LAN 地址设为 192.168.2.1/24。
# 位于 /etc/uci-defaults/，首次开机由 /etc/init.d/boot 的 uci_apply_defaults() 执行；
# 返回 0 后脚本被自动删除（只生效一次），失败返回非 0，脚本保留到下次开机重试。
# 仅在 LAN 地址为空或仍为 OpenWrt 默认值时改写，避免保留配置升级时覆盖用户配置。

# ======================== 可修改配置 ========================
# LAN 地址：24.10 及更早版本 netmask 默认 255.255.255.0，可写 "192.168.1.1"；
# 25.12 及以后必须使用 CIDR 写法：
lan_ip_address="192.168.2.1/24"

# ======================== 公共逻辑 ========================
# 日志写入脚本专属文件，避免与其他 uci-defaults 脚本共用 /tmp/setup.log 互相截断。
exec >/tmp/99-custom.log 2>&1

configure_lan() {
	local current

	current="$(uci -q get network.lan.ipaddr)"
	if [ "$current" = "$lan_ip_address" ]; then
		echo "LAN ipaddr already $lan_ip_address"
		return 0
	fi
	case "$current" in
		""|"192.168.1.1"|"192.168.1.1/24") ;;
		*)
			echo "LAN ipaddr already customized ($current), keep it"
			return 0
			;;
	esac

	uci set network.lan.proto='static' || return 1
	uci set network.lan.ipaddr="$lan_ip_address" || return 1
	uci commit network || return 1
	echo "LAN ipaddr set to $lan_ip_address"
}

# ======================== 执行 ========================
configure_lan || exit 1
exit 0
