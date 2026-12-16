#!/bin/sh
# 出厂默认设置：LAN 地址、WAN / WAN6 DNS。
# 放在 /etc/uci-defaults/ 下，首次开机由 /etc/init.d/boot 的 uci_apply_defaults() 执行；
# 返回 0 后脚本会被自动删除，因此正常情况下只生效一次。

# ---- LAN 地址 ----
# 24.10 及更早版本 netmask 默认为 255.255.255.0，可写 "192.168.1.1"；
# 25.12 及以后必须使用 CIDR 写法：
lan_ip_address="192.168.2.1/24"

# ---- WAN / WAN6 DNS ----
# 忽略 DHCP / RA 下发的 DNS，改为固定使用 DNSPod 公共 DNS（IPv4 / IPv6）：
wan_dns_server="119.29.29.29"
wan6_dns_server="2402:4e00::"

# 日志写入脚本专属文件，避免与其他 uci-defaults 脚本共用 /tmp/setup.log 互相截断。
exec >/tmp/99-custom.log 2>&1

[ -n "$lan_ip_address" ] || exit 0

# 仅在 LAN 地址为空或仍是 OpenWrt 默认值时改写：
# 保留配置升级（sysupgrade 不擦除配置）后本脚本会随新固件再次执行，
# 此时若用户已手工改过 LAN 地址，不应被重置回出厂值。
current_ipaddr="$(uci -q get network.lan.ipaddr)"
case "$current_ipaddr" in
	""|"192.168.1.1"|"192.168.1.1/24")
		uci set network.lan.proto='static' || exit 1
		uci set network.lan.ipaddr="$lan_ip_address" || exit 1
		uci commit network || exit 1
		echo "LAN address set to $lan_ip_address"
		;;
	"$lan_ip_address")
		echo "LAN address already set to $lan_ip_address"
		;;
	*)
		echo "LAN address already customized ($current_ipaddr), keep it"
		;;
esac

# 仅在接口存在、peerdns 未设置或为 1、且 dns 列表为空时改写，避免覆盖用户手工配置。
apply_wan_dns() {
	_section="$1"
	_server="$2"

	if ! uci -q get "network.${_section}" >/dev/null 2>&1; then
		echo "network.${_section} not found, skip"
		return 0
	fi

	_peerdns="$(uci -q get "network.${_section}.peerdns")"
	_dns_list="$(uci -q get "network.${_section}.dns")"
	if { [ -z "$_peerdns" ] || [ "$_peerdns" = "1" ]; } && [ -z "$_dns_list" ]; then
		uci set "network.${_section}.peerdns=0" || return 1
		uci add_list "network.${_section}.dns=${_server}" || return 1
		uci commit network || return 1
		echo "${_section} DNS set to ${_server} (peerdns=0)"
	else
		echo "${_section} DNS already configured (peerdns=${_peerdns:-unset}, dns=${_dns_list:-unset}), keep it"
	fi
}

apply_wan_dns wan "$wan_dns_server" || exit 1
apply_wan_dns wan6 "$wan6_dns_server" || exit 1

# 必须返回 0：uci-defaults 只在脚本退出码为 0 时把它删掉。
# 上面的 uci 操作失败时会提前 exit 1，脚本保留在 /etc/uci-defaults/ 中，下次开机重试。
exit 0
