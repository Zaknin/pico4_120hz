#!/system/bin/sh
# Stage the runtime config before XRRuntime starts.  The loader checks
# /sdcard/psmart/canary first (not mounted yet) and then this path, so the
# system overlay alone can be shadowed by a stale canary file.
MODDIR=${0%/*}
[ "$(/system/bin/toybox sha256sum -b /dev/block/by-name/dtbo | cut -c1-64)" = "5f81bdec44648773660c895f720db4e9251b1143dd61654aec458edc13c45e49" ] || exit 0
CONF="$MODDIR/system/etc/pvr/pxr_config.txt"
[ -f "$CONF" ] || exit 0
mkdir -p /data/misc/pxr/canary/config
cp "$CONF" /data/misc/pxr/canary/config/pxr_config.txt
chmod 644 /data/misc/pxr/canary/config/pxr_config.txt
chown system:system /data/misc/pxr/canary/config/pxr_config.txt
chcon u:object_r:data_misc_pxr_file:s0 /data/misc/pxr/canary/config/pxr_config.txt 2>/dev/null
