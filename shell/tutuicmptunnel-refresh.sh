#!/bin/sh
set -eu
umask 077

fail() {
	logger -t tutu-refresh "$1"
	exit 1
}

config=${1:-/etc/tutuicmptunnel/refresh.conf}
[ -r "$config" ] || fail 'Refresh configuration is missing.'
. "$config"
export TUTUICMPTUNNEL_PWHASH_MEMLIMIT=1048576

[ -n "${SERVER:-}" ] || fail 'Control server is required.'
PSK=${PSK:-}
[ "${#PSK}" -ge 8 ] || fail 'Control PSK must contain at least 8 characters.'

uint() {
	case "$1" in ''|*[!0-9]*|0[0-9]*) return 1 ;; esac
	[ "${#1}" -le 5 ] && [ "$1" -ge "$2" ] && [ "$1" -le "$3" ]
}

uint "${SERVER_PORT:-}" 1 65535 || fail 'Invalid control port.'
uint "${TUTU_UID:-}" 0 255 || fail 'Invalid peer UID.'
uint "${TUNNEL_PORT:-}" 1 65535 || fail 'Invalid peer UDP port.'
uint "${ICMP_ID:-0}" 0 65535 || fail 'Invalid ICMP ID.'
XOR_KEY=${XOR_KEY:-}
case "$XOR_KEY" in *[!0-9a-fA-F]*) fail 'Invalid hexadecimal XOR key.' ;; esac
[ "${#XOR_KEY}" -le 128 ] && [ $((${#XOR_KEY} % 2)) -eq 0 ] ||
	fail 'XOR key must contain at most 128 characters, in pairs.'

command -v tuctl_client >/dev/null 2>&1 || fail 'tuctl_client is not installed.'
exec 9>/var/lock/tutuicmptunnel-refresh.lock
flock -n 9 || exit 0

# The server substitutes the observed request source address for @client_ip@.
request="server-add uid $TUTU_UID address @client_ip@ port $TUNNEL_PORT icmp-id ${ICMP_ID:-0}"
[ -z "$XOR_KEY" ] || request="$request xor $XOR_KEY"
if printf '%s\n' "$request" | tuctl_client -4 psk "$PSK" \
	server "$SERVER" server-port "$SERVER_PORT" max-retries 2 script - >/dev/null 2>&1; then
	logger -t tutu-refresh 'Client address notification succeeded.'
else
	result=$?
	fail "Client address notification failed (exit $result)."
fi
