#!/system/bin/sh
# Pico4 120Hz Display Unlock - boot-time fix
#
# The zero-switch design keeps the panel locked to the 120 Hz config, so the
# vendor's fps-change confirmation never fires and sys.pvr.display.type stays
# at the boot default (72). Also write the authoritative configuration-service
# keys (fresh installs carry sdk_refreshRate=90) and the persistent panel type.

# Magisk normally exports MODDIR for module scripts. Fall back to the fixed
# module id so the one-shot resync marker is never silently missed on an
# install path that does not.
MODDIR="${MODDIR:-/data/adb/modules/pico4_120hz}"
NOSCREENFIX="${NOSCREENFIX:-/sdcard/Download/.pico4_120hz_noscreenfix}"
[ "$(/system/bin/toybox sha256sum -b /dev/block/by-name/dtbo | cut -c1-64)" = "5f81bdec44648773660c895f720db4e9251b1143dd61654aec458edc13c45e49" ] || exit 0

# ConfigurationService AIDL transaction 4 = setConfigProperty.
setcfg() {
    service call ConfigurationService 4 s16 "$1" i32 0 s16 "$2" s16 "" s16 "" i32 1 >/dev/null 2>&1
}

# V-Sleep snapshots and restores the eyebuffer itself; clamping underneath it
# would break its low-power state.
vsleep_owned() {
    [ "$(settings get global pico_power_coord_v2_effective_owner 2>/dev/null)" = "vsleep" ] && return 0
    [ "$(settings get global pico_power_coord_v2_phase 2>/dev/null)" = "restoring" ] && return 0
    [ "$(settings get global pico_vsleep_enabled 2>/dev/null)" = "1" ] && return 0
    return 1
}

clamp_eyebuffer() {
    setcfg android os_eyebuffer_width,2160
    setcfg android os_eyebuffer_height,2160
    setcfg pxr_config_package sdk_eyebuffer,2160
    setcfg pxr_config_package sdk_eyebufferX,2160
    setcfg pxr_config_package sdk_eyebufferY,2160
}

# b9665 ordinary boots can show a split/line until the panel is reinitialized.
# Only this exact adaptation calls the late fix. A volatile /dev lock makes
# this a single attempted cycle per boot, even if Magisk runs service twice.
late_power_state() {
    power_state=$(dumpsys -t 3 power 2>/dev/null) || return 1
    if printf '%s\n' "$power_state" | grep -q 'mWakefulness=Awake' &&
       printf '%s\n' "$power_state" | grep -q 'Display Power: state=ON'; then
        printf '%s\n' on
    elif printf '%s\n' "$power_state" | grep -q 'Display Power: state=OFF'; then
        printf '%s\n' off
    else
        printf '%s\n' unknown
    fi
}

late_panel_hardware_ready() {
    [ "$(getprop sys.boot_completed)" = "1" ] &&
    [ "$(getprop ro.build.fingerprint)" = "Pico/Phoenix_ovs/PICOA8110:10/5.13.7/smartcm.1761817909:user/dev-keys" ] &&
    [ "$(getprop ro.boot.dtbo_idx)" = "7" ] &&
    [ "$(getprop persist.pvr.display.type)" = "jdi493120" ] &&
    grep -q 'mode:.*4320x2160x120x441618vid' /sys/kernel/debug/dri/0/state
}

late_panel_ready() {
    late_panel_hardware_ready &&
    [ "$(getprop sys.pvr.display.type)" = "120.000000" ]
}

late_panel_resync() {
    # Preserve the upstream opt-out and V-Sleep ownership.
    if [ -f "$NOSCREENFIX" ] || vsleep_owned; then
        log -t pico4_120hz "late resync: skipped opted out or V-Sleep"
        return 0
    fi
    if [ "$(late_power_state)" != on ]; then
        log -t pico4_120hz "late resync: skipped not awake"
        return 0
    fi
    if ! late_panel_hardware_ready; then
        log -t pico4_120hz "late resync: deferred hardware not ready at 120"
        return 2
    fi
    # Vendor startup may overwrite the reporting prop with 72/90 even though
    # the exact locked DTBO and active DRM mode are already 120. Restore only
    # the existing service's logical property, never request a hardware mode.
    case "$(getprop sys.pvr.display.type)" in
        72.000000|90.000000)
            setprop sys.pvr.display.type 120.000000 || return 2
            log -t pico4_120hz "late resync: realigned stale reporting prop"
            sleep 1 ;;
    esac
    if ! late_panel_ready; then
        log -t pico4_120hz "late resync: deferred logical rate not ready"
        return 2
    fi
    if [ "$(late_power_state)" != on ] || [ -f "$NOSCREENFIX" ] || vsleep_owned; then
        log -t pico4_120hz "late resync: skipped state changed before cycle"
        return 0
    fi
    if ! mkdir /dev/.pico4_120hz_b9665_late_resync 2>/dev/null; then
        log -t pico4_120hz "late resync: skipped already attempted this boot"
        return 0
    fi
    log -t pico4_120hz "late resync: start on/120"
    input keyevent KEYCODE_POWER || {
        log -t pico4_120hz "late resync: failed power off request"
        return 1
    }
    tries_off=0
    while [ "$tries_off" -lt 6 ]; do
        [ "$(late_power_state)" = off ] && break
        sleep 1
        tries_off=$((tries_off+1))
    done
    if [ "$(late_power_state)" != off ]; then
        log -t pico4_120hz "late resync: screen did not confirm OFF; no blind toggle"
        return 1
    fi
    log -t pico4_120hz "late resync: screen OFF confirmed"
    sleep 3
    # Do not toggle a screen already awakened by the wearer.
    if [ "$(late_power_state)" = off ]; then
        input keyevent KEYCODE_POWER || {
            log -t pico4_120hz "late resync: failed power on request"
            return 1
        }
    elif [ "$(late_power_state)" != on ]; then
        log -t pico4_120hz "late resync: unknown screen state; no blind toggle"
        return 1
    fi
    tries_on=0
    while [ "$tries_on" -lt 8 ]; do
        if [ "$(late_power_state)" = on ] && late_panel_ready; then
            log -t pico4_120hz "late resync: PASS screen ON/120 verified"
            return 0
        fi
        sleep 1
        tries_on=$((tries_on+1))
    done
    log -t pico4_120hz "late resync: FAIL screen ON/120 not confirmed"
    return 1
}

(
    until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 1; done

    # ConfigurationService AIDL transaction 4 = setConfigProperty
    # (IConfigServiceInterface, first arg = package, then type 0 = string,
    #  configJson "name,value", two empty strings, final int 1).
    # Poll every second â€” the service is usually up within a few seconds of
    # boot_completed, and the resync below must run as early as possible.
    ok=0
    tries=0
    while [ "$tries" -lt 30 ]; do
        tries=$((tries+1))
        r=$(service call ConfigurationService 4 s16 com.picovr.settings i32 0 s16 sdk_refreshRate,120 s16 "" s16 "" i32 1 2>/dev/null)
        # Stock PICO supersamples the eye buffer at 2816x2816 per eye; the panel
        # is 2160x2160.  Clamp to native or the GPU never has headroom for the
        # 120 Hz ATW pass (measured FrmGpu 27-30 ms at 2816 vs 15.5 ms at 2160).
        vsleep_owned || clamp_eyebuffer
        case "$r" in
            *Result:*"00000001"*) ok=1; break ;;
        esac
        sleep 1
    done
    service call ConfigurationService 4 s16 com.picovr.settings i32 0 s16 sdk_Recommand_refreshRate,120 s16 "" s16 "" i32 1 >/dev/null 2>&1

    setprop persist.pvr.display.type jdi493120
    setprop sys.pvr.display.type 120.000000
    log -t pico4_120hz "applied: config=$ok persist=jdi493120 sys=120.000000"

    # Panel/host timing resync â€” ONE-SHOT, first boot after flashing only.
    # The v6 panel-init bakes the 120 Hz gate-scan into the panel on-command;
    # on the very first boot the config service still carries 90, so panel
    # and host can mismatch (horizontal split + corrupted rows). A screen
    # off/on cycle re-runs the panel init once the host is locked at 120
    # (the manual power-button fix, automated). Healthy boots do NOT need
    # it â€” config service keeps sdk_refreshRate=120 and panel/host match â€”
    # and forcing the cycle on them tears the bottom scanout while the
    # desktop starts (flickering rows + invisible dock), so the installer
    # drops screen_fix_once only when it actually flashes the dtbo, and
    # this script consumes it. The DRM dpms sysfs node would be cleaner
    # than power-key events but is 0444, unwritable even for root.
    late_resync_pending=1
    if [ -f "$MODDIR/screen_fix_once" ]; then
        late_resync_pending=0
        rm -f "$MODDIR/screen_fix_once"
        if [ -f "$NOSCREENFIX" ]; then
            log -t pico4_120hz "panel resync skipped: $NOSCREENFIX present"
        else
            sleep 2
            input keyevent KEYCODE_POWER
            sleep 2
            input keyevent KEYCODE_POWER
            log -t pico4_120hz "panel resync: one-shot after flash, screen cycled off/on"
        fi
    fi

    # The powerlevel rules also carry sdk_eyebufferX/Y=2816 and the OS starts
    # with os_eyebuffer=0; keep the native 2160 clamp applied while the shell
    # settles.  This runs in the main background subshell, not a nested one,
    # so it is not reaped when the parent script exits.
    n=0
    while [ "$n" -lt 12 ]; do
        vsleep_owned || clamp_eyebuffer
        sleep 5
        n=$((n+1))
        # Prefer 10 seconds. If readiness fails before any power action,
        # retry once at the previously qualified 25-second point.
        if [ "$late_resync_pending" = 1 ] &&
           { [ "$n" -eq 2 ] || [ "$n" -eq 5 ]; }; then
            resync_result=0
            late_panel_resync || resync_result=$?
            if [ "$resync_result" -ne 2 ] || [ "$n" -eq 5 ]; then
                late_resync_pending=0
            fi
        fi
    done

    # Pico3dResolution (com.hamer.res3d) can rewrite sdk_eyebuffer at any time.
    # At 120 Hz the native 2160 clamp is the arbitration winner, but V-Sleep
    # keeps ownership while it is active or restoring.
    while true; do
        sleep 30
        [ "$(getprop persist.pvr.display.type 2>/dev/null)" = "jdi493120" ] || continue
        vsleep_owned && continue
        clamp_eyebuffer
    done
) &
