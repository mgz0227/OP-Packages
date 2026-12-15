#!/bin/sh
# Run explicitly on older firmware, before installing strongswan-swanctl.
set -eu

file=${1:-/lib/functions/procd.sh}
if [ ! -f "$file" ] || [ -L "$file" ]; then
	echo "Expected a regular procd shell library: $file" >&2
	exit 1
fi

# Match only the optional instance name. Other procd helpers need their shift.
line=$(sed -n '/^_procd_open_instance() {$/ { n; p; }' "$file")
case "$line" in
	'	local name="${1:-}"'|'	local name="$1"') exit 0 ;;
	'	local name="$1"; shift') ;;
	*) echo "Unrecognized _procd_open_instance in $file" >&2; exit 1 ;;
esac

tmp=$(mktemp "$file.XXXXXX")
trap 'rm -f "$tmp"' EXIT
cp -p "$file" "$tmp"
sed '/^_procd_open_instance() {$/ { n; s/^	local name="\$1"; shift$/	local name="${1:-}"/; }' "$file" > "$tmp"
sh -n "$tmp"
mv -f "$tmp" "$file"
