#!/bin/bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export TUTU_REFRESH_TEST_DIR="$work"
script="$repo/shell/tutuicmptunnel-refresh.sh"

logger() { printf '%s\n' "$*" >> "$TUTU_REFRESH_TEST_DIR/log"; }
flock() { return "${TUTU_REFRESH_LOCK_RESULT:-0}"; }
tuctl_client() {
    [[ "$(printenv TUTUICMPTUNNEL_PWHASH_MEMLIMIT)" == 1048576 ]] || return 9
    printf '%s\n' "$@" > "$TUTU_REFRESH_TEST_DIR/args"
    command cat > "$TUTU_REFRESH_TEST_DIR/request"
    return "${TUTU_REFRESH_CLIENT_RESULT:-0}"
}
export -f logger flock tuctl_client
printf "SERVER='198.51.100.7'\nSERVER_PORT=3321\nPSK='test-psk-secret'\nTUTU_UID=42\nTUNNEL_PORT=51820\nICMP_ID=1234\nXOR_KEY='00a1'\n" > "$work/config"

# Redirect the lock descriptor to the test directory, leaving the script intact.
sed "s|/var/lock/tutuicmptunnel-refresh.lock|$work/refresh.lock|" "$script" > "$work/refresh.sh"
bash "$work/refresh.sh" "$work/config"
grep -Fx 'server-add uid 42 address @client_ip@ port 51820 icmp-id 1234 xor 00a1' "$work/request"
grep -Fx 'Client address notification succeeded.' <(sed 's/^-t tutu-refresh //' "$work/log")
if grep -E 'test-psk-secret|00a1' "$work/log"; then echo 'Secret leaked into log.' >&2; exit 1; fi
if grep -E '^server;' "$work/request"; then echo 'Server mode was reset.' >&2; exit 1; fi

if TUTU_REFRESH_CLIENT_RESULT=7 bash "$work/refresh.sh" "$work/config"; then exit 1; fi
grep -F 'notification failed (exit 7).' "$work/log"

rm "$work/request"
TUTU_REFRESH_LOCK_RESULT=1 bash "$work/refresh.sh" "$work/config"
[[ ! -f "$work/request" ]]

for setting in "XOR_KEY='abc'" 'TUTU_UID=256' 'TUNNEL_PORT=0' "PSK=''"; do
    cp "$work/config" "$work/invalid"
    printf '%s\n' "$setting" >> "$work/invalid"
    if bash "$work/refresh.sh" "$work/invalid"; then echo "Accepted invalid $setting" >&2; exit 1; fi
    [[ ! -f "$work/request" ]]
done
echo 'tuctl_client refresh script tests passed (client and logger mocked).'
