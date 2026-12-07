# This plug-in used to launch starter directly, outside of procd.
legacy_app_connections() {
	[ -r /etc/ipsec.conf ] || return 1
	awk '
		$1 == "include" || $1 == "ca" { unknown = 1 }
		$1 == "conn" {
			if ($2 !~ /^(%default|Non-L2TP|IKEv1-PSK-XAuth|IKEv2-PSK|ikev2-EAP|L2TP-IKEv1-PSK)$/) unknown = 1
			seen[$2]++
		}
		END { exit (unknown || !seen["Non-L2TP"] || !seen["IKEv1-PSK-XAuth"] || !seen["IKEv2-PSK"] || !seen["ikev2-EAP"]) }
	' /etc/ipsec.conf
}

running_pidfile() {
	local pid
	[ -r "$1" ] && read -r pid < "$1" || return 1
	case "$pid" in ''|0|1|*[!0-9]*) return 1 ;; esac
	[ -r "/proc/$pid/comm" ] && [ "$(cat "/proc/$pid/comm")" = "$2" ] || return 1
	printf '%s\n' "$pid"
}

retire_legacy_starter() {
	local starter charon services tries=20
	starter=$(running_pidfile /var/run/starter.charon.pid starter) || return 0
	charon=$(running_pidfile /var/run/charon.pid charon) || {
		echo "Starter $starter is active but its charon child could not be verified" >&2
		return 1
	}
	# A registered starter belongs to its service, including custom init scripts.
	services=$(ubus call service list) || return 1
	if printf '%s\n' "$services" | jsonfilter -e '@.*.instances.*.pid' | grep -Fxq "$starter" ||
	   [ "$(awk '/^PPid:/ {print $2}' "/proc/$starter/status")" != 1 ] ||
	   [ "$(awk '/^PPid:/ {print $2}' "/proc/$charon/status")" != "$starter" ] ||
	   [ "$(tr '\000' '\n' < "/proc/$starter/cmdline")" != "$(printf '%s\n' /usr/lib/ipsec/starter --daemon charon --nofork)" ] ||
	   ! legacy_app_connections; then
		echo "Another strongSwan starter (PID $starter) is active. Check its connections before switching to swanctl." >&2
		return 1
	fi

	# TERM lets starter shut down its own child and release the PID files and sockets.
	[ "$(running_pidfile /var/run/starter.charon.pid starter)" = "$starter" ] || return 1
	logger -t "$CONFIG" "Migrating legacy starter $starter and charon $charon to swanctl"
	kill -TERM "$starter" || return 1
	while [ -d "/proc/$starter" ] || [ -d "/proc/$charon" ]; do
		[ "$tries" -gt 0 ] || { echo "Legacy strongSwan processes did not exit" >&2; return 1; }
		sleep 1
		tries=$((tries - 1))
	done
}

ensure_charon() {
	local instances running tries=15
	case "$(uci -q get ipsec.globals.enabled)" in
		0|off|false|no|disabled) echo "The shared swanctl service is disabled in /etc/config/ipsec" >&2; return 1 ;;
	esac
	retire_legacy_starter || return 1
	swanctl --stats >/dev/null 2>&1 && return 0

	# An unchanged procd instance can remain in its crash loop after the
	# old daemon is gone. Clear only a registered, stopped swanctl instance.
	instances=$(ubus call service list '{"name":"swanctl"}') || return 1
	running=$(printf '%s\n' "$instances" | jsonfilter -e '@.swanctl.instances.*.running')
	if [ "$running" = false ]; then
		/etc/init.d/swanctl stop || return 1
	fi
	sh /etc/rc.common /usr/share/luci-app-ipsec-server/swanctl.init start_named || return 1
	while ! swanctl --stats >/dev/null 2>&1; do
		if [ "$tries" -eq 0 ]; then
			echo 'swanctl did not become ready. VICI and procd reported:' >&2
			swanctl --stats 2>&1 | tail -n 5 >&2
			ubus call service list '{"name":"swanctl"}' >&2
			return 1
		fi
		sleep 1
		tries=$((tries - 1))
	done
}
