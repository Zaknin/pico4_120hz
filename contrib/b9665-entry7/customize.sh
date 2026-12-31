#!/system/bin/sh
# Pico4 120Hz Display Unlock - installer
SKIPUNZIP=1
SKIPMOUNT=false
PROPFILE=false
POSTFSDATA=true
LATESTARTSERVICE=true

ui_print "======================================"
ui_print "  Pico4 120Hz Display Unlock v1.2.1"
ui_print "======================================"

# Display fingerprint, printed before any gate can abort so a failed install log
# is self-explanatory. The panel supplier is NOT derivable at runtime (all 16
# qcom,mdss_dsi_* nodes live in the merged tree, none carries a status property,
# and the kernel log names no vendor), so this is the strongest identity set
# available. Every read is failure-tolerant: a missing file just prints empty.
tb() { /system/bin/toybox "$@" 2>/dev/null; }
pico_fp() { ui_print "pico4_120hz fingerprint $1=$2"; }
pico_fp "ro.product.device" "$(getprop ro.product.device)"
pico_fp "ro.build.id" "$(getprop ro.build.id)"
pico_fp "ro.pvr.hmd.type" "$(getprop ro.pvr.hmd.type)"
pico_fp "sys.pvr.display.type" "$(getprop sys.pvr.display.type)"
pico_fp "persist.pvr.display.type" "$(getprop persist.pvr.display.type)"
pico_fp "dtbo_idx" "$([ -r /proc/cmdline ] && tb tr ' ' '\n' < /proc/cmdline | tb grep -m1 dtbo_idx)"
pico_fp "dtbo_sha16" "$(tb sha256sum -b /dev/block/by-name/dtbo | tb cut -c1-16)"
pico_fp "modes" "$([ -r /sys/class/drm/card0-DSI-1/modes ] && tb tr '\n' ';' < /sys/class/drm/card0-DSI-1/modes)"
pico_fp "lib_sha16" "$(tb sha256sum -b /system/lib64/libpxrhmdservice.so | tb cut -c1-16)"

[ "$(getprop ro.build.fingerprint)" = "Pico/Phoenix_ovs/PICOA8110:10/5.13.7/smartcm.1761817909:user/dev-keys" ] || abort "Firmware mismatch"
[ "$(getprop ro.boot.dtbo_idx)" = "7" ] || abort "DTBO index mismatch"
grep -Fq 'dsi_display0=qcom,mdss_dsi_sharp_ls026b3sa_90_video:' /proc/cmdline || abort "Panel mismatch"
[ ! -d /data/adb/modules/pico4_120hz ] || abort "Existing module"
# The overlay lib was patched from the 5.13.7 stock lib. Refuse to bind-mount
# it over anything else, or hmdservice may crash at boot. On upgrade/reinstall
# the running module's overlay is active in this namespace, so the mounted lib
# hashes to the patched value â€” the base was verified at first install, accept
# both.
BASE_LIB_SHA256="c290a9f51214ff37b415c309c5facf80542024d40c22e5ae3cdeff9825a31fef"
PATCHED_LIB_SHA256="8b4431d4c8f7ebec4bdead981800780347f376e10da10bdb90d6f2977187c829"
# v1.0.0 module: upgrading from it must pass the mounted-lib gate.
PREV_LIB_SHA256="32427922a3c695453ec85a1c3c454bd984db95b55f0de095689cdd2f8af36eea"
BASE_LIB="/system/lib64/libpxrhmdservice.so"
DTBO_PART="/dev/block/by-name/dtbo"

STOCK_DTBO_INTL="bee2b0676e04d93135c660f1c80157afd06e52678432ea2db9f9c90b47007d9e"
V6_DTBO_INTL="5f81bdec44648773660c895f720db4e9251b1143dd61654aec458edc13c45e49"

sha256_file() {
    local output digest
    output=$(/system/bin/toybox sha256sum -b "$1" 2>/dev/null) || return 1
    set -- $output
    digest="$1"
    [ "${#digest}" -eq 64 ] || return 1
    case "$digest" in *[!0123456789abcdefABCDEF]*) return 1 ;; esac
    echo "$digest"
}

if [ ! -b "$DTBO_PART" ]; then
    abort "dtbo partition not found"
fi

base_lib_hash=$(sha256_file "$BASE_LIB") || abort "Cannot hash $BASE_LIB"
if [ "$base_lib_hash" != "$BASE_LIB_SHA256" ]; then
    abort "Stock libpxrhmdservice.so mismatch: $base_lib_hash (post this hash to github.com/hhhbwc/pico4_120hz issue #2)"
fi

# Extract module files manually: Magisk's built-in extractor skips zip
# entries without Unix permission bits.
unzip -o "$ZIPFILE" "module.prop" "service.sh" "post-fs-data.sh" "uninstall.sh" "system/*" -d "$MODPATH" >/dev/null 2>&1     || abort "Failed to extract module files"
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
[ -f "$MODPATH/system/lib64/libpxrhmdservice.so" ] || abort "libpxrhmdservice.so missing after extraction"
[ -f "$MODPATH/service.sh" ] || abort "service.sh missing after extraction"
[ -f "$MODPATH/uninstall.sh" ] || abort "uninstall.sh missing after extraction"
module_lib_hash=$(sha256_file "$MODPATH/system/lib64/libpxrhmdservice.so") || abort "Unable to hash extracted libpxrhmdservice.so"
[ "$module_lib_hash" = "$PATCHED_LIB_SHA256" ] || abort "Bundled libpxrhmdservice.so is corrupt (expected $PATCHED_LIB_SHA256, got $module_lib_hash)"

current_dtbo=$(sha256_file "$DTBO_PART") || abort "Unable to hash dtbo partition"

[ "$(sha256_file /dev/block/by-name/dtbobak)" = "$STOCK_DTBO_INTL" ] || abort "Backup partition mismatch"
[ "$current_dtbo" = "$STOCK_DTBO_INTL" ] || abort "Stock partition mismatch"
NEED_FLASH=1
DTBO_ENTRY="dtbo-intl.img"; DTBO_TARGET="$V6_DTBO_INTL"
STOCK_ENTRY="dtbo-stock-intl.img"; STOCK_TARGET="$STOCK_DTBO_INTL"
VARIANT="Phoenix_ovs b9665 / Sharp / entry 7"

ui_print "- Detected: $VARIANT"
ui_print "- Staging stock image ($STOCK_ENTRY)"
unzip -o "$ZIPFILE" "$STOCK_ENTRY" -d "$TMPDIR" >/dev/null 2>&1 || abort "Failed to extract $STOCK_ENTRY"
stock_src="$TMPDIR/$STOCK_ENTRY"
stock_img_hash=$(sha256_file "$stock_src") || abort "Unable to hash bundled $STOCK_ENTRY"
[ "$stock_img_hash" = "$STOCK_TARGET" ] || abort "Bundled $STOCK_ENTRY is corrupt (expected $STOCK_TARGET, got $stock_img_hash)"
cp "$stock_src" "$MODPATH/dtbo-stock.img" || abort "Failed to stage the stock dtbo"
chmod 644 "$MODPATH/dtbo-stock.img"

# Magisk's `remove` flag (and deleting the module dir by hand) removes the
# module WITHOUT running uninstall.sh. That would leave the 120Hz DTBO on a
# 90Hz config after a reboot. Keep a stock image and a service.d guard outside
# the module so the first boot after removal restores the stock DTBO itself.
cp "$stock_src" /data/adb/pico4_120hz_stock.img || abort "Failed to stage the rollback guard image"
chmod 600 /data/adb/pico4_120hz_stock.img
mkdir -p /data/adb/service.d
cat > /data/adb/service.d/pico4_120hz_rollback.sh <<'EOS'
#!/system/bin/sh
(
    until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 1; done
    sleep 5
    MOD=/data/adb/modules/pico4_120hz
    if [ -d "$MOD" ] && [ ! -e "$MOD/remove" ] && [ ! -e "$MOD/disable" ]; then
        exit 0
    fi
    STOCK=/data/adb/pico4_120hz_stock.img
    [ -f "$STOCK" ] || exit 1
    hash=$(/system/bin/toybox sha256sum -b "$STOCK" 2>/dev/null | cut -d' ' -f1)
    case "$hash" in
        bee2b0676e04d93135c660f1c80157afd06e52678432ea2db9f9c90b47007d9e) ;;
        *) exit 1 ;;
    esac
    now=$(/system/bin/toybox sha256sum -b /dev/block/by-name/dtbo 2>/dev/null | cut -c1-64)
    [ "$now" = "5f81bdec44648773660c895f720db4e9251b1143dd61654aec458edc13c45e49" ] || [ "$now" = "bee2b0676e04d93135c660f1c80157afd06e52678432ea2db9f9c90b47007d9e" ] || exit 1
    /system/bin/dd if="$STOCK" of=/dev/block/by-name/dtbo bs=4096 >/dev/null 2>&1
    sync
    now=$(/system/bin/toybox sha256sum -b /dev/block/by-name/dtbo 2>/dev/null | cut -d' ' -f1)
    case "$now" in
        bee2b0676e04d93135c660f1c80157afd06e52678432ea2db9f9c90b47007d9e) ;;
        *) exit 1 ;;
    esac
    setcfg() {
        service call ConfigurationService 4 s16 "$1" i32 0 s16 "$2" s16 "" s16 "" i32 1 >/dev/null 2>&1
    }
    setcfg com.picovr.settings sdk_refreshRate,90
    setcfg com.picovr.settings sdk_Recommand_refreshRate,90
    setcfg pxr_config_package displayRefreshRate,72
    setcfg pxr_config_package sdk_eyebufferX,2816
    setcfg pxr_config_package sdk_eyebufferY,2816
    setcfg android os_eyebuffer_width,0
    setcfg android os_eyebuffer_height,0
    setprop persist.pvr.display.type jdi49372
    setprop sys.pvr.display.type 72.000000
    [ "$(getprop persist.pvr.config.eyebuffer_width)" = "2160" ] && setprop persist.pvr.config.eyebuffer_width ""
    [ "$(getprop persist.pvr.config.eyebuffer_height)" = "2160" ] && setprop persist.pvr.config.eyebuffer_height ""
    rm -f /data/misc/pxr/canary/config/pxr_config.txt /sdcard/psmart/canary/pxr_config.txt
    log -t pico4_120hz "rollback guard: stock dtbo + 90Hz config restored"
    if [ ! -d "$MOD" ]; then rm -f "$0"; fi
) &
EOS
chmod 755 /data/adb/service.d/pico4_120hz_rollback.sh

if [ "$NEED_FLASH" = "1" ]; then
    ui_print "- Stock dtbo detected, backing up"
    BACKUP="/sdcard/Download/pico4-dtbo-stock-backup.img"
    dd if="$DTBO_PART" of="$BACKUP" bs=4096 >/dev/null 2>&1 || abort "dtbo backup failed"
    # Best effort: the backup's readability matters, but a chmod failure must not
    # abort an otherwise good install on a recovery shell running with errexit.
    chmod 644 "$BACKUP" 2>/dev/null || true
    backup_check=$(sha256_file "$BACKUP")
    [ "$backup_check" = "$current_dtbo" ] || abort "dtbo backup verification failed"
    ui_print "- Backup: $BACKUP"
fi

if [ "$NEED_FLASH" = "1" ]; then
    ui_print "- Extracting 120Hz dtbo image ($DTBO_ENTRY)"
    unzip -o "$ZIPFILE" "$DTBO_ENTRY" -d "$TMPDIR" >/dev/null 2>&1 || abort "Failed to extract $DTBO_ENTRY"
    dtbo_img=$(sha256_file "$TMPDIR/$DTBO_ENTRY")
    [ "$dtbo_img" = "$DTBO_TARGET" ] || abort "Bundled $DTBO_ENTRY is corrupt"
    ui_print "- Flashing dtbo (panel 120Hz init)"
    dd if="$TMPDIR/$DTBO_ENTRY" of="$DTBO_PART" bs=4096 >/dev/null 2>&1 || abort "dtbo flash failed"
    sync
    written=$(sha256_file "$DTBO_PART")
    [ "$written" = "$DTBO_TARGET" ] || abort "dtbo write verification failed"
    ui_print "- dtbo flashed and verified"
    # Arm the one-shot boot-time panel resync for the first boot after
    # flashing (consumed by service.sh). Healthy boots must not resync â€”
    # a forced panel re-init on them tears the bottom scanout.
    touch "$MODPATH/screen_fix_once"
fi

ui_print "- Installing vendor config-map patch"
ui_print "- Installing boot-time rate fix + panel resync"
ui_print " Supported: b9665 Sharp entry 7 ONLY"
ui_print "======================================"
ui_print " Reboot to apply. Panel runs 120Hz."
ui_print " A screen blink seconds after boot is"
ui_print " the automatic panel resync - expected."
ui_print " Upgrade: install this zip over v1.0.0."
ui_print " Uninstall: safe even via Magisk remove;"
ui_print " a boot guard restores the stock dtbo."
ui_print " Do not disable; uninstall or reinstall."
ui_print "======================================"
