#!/usr/bin/env bash
# Isolated boot-resync state-machine tests; no ADB or physical device actions.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
source <(sed -n '/^late_power_state() {$/,/^($/p' "$here/service.sh" | sed '$d')
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
NOSCREENFIX="$tmp/disabled"
scenario=normal
state=on
locked=0
keys=0
logs=""
rate=120.000000
writes=0
getprop() {
    case "$1" in
        sys.boot_completed) printf '1\n' ;;
        ro.build.fingerprint)
            if [ "$scenario" = wrong_device ]; then printf 'other\n'
            else printf 'Pico/Phoenix_ovs/PICOA8110:10/5.13.7/smartcm.1761817909:user/dev-keys\n'; fi ;;
        ro.boot.dtbo_idx) printf '7\n' ;;
        sys.pvr.display.type) printf '%s\n' "$rate" ;;
        persist.pvr.display.type) printf 'jdi493120\n' ;;
    esac
}
setprop() {
    [ "$*" = 'sys.pvr.display.type 120.000000' ] || return 1
    writes=$((writes+1))
    if [ "$scenario" != stale_race ]; then rate=120.000000; fi
}
grep() {
    if [ "${*: -1}" = /sys/kernel/debug/dri/0/state ]; then
        [ "$scenario" != wrong_drm ]
    else
        command grep "$@"
    fi
}
dumpsys() {
    case "$state" in
        on) printf '  mWakefulness=Awake\nDisplay Power: state=ON\n' ;;
        off) printf '  mWakefulness=Asleep\nDisplay Power: state=OFF\n' ;;
        *) printf '  mWakefulness=Dozing\nDisplay Power: state=DOZE\n' ;;
    esac
}
vsleep_owned() { [ "$scenario" = vsleep ]; }
mkdir() {
    [ "$1" = /dev/.pico4_120hz_b9665_late_resync ] || return 1
    [ "$locked" -eq 0 ] || return 1
    locked=1
}
input() {
    [ "$*" = 'keyevent KEYCODE_POWER' ]
    keys=$((keys+1))
    if [ "$scenario" = stuck_off_request ]; then return 0; fi
    if [ "$state" = on ]; then state=off
    elif [ "$scenario" != stuck_on_request ]; then state=on; fi
}
sleep() {
    if [ "$scenario" = wearer_woke ] && [ "$1" = 3 ]; then state=on; fi
}
log() { logs="$logs $*"; }
assert_has() { case "$logs" in *"$1"*) ;; *) printf 'missing log: %s\n' "$logs"; exit 1;; esac; }
run_case() (
    scenario=$1
    case "$scenario" in
        asleep) state=off ;;
        unknown) state=unknown ;;
        opt_out) command touch "$NOSCREENFIX" ;;
        stale72|stale_race) rate=72.000000 ;;
        wrong_rate) rate=60.000000 ;;
    esac
    result=0
    late_panel_resync || result=$?
    case "$scenario" in
        normal)
            [ "$result" = 0 ] && [ "$keys" = 2 ] && [ "$state" = on ]
            assert_has 'PASS screen ON/120 verified'
            late_panel_resync
            [ "$keys" = 2 ]
            assert_has 'already attempted this boot' ;;
        wearer_woke)
            [ "$result" = 0 ] && [ "$keys" = 1 ] && [ "$state" = on ]
            assert_has 'PASS screen ON/120 verified' ;;
        stuck_off_request)
            [ "$result" = 1 ] && [ "$keys" = 1 ]
            assert_has 'did not confirm OFF' ;;
        stuck_on_request)
            [ "$result" = 1 ] && [ "$keys" = 2 ]
            assert_has 'FAIL screen ON/120 not confirmed' ;;
        stale72)
            [ "$result" = 0 ] && [ "$keys" = 2 ] && [ "$writes" = 1 ]
            assert_has 'realigned stale reporting prop'
            assert_has 'PASS screen ON/120 verified' ;;
        stale_race)
            [ "$result" = 2 ] && [ "$keys" = 0 ] && [ "$writes" = 1 ]
            assert_has 'deferred logical rate not ready' ;;
        wrong_device|wrong_drm|wrong_rate)
            [ "$result" = 2 ] && [ "$keys" = 0 ] && [ "$writes" = 0 ] ;;
        *) [ "$result" = 0 ] && [ "$keys" = 0 ] && [ "$writes" = 0 ] ;;
    esac
    printf 'PASS %s\n' "$scenario"
)
for scenario in normal wearer_woke stuck_off_request stuck_on_request asleep unknown wrong_device wrong_rate wrong_drm vsleep stale72 stale_race opt_out; do
    run_case "$scenario"
done
