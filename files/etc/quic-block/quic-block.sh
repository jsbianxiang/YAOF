#!/bin/sh
# fw4 include script：禁用非中国大陆 IP 的 QUIC（UDP 443），强制客户端回退 TCP。
# 由 firewall 的 include 段在每次 fw4 启动/重载后执行，此时 table inet fw4 已存在。
# 规则匹配 LAN 转发流量（含直连 WAN 与 TUN/fake-ip 出接口）：国内 IP 放行，其余 REJECT。

LIST4="${QUIC_BLOCK_LIST4:-/etc/quic-block/all_cn.txt}"
LIST6="${QUIC_BLOCK_LIST6:-/etc/quic-block/all_cn_ipv6.txt}"
NFT_FILE="${QUIC_BLOCK_NFT_FILE:-/tmp/quic-block.nft}"

if [ ! -s "$LIST4" ]; then
	logger -t quic-block "IPv4 list not found: $LIST4"
	exit 0
fi

{
	echo "define china_ip4 = {"
	awk '!/^[[:space:]]*$/ && !/^[[:space:]]*#/ { printf "    %s,\n", $0 }' "$LIST4"
	echo "}"
	echo "add set inet fw4 china_ip_route { type ipv4_addr; flags interval; auto-merge; }"
	echo "add element inet fw4 china_ip_route \$china_ip4"
	echo 'insert rule inet fw4 forward position 0 iifname "br-lan" meta nfproto ipv4 udp dport 443 ip daddr != @china_ip_route ip daddr != { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 100.64.0.0/10, 169.254.0.0/16 } counter reject comment "quic-block"'

	if [ -s "$LIST6" ]; then
		echo "define china_ip6 = {"
		awk '!/^[[:space:]]*$/ && !/^[[:space:]]*#/ { printf "    %s,\n", $0 }' "$LIST6"
		echo "}"
		echo "add set inet fw4 china_ip6_route { type ipv6_addr; flags interval; auto-merge; }"
		echo "add element inet fw4 china_ip6_route \$china_ip6"
		echo 'insert rule inet fw4 forward position 0 iifname "br-lan" meta nfproto ipv6 udp dport 443 ip6 daddr != @china_ip6_route ip6 daddr != { fe80::/10, ff00::/8 } counter reject comment "quic-block"'
	fi
} > "$NFT_FILE"

if ! nft -f "$NFT_FILE"; then
	logger -t quic-block "failed to load nftables rules from $NFT_FILE"
fi
exit 0
