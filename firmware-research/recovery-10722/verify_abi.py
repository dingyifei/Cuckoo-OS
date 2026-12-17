"""Offline read-only checks. No extraction, patch generation or linking."""
from pathlib import Path
from hashlib import sha256
import json
import re
import struct
import sys

HERE = Path(__file__).resolve().parent
FW = HERE.parents[1]/'firmware'
BASE = 0x10190000

def require(ok, what):
    if not ok:
        raise ValueError(what)

def emulator_label(label):
    """Only an emulator label (EMU-ONLY-<NAME>, as build.py EMU_LABEL) is the emulation profile; never a TMG or candidate name."""
    return re.fullmatch(r'EMU-ONLY-[A-Z0-9]+',label) is not None and 'TMG' not in label

# Labels this ledger must refuse. A later edit that widens emulator_label fails here (run by recovery-emu/test.sh).
REFUSED_LABELS = ('TMG27', 'StrixOS-1.0.7.22-TurboIO-TMG27-1', 'StrixOS-1.0.7.22-TurboIO-TMG27-CANDIDATE-1',
                  'TMG27-CANDIDATE', 'CANDIDATE', 'EMU-ONLY-TMG27', 'EMU-ONLY-P725-CANDIDATE', 'EMU-ONLY-', '')

def check(ap, ledger):
    spec = json.loads((FW/'build-inputs.json').read_text())
    require(spec['emuOnly'] and spec['stockBase']=='1.0.7.22' and
            emulator_label((FW/'RELEASE').read_text().strip()),
            'not the emulation profile')
    require(sha256(ap).hexdigest()==spec['stockAP']==ledger['stockAP'], 'wrong stock AP')
    def window(row):
        address=int(row['address'],16)
        offset=address-BASE
        size=row['length']
        data=ap[offset:offset+size]
        require(offset>=0 and size>0 and len(data)==size and sha256(data).hexdigest()==row['sha256'],
                'window mismatch: '+hex(address))
        return address
    def word(address):
        return struct.unpack_from('<I',ap,address-BASE)[0]
    linked={name:int(address,16) for name,address in re.findall(
        r'^(\w+) = (0x[\da-f]+);', (FW/'link.ld').read_text(),re.M)}
    funcs=ledger['functions']
    for name,row in funcs.items():
        addr=window(row)
        require(row['length']>=16 and not addr%2, name)
        if name in linked:
            require(linked[name]==addr+1, 'existing link mismatch: '+name)
    for row in ledger['witnesses'].values():
        window(row)
    for name,row in ledger['calls'].items():
        a=window(row)
        require(row['length']==4 and window(row['left'])+row['left']['length']==a and
                window(row['right'])==a+4, 'context '+name)
        lo,hi=struct.unpack_from('<HH',ap,a-BASE)
        require(lo&0xf800==0xf000 and hi&0xd000==0xd000,'not BL '+name)
        sign=(lo>>10)&1
        delta=((1^sign^((hi>>13)&1))<<23)|((1^sign^((hi>>11)&1))<<22)|((lo&1023)<<12)|((hi&2047)<<1)
        require(a+4+delta-(sign<<24)==int(funcs[row['callee']]['address'],16),'callee '+name)
    # The startup copy puts file +0x40e20 at 0x18000000; only the two
    # vtable words below use this mapping. The other witnesses are flash.
    def slot(vptr):
        return word(BASE+0x40e20+vptr-0x18000000+8)
    require(word(0x1076f160)==0x1076e2bd and word(0x1076e538)==0x199d9998 and
            word(0x1076e544)==0x199d9994,'timer or queue literals')
    require(word(0x10868b98)==0x18246928 and slot(word(0x10868b98))==0x108689dd,'update vtable')
    require(word(0x107a5208)==0x18243144 and slot(word(0x107a5208))==0x107a6119 and
            word(0x107a52a0)==0x107a51e7,'subtitle vtable')
    require(word(0x108691fc)==word(0x10869008)==0x4f544156 and
            word(0x10862220)==word(0x1086262c)==0x50454e44 and
            word(0x1085bdc0)==0x19df3962 and word(0x1085a14c)==0x19d96e20,'record or service literals')
    # Target worker (lane C1): every re_ link row except the observer's is a ledger function under the same name,
    # so the generic check above ties its address to the ledger window.
    for name in linked:
        require(not name.startswith('re_') or name=='re_idle_read' or name in funcs,'link row not in the ledger: '+name)
    # pthread setup stores the user entry at task record +0x3c (str r3,[r4,#0x3c]); the walker calls the handler
    # with r1 = its saved argument (mov r1,r8; blx r6). task_walk.c depends on both.
    require(ap[0x104f0ffe-BASE:0x104f1000-BASE]==b'\xe3\x63' and
            ap[0x10964b12-BASE:0x10964b16-BASE]==b'\x41\x46\xb0\x47','task entry store or walker call')

if __name__=='__main__':
    data=Path(sys.argv[1]).read_bytes()
    abi=json.loads((HERE/'abi.json').read_text())
    for label in REFUSED_LABELS:
        require(not emulator_label(label), 'label accepted as the emulation profile: '+repr(label))
    require(emulator_label('EMU-ONLY-P725'), 'emulator label refused')
    print('PASS label: EMU-ONLY-P725 accepted;', len(REFUSED_LABELS), 'TMG, candidate and malformed labels refused')
    check(data,abi)
    for group in ['functions','calls','witnesses']:
        print('PASS',group,len(abi[group]))
        for name,row in abi[group].items():
            saved=row['sha256']
            row['sha256']=''
            try:
                check(data,abi)
            except ValueError as e:
                require('window mismatch' in str(e),'unexpected negative: '+str(e))
            else:
                raise ValueError('unchecked '+name)
            finally:
                row['sha256']=saved
    print('PASS negative checks: every primary row rejects an incorrect digest')
