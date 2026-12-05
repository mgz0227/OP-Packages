# Sourced by the init script after reading the service UCI options.
SWANCTL_KEY_LINK=/etc/swanctl/private/luci-app-ipsec-server.pem

swanctl_quote() {
	printf '"'
	printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
	printf '"'
}

swanctl_secret() {
	# Encode the literal bytes, including secrets starting with 0x or 0s.
	printf '0x'
	printf '%s' "$1" | hexdump -v -e '1/1 "%02x"'
}

write_swanctl_user() {
	local section="$1" enabled username password
	config_get_bool enabled "$section" enabled 0
	[ "$enabled" = 1 ] || return 0
	config_get username "$section" username
	config_get password "$section" password
	[ -n "$username" ] && [ -n "$password" ] || return 0
	# charon uses the same shared credential type for EAP and XAuth.
	printf '  eap-luci-ipsec-%s {\n    id = %s\n    secret = %s\n  }\n' \
		"$section" "$(swanctl_quote "$username")" "$(swanctl_secret "$password")"
}

# Split overlapping CIDRs at their boundaries so charon tracks each lease
# exactly once. Like swanctl, a host address inside a CIDR is the first lease.
plan_swanctl_pools() {
	awk -v server="$vt_serverip" -v client="$vt_clientip" '
	function cidr(value, role,    octets, parts, n, i, addr, bits, size, net) {
		n = split(value, parts, "/")
		if (n > 2 || split(parts[1], octets, "[.]") != 4) return 0
		bits = n == 2 ? parts[2] : 32
		if (bits !~ /^[0-9]+$/ || bits > 32) return 0
		for (i = 1; i <= 4; i++) {
			if (octets[i] !~ /^[0-9]+$/ || octets[i] > 255) return 0
			addr = addr * 256 + octets[i]
		}
		size = 2 ^ (32 - bits)
		net = int(addr / size) * size
		first[role] = addr + (addr == net && size > 2)
		last[role] = net + size - 1 - (size > 2)
		if (role == 1) gateway = addr
		return 1
	}
	function ipv4(n) {
		return sprintf("%d.%d.%d.%d", int(n/16777216), int(n/65536)%256, int(n/256)%256, n%256)
	}
	BEGIN {
		if (!cidr(server, 1) || !cidr(client, 2)) exit 1
		# At most six boundaries, independent of the size of either subnet.
		b[1] = first[1]; b[2] = last[1]+1
		b[3] = first[2]; b[4] = last[2]+1
		b[5] = gateway; b[6] = gateway+1
		pos = first[1] < first[2] ? first[1] : first[2]
		end = last[1] > last[2] ? last[1] : last[2]
		while (pos <= end) {
			# swanctl limits an explicit IPv4 range to 2^31 - 1 leases.
			stop = end+1 < pos+2147483647 ? end+1 : pos+2147483647
			for (i = 1; i <= 6; i++) if (b[i] > pos && b[i] < stop) stop = b[i]
			xauth = pos >= first[1] && pos <= last[1]
			clients = pos >= first[2] && pos <= last[2]
			if ((xauth || clients) && pos != gateway) {
				scope = xauth && clients ? "shared" : xauth ? "xauth" : "clients"
				name = "luci-ipsec-" scope
				if (++count[scope] > 1) name = name "-" count[scope]
				print scope, name, ipv4(pos) "-" ipv4(stop-1)
				if (clients) client_leases = 1
			}
			pos = stop
		}
		if (!client_leases) exit 1
	}'
}

render_swanctl_config() {
	local pool_plan scope name range xauth_pools='' client_pools=''
	pool_plan=$(plan_swanctl_pools) || {
		echo "Invalid IPv4 VPN pools or no client address remains after reserving the gateway" >&2
		return 1
	}
	while read -r scope name range; do
		case "$scope" in xauth|shared) xauth_pools="${xauth_pools:+$xauth_pools,}$name" ;; esac
		case "$scope" in clients|shared) client_pools="${client_pools:+$client_pools,}$name" ;; esac
	done <<-EOF
		$pool_plan
	EOF
	# A single server address (e.g. /32) reserves only the gateway.
	xauth_pools=${xauth_pools:-$client_pools}
	local ca_file ca_count=0
	if [ "$with_cert" = 1 ]; then
		printf 'authorities {\n'
		for ca_file in /etc/ipsec.d/cacerts/*; do
			[ -f "$ca_file" ] || continue
			case "$ca_file" in
				*.der|*.cer|*.crt) ;;
				*) grep -q '^-----BEGIN CERTIFICATE-----' "$ca_file" || continue ;;
			esac
			ca_count=$((ca_count + 1))
			printf '  luci-ipsec-ca-%s {\n    cacert = %s\n  }\n' \
				"$ca_count" "$(swanctl_quote "$ca_file")"
		done
		printf '}\n'
	fi
	cat <<-EOF
		luci-ipsec-defaults {
		  unique = never
		  rekey_time = 0
		  reauth_time = 0
		  over_time = 60m
		  dpd_delay = 30s
		  proposals = aes128-sha1-modp2048,aes128-sha1-modp1024,3des-sha1-modp1024,3des-sha1-modp1536,default
		}
		luci-ipsec-child {
		  rekey_time = 0
		  life_time = 20m
		  esp_proposals = aes128-sha1,3des-sha1,default
		}
		connections {
		  luci-ipsec-ikev1-xauth : luci-ipsec-defaults {
		    version = 1
		    dpd_delay = 300s
		    pools = $xauth_pools
		    local {
		      auth = psk
		    }
		    remote-1 {
		      auth = psk
		    }
		    remote-2 {
		      auth = xauth
		    }
		    children {
		      luci-ipsec-xauth : luci-ipsec-child {
		        local_ts = 0.0.0.0/0
		      }
		    }
		  }
		  luci-ipsec-ikev2-psk : luci-ipsec-defaults {
		    version = 2
		    pools = $client_pools
		    local {
		      auth = psk
		    }
		    remote {
		      auth = psk
		    }
		    children {
		      luci-ipsec-psk : luci-ipsec-child {
		        local_ts = 0.0.0.0/0
		      }
		    }
		  }
	EOF
	if [ "$with_cert" = 1 ]; then
		cat <<-EOF
			  luci-ipsec-ikev2-eap : luci-ipsec-defaults {
			    version = 2
			    encap = yes
			    fragmentation = yes
			    pools = $client_pools
			    proposals = aes256-sha256-modp1024,aes256-sha1-modp1024,aes128-sha256-modp1024,aes128-sha1-modp1024,aes256-sha256-modp2048,aes256-sha1-modp2048,default
			    send_cert = always
			    local {
			      auth = pubkey
			      id = $(swanctl_quote "@$vpn_domain")
			      certs = $(swanctl_quote "$cert_file")
			    }
			    remote {
			      auth = eap-mschapv2
			      eap_id = %any
			    }
			    children {
			      luci-ipsec-eap : luci-ipsec-child {
			        local_ts = 0.0.0.0/0
			        esp_proposals = aes256-sha256,aes128-sha256,aes256-sha1,aes128-sha1,default
			      }
			    }
			  }
		EOF
	fi
	if [ "$l2tp_enabled" = 1 ]; then
		cat <<-EOF
			  luci-ipsec-l2tp : luci-ipsec-defaults {
			    version = 1
			    encap = yes
			    dpd_delay = 300s
			    local {
			      auth = psk
			    }
			    remote {
			      auth = psk
			    }
			    children {
			      luci-ipsec-l2tp : luci-ipsec-child {
			        mode = transport
			        local_ts = dynamic[udp/1701]
			      }
			    }
			  }
		EOF
	fi
	cat <<-EOF
		}
		pools {
	EOF
	while read -r scope name range; do
		printf '  %s {\n    addrs = %s\n    dns = %s\n  }\n' "$name" "$range" "$vt_gateway"
	done <<-EOF
		$pool_plan
	EOF
	cat <<-EOF
		}
		secrets {
		  ike-luci-ipsec {
		    secret = $(swanctl_secret "$vt_secret")
		  }
	EOF
	config_foreach write_swanctl_user ipsec_users
	printf '}\n'
}

write_swanctl_config() (
	umask 077
	local cert_file="/etc/ipsec.d/certs/$certs_name" key_file="/etc/ipsec.d/private/$private_key"
	local with_cert=0 tmp
	case "$certs_name:$private_key" in
		*/*) logger -t "$CONFIG" 'Expected a certificate and key file name'; return 1 ;;
	esac
	if [ -f "$cert_file" ] && [ -f "$key_file" ]; then
		with_cert=1
	else
		logger -t "$CONFIG" 'IKEv2 EAP requires the configured certificate and private key'
	fi
	config_load "$CONFIG" || return 1
	mkdir -p "${SWANCTL_CONFIG_FILE%/*}" || return 1
	tmp=$(mktemp "${SWANCTL_CONFIG_FILE}.XXXXXX") || return 1
	trap 'rm -f "$tmp"' EXIT
	render_swanctl_config > "$tmp" || return 1
	if [ "$with_cert" = 1 ]; then
		ln -sf "$key_file" "$SWANCTL_KEY_LINK" || return 1
	else
		rm -f "$SWANCTL_KEY_LINK" || return 1
	fi
	mv -f "$tmp" "$SWANCTL_CONFIG_FILE"
)

remove_swanctl_config() {
	rm -f "$SWANCTL_CONFIG_FILE" "$SWANCTL_KEY_LINK"
}
