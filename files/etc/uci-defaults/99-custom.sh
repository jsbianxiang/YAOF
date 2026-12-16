#!/bin/sh
# 出厂默认设置：LAN 地址、WAN / WAN6 DNS、防火墙 NAT6、FlowCone。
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

# 防火墙：开启 IPv6 NAT（nat6）：
firewall_nat6="1"

# FlowCone（eBPF FullCone NAT）：启用 IPv6 并指定接口（R2S 为 eth0）：
flowcone_enable_v6="1"
flowcone_interface="eth0"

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

# 仅在 firewall defaults 段存在且 nat6 未开启时改写。
configure_firewall_nat6() {
	local current

	if ! uci -q get firewall.@defaults[0] >/dev/null 2>&1; then
		echo "firewall.@defaults[0] not found, skip"
		return 0
	fi

	current="$(uci -q get firewall.@defaults[0].nat6)"
	if [ "$current" = "$firewall_nat6" ]; then
		echo "firewall nat6 already $firewall_nat6"
		return 0
	fi
	if [ -n "$current" ] && [ "$current" != "0" ]; then
		echo "firewall nat6 already customized ($current), keep it"
		return 0
	fi

	uci set "firewall.@defaults[0].nat6=$firewall_nat6" || return 1
	uci commit firewall || return 1
	echo "firewall nat6 set to $firewall_nat6"
}

# 仅在 flowcone.config 段存在时改写；enable_v6 未开启则设为 1，interface 为空才写入，避免覆盖用户配置。
configure_flowcone() {
	local changed=0 enable_v6 iface

	if ! uci -q get flowcone.config >/dev/null 2>&1; then
		echo "flowcone.config not found, skip"
		return 0
	fi

	enable_v6="$(uci -q get flowcone.config.enable_v6)"
	if [ "$enable_v6" = "$flowcone_enable_v6" ]; then
		echo "flowcone enable_v6 already $flowcone_enable_v6"
	elif [ -n "$enable_v6" ] && [ "$enable_v6" != "0" ]; then
		echo "flowcone enable_v6 already customized ($enable_v6), keep it"
	else
		uci set "flowcone.config.enable_v6=$flowcone_enable_v6" || return 1
		echo "flowcone enable_v6 set to $flowcone_enable_v6"
		changed=1
	fi

	iface="$(uci -q get flowcone.config.interface)"
	if [ -n "$iface" ]; then
		echo "flowcone interface already set ($iface), keep it"
	else
		uci set "flowcone.config.interface=$flowcone_interface" || return 1
		echo "flowcone interface set to $flowcone_interface"
		changed=1
	fi

	[ "$changed" = "1" ] || return 0
	uci commit flowcone || return 1
}

# ======================== 执行 ========================
# 五项互相独立，全部尝试执行；任一失败则最终返回非 0，下次开机重试（已成功的项会自动跳过）。
rc=0
configure_lan || rc=1
configure_wan_dns wan "$wan_dns_server" || rc=1
configure_wan_dns wan6 "$wan6_dns_server" || rc=1
configure_firewall_nat6 || rc=1
configure_flowcone || rc=1
exit $rc
