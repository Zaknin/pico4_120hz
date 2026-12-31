import pathlib,sys,hashlib,zipfile,re
d=pathlib.Path(sys.argv[1]); u=d/'upstream'; src=u/'pico-refresh-selector'/'magisk-module'
stock='bee2b0676e04d93135c660f1c80157afd06e52678432ea2db9f9c90b47007d9e'
cand='5f81bdec44648773660c895f720db4e9251b1143dd61654aec458edc13c45e49'
def span(s,a,b,v):
    i=s.index(a); j=s.index(b,i); return s[:i]+v+s[j:]
def once(s,a,b):
    assert s.count(a)==1,a
    return s.replace(a,b)
s=(src/'customize.sh').read_text()
s=span(s,'# Firmware gate,','# The overlay lib',"""[ "$(getprop ro.build.fingerprint)" = "Pico/Phoenix_ovs/PICOA8110:10/5.13.7/smartcm.1761817909:user/dev-keys" ] || abort "Firmware mismatch"
[ "$(getprop ro.boot.dtbo_idx)" = "7" ] || abort "DTBO index mismatch"
grep -Fq 'dsi_display0=qcom,mdss_dsi_sharp_ls026b3sa_90_video:' /proc/cmdline || abort "Panel mismatch"
[ ! -d /data/adb/modules/pico4_120hz ] || abort "Existing module"
""")
s=span(s,'# Two stock baselines','sha256_file()',f'STOCK_DTBO_INTL="{stock}"\nV6_DTBO_INTL="{cand}"\n\n')
s=once(s,'[ "$base_lib_hash" != "$BASE_LIB_SHA256" ] && [ "$base_lib_hash" != "$PATCHED_LIB_SHA256" ] && [ "$base_lib_hash" != "$PREV_LIB_SHA256" ]','[ "$base_lib_hash" != "$BASE_LIB_SHA256" ]')
s=span(s,'# Pick the image','ui_print "- Detected:',"""[ "$(sha256_file /dev/block/by-name/dtbobak)" = "$STOCK_DTBO_INTL" ] || abort "Backup partition mismatch"
[ "$current_dtbo" = "$STOCK_DTBO_INTL" ] || abort "Stock partition mismatch"
NEED_FLASH=1
DTBO_ENTRY="dtbo-intl.img"; DTBO_TARGET="$V6_DTBO_INTL"
STOCK_ENTRY="dtbo-stock-intl.img"; STOCK_TARGET="$STOCK_DTBO_INTL"
VARIANT="Phoenix_ovs b9665 / Sharp / entry 7"

""")
old1='307e702182e731b76e8bc0a4aec131a53e1ddf82e96f2f416e2f49129e6d46ac'
old2='f4d6073c669d81aa0a811ea4476f7a89d01bf8975a931d2b2548f237a2cda992'
s=re.sub(old1+r'\|\\\n\s*'+old2,stock,s)
assert s.count(stock)==3
s=s.replace('jdi49390','jdi49372').replace(' Supported: CN (Phoenix) + Phoenix_ovs',' Supported: b9665 Sharp entry 7 ONLY')
def verified(p,h):
    b=p.read_bytes(); assert hashlib.sha256(b).hexdigest()==h,p; return b
gate=f'[ "$(/system/bin/toybox sha256sum -b /dev/block/by-name/dtbo | cut -c1-64)" = "{cand}" ] || exit 0\n'
post=(src/'post-fs-data.sh').read_text()
post=once(post,'MODDIR=${0%/*}\n','MODDIR=${0%/*}\n'+gate)
service=(src/'service.sh').read_text()
service=once(service,'NOSCREENFIX="${NOSCREENFIX:-/sdcard/Download/.pico4_120hz_noscreenfix}"\n','NOSCREENFIX="${NOSCREENFIX:-/sdcard/Download/.pico4_120hz_noscreenfix}"\n'+gate)
un=(src/'uninstall.sh').read_text().replace(old1,stock).replace(old2,stock).replace('jdi49390','jdi49372')
un=once(un,'restore_from=""',f'[ "$current" = "{cand}" ] || [ "$current" = "{stock}" ] || exit 1\nrestore_from=""')
s=once(s,'    /system/bin/dd if="$STOCK"',f'    now=$(/system/bin/toybox sha256sum -b /dev/block/by-name/dtbo 2>/dev/null | cut -c1-64)\n    [ "$now" = "{cand}" ] || [ "$now" = "{stock}" ] || exit 1\n    /system/bin/dd if="$STOCK"')
cfg=(d/'pxr-stock.txt').read_bytes()
cfg2,n=re.subn(rb'(?m)^([ \t]*xrMiniVsyncBackStep[ \t]*=[ \t]*)2(?=[ \t]*\r?$)',rb'\g<1>4',cfg); assert n==1
files={'customize.sh':s.encode(),'service.sh':service.encode(),'post-fs-data.sh':post.encode(),'uninstall.sh':un.encode(),'module.prop':b'id=pico4_120hz\nname=Pico4 120Hz Display Unlock (b9665 experimental)\nversion=v1.2.1-b9665-entry7\nversionCode=5\nauthor=hhhbwc (local adaptation)\ndescription=Only exact b9665 Sharp DTBO entry 7. Experimental.\n','system/etc/pvr/pxr_config.txt':cfg2,'system/lib64/libpxrhmdservice.so':verified(u/'pico4-display-analysis'/'libpxrhmdservice.patched.so','8b4431d4c8f7ebec4bdead981800780347f376e10da10bdb90d6f2977187c829'),'dtbo-stock-intl.img':verified(d/'dtbo-edl-stock.img',stock),'dtbo-intl.img':verified(d/'dtbo-b9665-entry7-120-experimental.img',cand)}
for p in (src/'META-INF').rglob('*'):
    if p.is_file(): files[p.relative_to(src).as_posix()]=p.read_bytes().replace(b'\r\n',b'\n')
stage=d/'magisk-b9665-entry7'; stage.mkdir(exist_ok=True)
z=d/'pico4-120hz-b9665-entry7-experimental.zip'
with zipfile.ZipFile(z,'w',compression=zipfile.ZIP_DEFLATED) as f:
    for name,b in files.items():
        p=stage/name;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(b)
        i=zipfile.ZipInfo(name);i.create_system=3;i.external_attr=(0o100755 if name.endswith('.sh') or name.endswith('update-binary') else 0o100644)<<16;i.compress_type=zipfile.ZIP_DEFLATED;f.writestr(i,b)
with zipfile.ZipFile(z) as f: assert f.testzip() is None
print(z.name,hashlib.sha256(z.read_bytes()).hexdigest())
