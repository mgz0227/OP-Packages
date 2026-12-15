#!/bin/sh
set -eu
fix=$(dirname "$0")/../openwrt-patches/fix-procd.sh
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
file=$fixture/procd.sh

cat > "$file" <<'EOF'
other_helper() {
	local name="$1"; shift
	echo "$name $1"
}
_procd_open_instance() {
	local name="$1"; shift
	_PROCD_INSTANCE_SEQ="$(($_PROCD_INSTANCE_SEQ + 1))"
	name="${name:-instance$_PROCD_INSTANCE_SEQ}"
	json_add_object "$name"
}
EOF
sh "$fix" "$file"
cp "$file" "$fixture/expected"
sh "$fix" "$file"
cmp "$file" "$fixture/expected"

. "$file"
_PROCD_INSTANCE_SEQ=0
json_add_object() { instance=$1; }
_procd_open_instance
[ "$instance" = instance1 ]
_procd_open_instance custom
[ "$instance" = custom ]
_procd_open_instance ''
[ "$instance" = instance3 ]
[ "$(other_helper first second)" = 'first second' ]

printf '%s\n' '_procd_open_instance() { custom_handler; }' > "$file"
cp "$file" "$fixture/expected"
if sh "$fix" "$file" 2>/dev/null; then exit 1; fi
cmp "$file" "$fixture/expected"
echo 'procd instance checks passed'
