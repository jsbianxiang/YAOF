#!/bin/sh
# 更新中国大陆 IPv4 / IPv6 网段列表，并热更新 fw4 中的 china_ip_route / china_ip6_route 集合。
# 由 cron 定期执行（默认每周一 04:00）；下载失败、内容异常或 nft 更新失败时保留旧列表，不中断现有规则。
# 日志写入 syslog：logread -e quic-block

PATH=/usr/sbin:/usr/bin:/sbin:/bin

DIR="${QUIC_BLOCK_DIR:-/etc/quic-block}"
LIST4="$DIR/all_cn.txt"
LIST6="$DIR/all_cn_ipv6.txt"
URL4="${QUIC_BLOCK_URL4:-https://ispip.clang.cn/all_cn.txt}"
URL6="${QUIC_BLOCK_URL6:-https://ispip.clang.cn/all_cn_ipv6.txt}"
TMP_DIR="/tmp/quic-block-update"

log() {
	logger -t quic-block "$*" 2>/dev/null || true
}

valid_list4() {
	[ -s "$1" ] || return 1
	grep -q '<' "$1" && return 1
	[ "$(grep -cE '^[0-9]{1,3}(\.[0-9]{1,3}){3}/[0-9]{1,2}$' "$1")" -ge 100 ] || return 1
	return 0
}

valid_list6() {
	[ -s "$1" ] || return 1
	grep -q '<' "$1" && return 1
	[ "$(grep -cE '^[0-9a-fA-F:]+/[0-9]{1,3}$' "$1")" -ge 100 ] || return 1
	return 0
}

fetch_list() {
	url="$1"
	dest="$2"
	if command -v curl >/dev/null 2>&1; then
		curl -fsSL --connect-timeout 10 --max-time 60 "$url" -o "$dest" 2>/dev/null
	elif command -v wget >/dev/null 2>&1; then
		wget -q -T 60 -O "$dest" "$url" 2>/dev/null
	elif command -v uclient-fetch >/dev/null 2>&1; then
		uclient-fetch -q -T 60 -O "$dest" "$url" 2>/dev/null
	else
		return 1
	fi
}

# 热更新 fw4 中已加载的集合；nft -f 为原子事务，失败时旧集合保持不变。
update_set() {
	set_name="$1"
	list_file="$2"
	if ! nft list set inet fw4 "$set_name" >/dev/null 2>&1; then
		log "set $set_name not loaded yet, skip nft update"
		return 0
	fi
	{
		echo "flush set inet fw4 $set_name"
		echo "add element inet fw4 $set_name {"
		awk '!/^[[:space:]]*$/ && !/^[[:space:]]*#/ { printf "    %s,\n", $0 }' "$list_file"
		echo "}"
	} > "$TMP_DIR/$set_name.nft"
	nft -f "$TMP_DIR/$set_name.nft" 2>/dev/null
}

# 下载 -> 校验 -> 比对 -> 热更新 nft -> 替换本地列表文件
update_one() {
	name="$1"
	url="$2"
	list="$3"
	validator="$4"
	tmp="$5"
	set_name="$6"

	if ! fetch_list "$url" "$tmp" || ! "$validator" "$tmp"; then
		log "$name list download/validate failed, keep old list"
		return 0
	fi
	if cmp -s "$tmp" "$list"; then
		log "$name list unchanged"
		return 0
	fi
	if ! update_set "$set_name" "$tmp"; then
		log "$name failed to update set $set_name, keep old list"
		return 0
	fi
	if cp "$tmp" "$list.new" && mv "$list.new" "$list"; then
		log "$name list updated ($set_name)"
	else
		log "$name failed to save list file $list"
	fi
}

mkdir -p "$TMP_DIR" || exit 1

update_one IPv4 "$URL4" "$LIST4" valid_list4 "$TMP_DIR/all_cn.txt" china_ip_route
update_one IPv6 "$URL6" "$LIST6" valid_list6 "$TMP_DIR/all_cn_ipv6.txt" china_ip6_route

rm -f "$TMP_DIR"/all_cn.txt "$TMP_DIR"/all_cn_ipv6.txt "$TMP_DIR"/*.nft 2>/dev/null
exit 0
