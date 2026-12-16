#!/bin/sh
# 出厂默认设置：LAN 地址、WAN / WAN6 DNS。
# 位于 /etc/uci-defaults/，首次开机由 /etc/init.d/boot 的 uci_apply_defaults() 执行；
# 返回 0 后脚本被自动删除（只生效一次），任一设置失败返回非 0，脚本保留到下次开机重试。
# 每项仅在对应配置为空或仍为 OpenWrt 默认值时改写，避免保留配置升级时覆盖用户配置。

# ======================== 可修改配置 ========================
# LAN 地址：24.10 及更早版本 netmask 默认 255.255.255.0，可写 "192.168.1.1"；
# 25.12 及以后必须使用 CIDR 写法：
lan_ip_address="192.168.2.1/24"

# WAN / WAN6 DNS：忽略 DHCP / RA 下发的 DNS，固定使用 DNSPod 公共 DNS（IPv4 / IPv6）：
wan_dns_server="119.29.29.29"
wan6_dns_server="2402:4e00::"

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

# 仅在接口存在、peerdns 未设置或为 1、且 dns 列表为空时改写，避免覆盖用户手工配置。
configure_wan_dns() {
	local section="$1" server="$2" peerdns dns_list

	if ! uci -q get "network.$section" >/dev/null 2>&1; then
		echo "network.$section not found, skip"
		return 0
	fi

	peerdns="$(uci -q get "network.$section.peerdns")"
	dns_list="$(uci -q get "network.$section.dns")"
	if [ -n "$dns_list" ] || { [ -n "$peerdns" ] && [ "$peerdns" != "1" ]; }; then
		echo "network.$section DNS already configured (peerdns=${peerdns:-unset}, dns=${dns_list:-unset}), keep it"
		return 0
	fi

	uci set "network.$section.peerdns=0" || return 1
	uci add_list "network.$section.dns=$server" || return 1
	uci commit network || return 1
	echo "network.$section DNS set to $server (peerdns=0)"
}

# ======================== 执行 ========================
# 三项互相独立，全部尝试执行；任一失败则最终返回非 0，下次开机重试（已成功的项会自动跳过）。
rc=0
configure_lan || rc=1
configure_wan_dns wan "$wan_dns_server" || rc=1
configure_wan_dns wan6 "$wan6_dns_server" || rc=1
exit $rc
