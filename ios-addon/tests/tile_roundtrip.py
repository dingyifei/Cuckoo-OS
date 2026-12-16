"""Tile configuration round trip on the firmware tree's own stock base, as two executables that are never linked together.
PROFILES says what each base must give: 1.0.6.11 has 14 items and speaks version 2, 1.0.7.22 has the 6 module tiles and
speaks version 3, or 7 and version 4 in a tree with the tuner. The base comes from the tree (build-inputs.json) and the
tuner from its firmware_profile.h (TIO_TUNER), never from the result.

1. Firmware: firmware/tests/tile_roundtrip_bridge.c with the real remote_native.c controller bodies, the
   firmware tile_config.c and native_remote_test.c's host stubs, compiled with the tree's base flags
   (firmware/tests/host_layout.py): TTL encode -> native handler -> durable mock A/B -> TTA decode, the stock
   tiles in place, the module tiles reversed, every hideable one hidden, then a reboot reload.
2. Old phone (13 items): a small program written here and compiled with this folder's tile_config.c and no base define
   writes one version-1 TT_SET frame (rank 0, hide 0, a nonzero token), which the firmware must refuse with no reply and
   no write. The same frame with byte 4 set to each other version, and bytes 28..31 resealed by the
   firmware object's tt_crc, must be refused as well. With the tree's own version it must then be accepted (one reply,
   one write), so the version byte is the only reason for the refusals.

The phone's own link and its four codecs (MenuLayout.m, tile_models.c) are not run here: tests/TileModelTests.m runs them.

  python3 -I ios-addon/tests/tile_roundtrip.py <fresh output folder>
"""
from pathlib import Path
import importlib.util,re,subprocess,sys
P=Path(__file__).resolve().parents[1]
FW=P.parent/'firmware'
TOKEN,CLIENT=77,5   # the firmware host stub issues nonce 77; the frame must carry it to reach the version check alone
VERSIONS=(1,2,3,4)
# build.py's define of the base, and whether the tree has the tuner: what its tile model must give. Every other version is refused.
PROFILES={
    ('TD_STOCK_10611',False):{'items':14,'visible':9,'camera':8,'version':2},
    ('TD_STOCK_10722',False):{'items':6,'visible':1,'camera':0,'version':3},
    ('TD_STOCK_10722',True):{'items':7,'visible':1,'camera':0,'version':4},
}
def tile_profile(defines,macros):
    """(base name, its profile) for host_layout.defines(), where exactly one define is 1, and the macros of firmware_profile.h."""
    on=[d[2:-2] for d in defines if d.startswith('-DTD_STOCK_') and d.endswith('=1')]
    tuner=re.search(r'^#define TIO_TUNER 1$',macros,re.M) is not None
    if len(on)!=1 or (on[0],tuner) not in PROFILES:raise SystemExit('tile_roundtrip: no tile profile for this base: '+(', '.join(on) or 'none')+(' with the tuner' if tuner else ''))
    return on[0]+(' with the tuner' if tuner else ''),PROFILES[on[0],tuner]
OLD_PHONE=r'''#include "tile_config.h"
#include <stdio.h>
#include <stdlib.h>
_Static_assert(TT_ITEMS==13&&TT_VERSION==1,"the old phone's tile model: 13 items, version 1");
int main(int argc,char **argv){
 if(argc!=4)return 2;
 TTCommand q={.op=TT_SET,.request=9,.token=(uint32_t)strtoul(argv[2],NULL,10),.generation=0,.client=(uint32_t)strtoul(argv[3],NULL,10),.rank=0,.hide=0};
 uint8_t raw[32];TTCommand back;tt_encode(raw,&q);
 if(!q.token||!tt_decode(raw,sizeof raw,&back)||back.op!=TT_SET||back.token!=q.token)return 1;
 FILE *f=fopen(argv[1],"wb");if(!f||fwrite(raw,1,sizeof raw,f)!=sizeof raw||fclose(f))return 1;return 0;
}
'''
def load(path,name):
    spec=importlib.util.spec_from_file_location(name,path);module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
def run(cmd):
    p=subprocess.run([str(c) for c in cmd],capture_output=True,text=True)
    if p.returncode:
        sys.stderr.write(p.stdout+p.stderr)
        raise SystemExit('tile_roundtrip: %s exited %d'%(Path(str(cmd[0])).name if cmd[0]!='xcrun' else 'clang',p.returncode))
    return p.stdout
def main():
    if len(sys.argv)!=2:raise SystemExit('usage: tile_roundtrip.py <fresh output folder>')
    out=Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=True)
    host_layout=load(FW/'tests/host_layout.py','tile_roundtrip_host_layout')
    base,profile=tile_profile(host_layout.defines(),run(['xcrun','clang',*host_layout.flags(),'-dM','-E','-x','c','/dev/null']))
    refused=[v for v in VERSIONS if v!=profile['version']]
    shims=load(FW/'tests/native_host_test.py','tile_roundtrip_native_host').REPLACEMENTS
    s=(FW/'src/global-remote-v1/remote_native.c').read_text()
    for a,b in shims.items():
        assert a in s,'host ABI shim no longer matches production: '+a
        s=s.replace(a,b)
    (out/'remote_native_host.inc').write_text(s)
    cc=['xcrun','clang','-std=c11','-O1','-g','-Wall','-Wextra','-Werror','-fsanitize=address,undefined','-fno-sanitize-recover=undefined']
    # 1. Firmware executable, the tree's base.
    shared=['global-remote-v1/remote.c','global-remote-v1/lang_flag.c','global-remote-v1/lang_store.c','menu-grid-v2/tile_config.c',
            'diagnostics-v1/knob_calibration.c','diagnostics-v1/diagnostics.c']
    fw_exe=out/'tile-roundtrip'
    run(cc+[*host_layout.flags(),'-I',out,'-I',FW/'src/global-remote-v1','-I',FW/'src',FW/'tests/tile_roundtrip_bridge.c',
            *[FW/'src'/f for f in shared],'-o',fw_exe])
    got=run([fw_exe]).strip().split('\n')
    m=re.fullmatch(r'ROUNDTRIP items=(\d+) sends=(\d+) generation=(\d+) visible=(\d+) CameraRank=(\d+) reload=preserved',got[-1])
    assert m and len(got)==1,'firmware round trip printed %r'%got
    items,sends,generation,visible,camera=map(int,m.groups())
    assert (items,sends,generation,visible,camera)==(profile['items'],3,1,profile['visible'],profile['camera']),base+': '+m.group(0)
    # 2. Old phone, 13 items, no base define: one version-1 TT_SET frame.
    (out/'old_phone.c').write_text(OLD_PHONE)
    phone_exe=out/'old-phone'
    run(cc+['-I',P,out/'old_phone.c',P/'tile_config.c','-o',phone_exe])
    v1=out/'frame-v1.bin';run([phone_exe,v1,TOKEN,CLIENT])
    frame=v1.read_bytes()
    assert len(frame)==32 and frame[:4]==b'TTL1' and frame[4]==1 and frame[5]==1,'old phone frame %s'%frame.hex()
    # The same frame in each version, resealed with the firmware object's tt_crc: only the base's own is accepted.
    for version in (*refused,profile['version']):
        named=v1
        if version!=1:
            unsealed=out/('frame-v%d-unsealed.bin'%version);unsealed.write_bytes(frame[:4]+bytes([version])+frame[5:])
            named=out/('frame-v%d.bin'%version);run([fw_exe,'--seal',unsealed,named])
            resealed=named.read_bytes()
            assert len(resealed)==32 and [i for i in range(32) if frame[i]!=resealed[i] and not 28<=i<32]==[4],'resealed frame differs beyond byte 4 and the CRC'
        if version==profile['version']:assert run([fw_exe,'--frame',named,'accept']).strip()=='FRAME accepted: one reply, one write'
        else:assert run([fw_exe,'--frame',named,'refuse']).strip()=='FRAME refused: no reply, no write'
    print('PASS %s firmware TTL codec/link -> native handler -> durable mock A/B -> TTA decoder (%d items): sends=%d generation=%d '
          'visible=%d CameraRank=%d; reboot reload preserved; a TT_SET frame of version %s is refused with no reply and no '
          'write, version %d is accepted'%(base,items,sends,generation,visible,camera,' or '.join(map(str,refused)),profile['version']))
if __name__=='__main__':main()
