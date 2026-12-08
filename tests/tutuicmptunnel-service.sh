#!/bin/bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
source "$repo/package/luci-app-tutuicmptunnel/root/usr/share/tutuicmptunnel/service.sh"
TUTU_STATE_DIR="$work/state"
TUTU_NET_DIR="$work/net"
TUTU_MODULE_DIR="$work/module"
mkdir -p "$TUTU_STATE_DIR" "$TUTU_NET_DIR/eth0" "$TUTU_NET_DIR/pppoe-wan"

# Model UCI and the two controllers; no network or kernel changes are made.
declare -A cfg
config_load() { return 0; }
config_get() { printf -v "$1" '%s' "${cfg[$2.$3]-${4:-}}"; }
config_get_bool() { config_get "$@"; }
config_list_foreach() {
    local item
    for item in ${cfg[$1.$2]-}; do "$3" "$item"; done
}
config_foreach() {
    local section
    for section in ${sections:-peer1}; do "$1" "$section"; done
    return 0
}
logger() { printf '%s\n' "$*" >> "$work/syslog"; }
record() { printf '<%s>' "$@" >> "$work/commands"; printf '\n' >> "$work/commands"; }
modprobe() { record modprobe "$@"; mkdir -p "$TUTU_MODULE_DIR"; module_role=client; }
rmmod() {
    record rmmod "$@"
    [[ "${fail_remove:-0}" == 0 ]] || return 1
    rmdir "$TUTU_MODULE_DIR"
}
ktuctl() {
    record ktuctl "$@"
    # Model the affected controller: explicit client setup sends a zero timeout.
    if [[ "$1" == client ]]; then return 255; fi
    if [[ "${fail_role:-0}:$1" == '1:server' ]]; then return 23; fi
    if [[ "$1" == server ]]; then module_role=server; fi
    if [[ "$1" == client-add && "$module_role" != client ]]; then return 1; fi
    [[ "${fail_peer:-0}:$1" != '1:client-add' ]]
}
tuctl() {
    record tuctl "$@"
    if [[ "$*" == '-n status' ]]; then return "${bpf_existing:-1}"; fi
    if [[ "${fail_role:-0}:$1" == '1:client' ]]; then return 23; fi
    [[ "${fail_bpf_unload:-0}:$1" != '1:unload' ]]
}
json_init() { : > "$work/status-fields"; }
json_add_boolean() { printf '%s=%s\n' "$1" "$2" >> "$work/status-fields"; }
json_add_string() { printf '%s=%s\n' "$1" "$2" >> "$work/status-fields"; }
json_dump() { cat "$work/status-fields"; }
reset_config() {
    cfg=(
        [main.enabled]=1 [main.backend]=kmod [main.role]=client [main.interfaces]=eth0
        [main.max_age]=60 [peer1.enabled]=1 [peer1.uid]=42
        [peer1.address]=198.51.100.7 [peer1.port]=51820
    )
    sections=peer1 fail_peer=0 fail_role=0 fail_remove=0 fail_bpf_unload=0 bpf_existing=1
    : > "$work/commands"
}
assert_no_state() { [[ ! -f "$TUTU_STATE_DIR/backend" && ! -f "$TUTU_STATE_DIR/applied" ]]; }

reset_config
cfg[peer1.xor_key]=a1b2c3d4
tutu_start
[[ "$(cat "$TUTU_STATE_DIR/backend")" == kmod && -f "$TUTU_STATE_DIR/applied" ]]
grep -Fx '<ktuctl><client-add><uid><42><address><198.51.100.7><port><51820><xor><a1b2c3d4>' "$work/commands"
tutu_status > "$work/status"
grep -Fx 'active=1' "$work/status"
grep -Fx 'module_loaded=1' "$work/status"
if grep -Fx '<ktuctl><client>' "$work/commands"; then echo "Redundant client mode setup executed." >&2; exit 1; fi
tutu_stop
assert_no_state
[[ ! -d "$TUTU_MODULE_DIR" ]]
if tutu_status > "$work/status"; then echo "Inactive service reported active." >&2; exit 1; fi
grep -Fx 'active=0' "$work/status"

reset_config
cfg[main.role]=server cfg[main.max_age]=120 cfg[peer1.icmp_id]=1234
tutu_start
grep -Fx '<ktuctl><server><max-age><120>' "$work/commands"
grep -Fx '<ktuctl><server-add><uid><42><address><198.51.100.7><port><51820><icmp-id><1234>' "$work/commands"
# Invalid reload must leave the previously applied configuration in place.
cfg[peer1.uid]=256
if tutu_start; then echo "Invalid UID accepted." >&2; exit 1; fi
[[ -f "$TUTU_STATE_DIR/applied" && -d "$TUTU_MODULE_DIR" ]]
cfg[main.enabled]=0
tutu_start
assert_no_state

reset_config
cfg[main.role]=server
tutu_start
[[ "$module_role" == server ]]
cfg[main.role]=client
tutu_start
[[ "$module_role" == client && -f "$TUTU_STATE_DIR/applied" ]]
tutu_stop

reset_config
tutu_start
cfg[main.backend]=bpf cfg[main.interfaces]='eth0 pppoe-wan'
tutu_start
[[ "$(cat "$TUTU_STATE_DIR/backend")" == bpf && ! -d "$TUTU_MODULE_DIR" ]]
grep -Fx '<tuctl><load><iface><eth0><iface><pppoe-wan>' "$work/commands"
# Stop must use the OLD interfaces, not newly saved settings.
cfg[main.interfaces]=not-existing
tutu_stop
grep -Fx '<tuctl><unload><iface><eth0><iface><pppoe-wan>' "$work/commands"
assert_no_state

for bad in 'peer1.uid=256' 'peer1.uid=042' 'peer1.port=0' 'peer1.port=65536' \
    'peer1.address=host;touch /tmp/pwned' 'peer1.xor_key=abc' \
    'peer1.xor_key=zz' 'main.backend=invalid' 'main.role=invalid' \
    'main.interfaces=missing' 'main.interfaces=eth0;reboot' 'main.max_age=0'; do
    reset_config
    cfg[${bad%%=*}]=${bad#*=}
    if tutu_start; then echo "Accepted invalid config: $bad" >&2; exit 1; fi
    [[ ! -s "$work/commands" ]]
    assert_no_state
done
reset_config
cfg[main.backend]=bpf cfg[peer1.xor_key]=aabb
if tutu_start; then echo "BPF accepted XOR." >&2; exit 1; fi
assert_no_state

reset_config
sections='peer1 peer2'
cfg[peer2.enabled]=1 cfg[peer2.uid]=42 cfg[peer2.address]=198.51.100.7 cfg[peer2.port]=1234
if tutu_start; then echo "Duplicate UID/address accepted." >&2; exit 1; fi
cfg[peer2.uid]=43 cfg[peer2.port]=51820
if tutu_start; then echo "Duplicate destination accepted." >&2; exit 1; fi
cfg[main.role]=server cfg[peer2.uid]=42 cfg[peer2.address]=203.0.113.1
if tutu_start; then echo "Duplicate server UID accepted." >&2; exit 1; fi

reset_config
fail_role=1 cfg[main.role]=server
if tutu_start; then echo "Failed role setup accepted." >&2; exit 1; fi
grep -Fx 'Backend role setup failed (server, exit 23).' "$TUTU_STATE_DIR/last.log"
if grep -F '<server-add>' "$work/commands"; then echo "Peers applied after role failure." >&2; exit 1; fi
assert_no_state
[[ ! -d "$TUTU_MODULE_DIR" ]]

reset_config
fail_role=1 cfg[main.backend]=bpf
if tutu_start; then echo "Failed BPF role setup accepted." >&2; exit 1; fi
grep -Fx '<tuctl><client>' "$work/commands"
grep -Fx 'Backend role setup failed (client, exit 23).' "$TUTU_STATE_DIR/last.log"
assert_no_state

reset_config
fail_peer=1
if tutu_start; then echo "Failed controller accepted." >&2; exit 1; fi
grep -Fx 'Peer configuration failed (peer1, exit 1).' "$TUTU_STATE_DIR/last.log"
assert_no_state
[[ ! -d "$TUTU_MODULE_DIR" ]]

reset_config
cfg[peer1.address]='::1'
tutu_start
grep -Fx '<ktuctl><client-add><uid><42><address><::1><port><51820>' "$work/commands"
tutu_stop

reset_config
tutu_start
fail_remove=1
if tutu_stop; then echo "Failed module removal accepted." >&2; exit 1; fi
[[ -f "$TUTU_STATE_DIR/backend" ]]
fail_remove=0
tutu_stop
assert_no_state

reset_config
cfg[main.backend]=bpf bpf_existing=0
if tutu_start; then echo "Unmanaged BPF was overwritten." >&2; exit 1; fi
assert_no_state
bpf_existing=1
tutu_start
fail_bpf_unload=1
if tutu_stop; then echo "Failed BPF detach accepted." >&2; exit 1; fi
[[ -f "$TUTU_STATE_DIR/backend" ]]
fail_bpf_unload=0
tutu_stop
assert_no_state

echo "tutuicmptunnel service tests passed (controllers mocked)."
