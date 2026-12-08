# Both controllers configure a global kernel data plane and exit immediately.
TUTU_STATE_DIR=/var/run/tutuicmptunnel
TUTU_NET_DIR=/sys/class/net
TUTU_MODULE_DIR=/sys/module/tutuicmptunnel

tutu_error() {
	printf '%s\n' "$*" >> "$TUTU_STATE_DIR/last.log"
	logger -t tutuicmptunnel "$*"
	return 1
}

tutu_uint() {
	case "$1" in ''|*[!0-9]*) return 1 ;; esac
	# Upstream parses base 0: reject octal-looking values instead of changing them.
	case "$1" in 0|[1-9]*) ;; *) return 1 ;; esac
	[ "${#1}" -le 10 ] && [ "$1" -ge "$2" ] && [ "$1" -le "$3" ]
}

tutu_iface() {
	case "$1" in ''|*[!a-zA-Z0-9_.:-]*|[-.:]*) tutu_invalid=1; return ;; esac
	if [ "${#1}" -gt 15 ] || [ ! -d "$TUTU_NET_DIR/$1" ]; then
		tutu_invalid=1
		return
	fi
	case " $tutu_interfaces " in *" $1 "*) return ;; esac
	tutu_interfaces="${tutu_interfaces:+$tutu_interfaces }$1"
}

tutu_validate_peer() {
	local section="$1" enabled uid address port xor_key icmp_id key target
	config_get_bool enabled "$section" enabled 0
	[ "$enabled" = 1 ] || return 0
	config_get uid "$section" uid
	config_get address "$section" address
	config_get port "$section" port
	config_get xor_key "$section" xor_key
	config_get icmp_id "$section" icmp_id 0
	if ! tutu_uint "$uid" 0 255 || ! tutu_uint "$port" 1 65535 ||
		! tutu_uint "$icmp_id" 0 65535; then
		tutu_invalid=1
	fi
	case "$address" in ''|[-.%]*|*[!a-zA-Z0-9:._%-]*) tutu_invalid=1 ;; esac
	[ "${#address}" -le 253 ] || tutu_invalid=1
	if [ -n "$xor_key" ]; then
		case "$xor_key" in *[!0-9a-fA-F]*) tutu_invalid=1 ;; esac
		if [ "$tutu_backend" != kmod ] || [ "${#xor_key}" -gt 128 ] ||
			[ $((${#xor_key} % 2)) != 0 ]; then
			tutu_invalid=1
		fi
	fi
	if [ "$tutu_role" = server ]; then key="$uid"; else key="$uid@$address"; fi
	case " $tutu_keys " in *" $key "*) tutu_invalid=1 ;; esac
	tutu_keys="$tutu_keys $key"
	if [ "$tutu_role" = client ]; then
		target="$address@$port"
		case " $tutu_targets " in *" $target "*) tutu_invalid=1 ;; esac
		tutu_targets="$tutu_targets $target"
	fi
	tutu_peers=$((tutu_peers + 1))
}

tutu_apply_peer() {
	local section="$1" enabled uid address port xor_key icmp_id result
	[ "$tutu_invalid" = 0 ] || return 0
	config_get_bool enabled "$section" enabled 0
	[ "$enabled" = 1 ] || return 0
	config_get uid "$section" uid
	config_get address "$section" address
	config_get port "$section" port
	config_get xor_key "$section" xor_key
	config_get icmp_id "$section" icmp_id 0
	set -- "$tutu_role-add" uid "$uid" address "$address" port "$port"
	[ "$tutu_role" != server ] || set -- "$@" icmp-id "$icmp_id"
	[ -z "$xor_key" ] || set -- "$@" xor "$xor_key"
	# Use argv, not shell evaluation or the controller's script interpreter.
	if "$tutu_ctl" "$@" >> "$TUTU_STATE_DIR/last.log" 2>&1; then
		return 0
	else
		result=$?
		tutu_invalid=1
		tutu_error "Peer configuration failed ($section, exit $result)."
	fi
}

tutu_stop() {
	local backend interfaces iface
	[ -f "$TUTU_STATE_DIR/backend" ] || return 0
	backend=$(cat "$TUTU_STATE_DIR/backend")
	case "$backend" in
		kmod)
			if [ -d "$TUTU_MODULE_DIR" ]; then
				rmmod tutuicmptunnel >> "$TUTU_STATE_DIR/last.log" 2>&1 ||
					{ tutu_error "Cannot unload tutuicmptunnel module; runtime state retained."; return 1; }
			fi
			;;
		bpf)
			interfaces=$(cat "$TUTU_STATE_DIR/interfaces") || return 1
			set -- unload
			for iface in $interfaces; do set -- "$@" iface "$iface"; done
			tuctl "$@" >> "$TUTU_STATE_DIR/last.log" 2>&1 ||
				{ tutu_error "Cannot detach tutuicmptunnel BPF; runtime state retained."; return 1; }
			;;
		*) tutu_error "Invalid recorded backend."; return 1 ;;
	esac
	rm -f "$TUTU_STATE_DIR/backend" "$TUTU_STATE_DIR/interfaces" "$TUTU_STATE_DIR/applied"
	logger -t tutuicmptunnel "Stopped."
}

tutu_start() {
	local enabled iface result
	: > "$TUTU_STATE_DIR/last.log"
	config_load tutuicmptunnel || { tutu_error "Cannot load UCI configuration."; return 1; }
	config_get_bool enabled main enabled 0
	[ "$enabled" = 1 ] || { tutu_stop; return $?; }
	config_get tutu_backend main backend kmod
	config_get tutu_role main role client
	config_get tutu_age main max_age 60
	case "$tutu_backend" in
		kmod) tutu_ctl=ktuctl ;;
		bpf) tutu_ctl=tuctl ;;
		*) tutu_error "Invalid backend."; return 1 ;;
	esac
	case "$tutu_role" in client|server) ;; *) tutu_error "Invalid role."; return 1 ;; esac
	command -v "$tutu_ctl" >/dev/null 2>&1 ||
		{ tutu_error "Missing controller: $tutu_ctl."; return 1; }
	tutu_uint "$tutu_age" 1 4294967295 ||
		{ tutu_error "Invalid session max age."; return 1; }
	tutu_invalid=0 tutu_interfaces= tutu_keys= tutu_targets= tutu_peers=0
	config_list_foreach main interfaces tutu_iface
	[ -n "$tutu_interfaces" ] && [ "$tutu_invalid" = 0 ] ||
		{ tutu_error "Select at least one existing network device."; return 1; }
	config_foreach tutu_validate_peer peer
	[ "$tutu_invalid" = 0 ] && [ "$tutu_peers" -gt 0 ] ||
		{ tutu_error "Invalid, duplicate or missing enabled peer; XOR requires kmod."; return 1; }

	# Validate first, then stop using the old backend and old interface snapshot.
	tutu_stop || return 1
	if [ "$tutu_backend" = kmod ]; then
		if [ -d "$TUTU_MODULE_DIR" ]; then
			rmmod tutuicmptunnel >> "$TUTU_STATE_DIR/last.log" 2>&1 ||
				{ tutu_error "Cannot reset tutuicmptunnel module."; return 1; }
		fi
		modprobe tutuicmptunnel >> "$TUTU_STATE_DIR/last.log" 2>&1 ||
			{ tutu_error "Cannot load tutuicmptunnel module."; return 1; }
	elif tuctl -n status >/dev/null 2>&1; then
		tutu_error "Unmanaged BPF configuration exists; unload it before enabling LuCI."
		return 1
	fi
	printf '%s\n' "$tutu_backend" > "$TUTU_STATE_DIR/backend"
	printf '%s\n' "$tutu_interfaces" > "$TUTU_STATE_DIR/interfaces"
	set -- load
	for iface in $tutu_interfaces; do set -- "$@" iface "$iface"; done
	if ! "$tutu_ctl" "$@" >> "$TUTU_STATE_DIR/last.log" 2>&1; then
		tutu_error "Backend interface setup failed."
		tutu_stop
		return 1
	fi
	set -- "$tutu_role"
	[ "$tutu_role" != server ] || set -- "$@" max-age "$tutu_age"
	tutu_invalid=0
	# A freshly reloaded module already has client mode and a valid timeout.
	if [ "$tutu_backend:$tutu_role" = kmod:client ]; then
		printf '%s\n' 'Using the freshly loaded module default client mode.' >> "$TUTU_STATE_DIR/last.log"
	elif "$tutu_ctl" "$@" >> "$TUTU_STATE_DIR/last.log" 2>&1; then
		:
	else
		result=$?
		tutu_error "Backend role setup failed ($tutu_role, exit $result)."
		tutu_stop
		return 1
	fi
	config_foreach tutu_apply_peer peer
	if [ "$tutu_invalid" != 0 ]; then
		tutu_error "Backend configuration failed."
		tutu_stop
		return 1
	fi
	touch "$TUTU_STATE_DIR/applied"
	logger -t tutuicmptunnel "Configuration applied ($tutu_backend, $tutu_role, $tutu_peers peers)."
}

tutu_status() {
	local backend= active=0 kmod=0 bpf=0 module=0 output= logs=
	command -v ktuctl >/dev/null 2>&1 && kmod=1
	command -v tuctl >/dev/null 2>&1 && bpf=1
	[ ! -d "$TUTU_MODULE_DIR" ] || module=1
	if [ -f "$TUTU_STATE_DIR/backend" ]; then
		backend=$(cat "$TUTU_STATE_DIR/backend")
		case "$backend" in
			kmod) output=$(ktuctl -n status 2>&1) && active=1 ;;
			bpf) output=$(tuctl -n status 2>&1) && active=1 ;;
		esac
	fi
	[ -f "$TUTU_STATE_DIR/applied" ] || active=0
	output=$(printf '%s' "$output" | head -c 16384)
	[ ! -f "$TUTU_STATE_DIR/last.log" ] || logs=$(tail -n 80 "$TUTU_STATE_DIR/last.log")
	json_init
	json_add_boolean active "$active"
	json_add_boolean kmod_available "$kmod"
	json_add_boolean bpf_available "$bpf"
	json_add_boolean module_loaded "$module"
	json_add_string backend "$backend"
	json_add_string status "$output"
	json_add_string log "$logs"
	json_dump
	[ "$active" = 1 ]
}
