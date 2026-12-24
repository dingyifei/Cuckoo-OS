"""Checks the stock 1.0.7.22 addresses of abi.json, which the backup refresh depends on, against the stock AP. Offline and
read-only: no extraction, patch generation or linking.

It also checks the numbers that the refresh's own sources hold (constants()): the boot record, the pending reply, the running
AP's place in NOR and the member limits, the last two against the installer's module table, for which it needs the ZIP.

  python3 -I -B verify_abi.py <the stock ZIP, or its nuttx_ap.bin>

It runs in a release tree and in an emulator tree; the tree's label and its emuOnly field must name the same one of the two."""
from pathlib import Path
from hashlib import sha256
import json
import re
import struct
import sys
import zipfile

HERE = Path(__file__).resolve().parent
FW = HERE.parents[1]/'firmware'
BASE = 0x10190000

def require(ok, what):
    if not ok:
        raise ValueError(what)

def emulator_label(label):
    """Only an emulator label (EMU-ONLY-<NAME>, as build.py EMU_LABEL) is the emulation profile; never a TMG or candidate name."""
    return re.fullmatch(r'EMU-ONLY-[A-Z0-9]+',label) is not None and 'TMG' not in label

# Labels that are never the emulation profile. A later edit that widens emulator_label fails here.
REFUSED_LABELS = ('TMG27', 'StrixOS-1.0.7.22-TurboIO-TMG27-1', 'StrixOS-1.0.7.22-TurboIO-TMG27-CANDIDATE-1',
                  'TMG27-CANDIDATE', 'CANDIDATE', 'EMU-ONLY-TMG27', 'EMU-ONLY-P725-CANDIDATE', 'EMU-ONLY-', '')

def profile(emu_only, label):
    """'emulator' or 'release': what both the emuOnly field and the label say."""
    require(bool(label) and emu_only is emulator_label(label), 'emuOnly and the label name different profiles')
    return 'emulator' if emu_only else 'release'

def read_stock(path):
    """The stock AP, and the installer when the ZIP is given (else None)."""
    if not zipfile.is_zipfile(path):
        return path.read_bytes(), None
    with zipfile.ZipFile(path) as z:
        return z.read('nuttx_ap.bin'), z.read('nuttx_ota.bin')

def sources():
    """The texts constants() reads: the refresh's own numbers are written there, not in link.ld."""
    names = ('hooks.h', 'target.h', 'backup_refresh.c')
    texts = {n: (FW/'src/recovery-v1'/n).read_text() for n in names}
    texts['trampolines.S'] = (FW/'trampolines.S').read_text()
    return texts

# The installer's module table in nuttx_ota.bin: rows of id, address, size and a zero, up to id 0xffffffff.
MODULES_AT = 0x32474
# The core's member limits in their order (backup_refresh.h BR_AUDIO to BR_VAD), by the installer's module ID.
MEMBER_MODULES = (0x29, 0x27, 0x2a, 0x28, 0x26, 0x22, 0x24)

def constants(ap, ota, texts):
    """The numbers in the C sources that say where stock keeps the boot record, the pending reply and the running AP."""
    def define(name, header):
        found = re.findall(r'^#define %s (0x[\da-f]+)u$' % name, texts[header], re.M)
        require(len(found)==1, 'one define of '+name)
        return int(found[0],16)
    def word(address):
        return struct.unpack_from('<I',ap,address-BASE)[0]
    def code(address, text):
        raw=bytes.fromhex(text)
        return ap[address-BASE:address-BASE+len(raw)]==raw
    require(define('BR_REC_MAGIC','hooks.h')==word(0x108691fc) and define('BR_REC_PEND','hooks.h')==word(0x10862220) and
            define('BR_REC_ADOP','hooks.h')==word(0x1086247c) and define('BR_REC_IDLE','hooks.h')==0xffffffff,'record words')
    # The confirm reads the magic with movs r0,#0x20 right before its call of re_word, the record check the state with #0x24.
    require(code(0x10869124,'2020') and define('BR_REC_MAGIC_AT','hooks.h')==0x20 and
            code(0x108691ca,'2420') and define('BR_REC_STATE_AT','hooks.h')==0x24,'record offsets')
    # The expected reply: add.w r3,r5,#0x22000; ldr.w r2,[r3,#0x184].
    require(code(0x10868576,'05f50833d3f88421') and define('BR_OTA_PENDING_REPLY','hooks.h')==0x22184,'pending reply offset')
    # br_confirm_shim hands over r5, where the caller keeps the state (check() ties that to stock).
    shim=texts['trampolines.S'].split('\nbr_confirm_shim:\n')
    require(len(shim)==2 and [x.split('@')[0].strip() for x in shim[1].split('\n\n')[0].splitlines()]==
            ['mov r0,r5','b.w br_hook_confirm'],'confirm shim')
    if ota is None:
        return 'the boot record, the pending reply and the confirm shim (no installer in a bare AP: its module table is not read)'
    require(sha256(ota).hexdigest()==json.loads((FW/'build-inputs.json').read_text())['stockMembers']['nuttx_ota.bin'],'wrong stock installer')
    modules={}
    for at in range(MODULES_AT,MODULES_AT+16*16,16):
        number,address,size,_=struct.unpack_from('<4I',ota,at)
        if number==0xffffffff:
            break
        modules[number]=(address,size)
    require(modules[0x27]==(define('BRT_AP_NOR','target.h'),define('BRT_AP_WINDOW','target.h')),'the running AP in NOR')
    limits=re.findall(r'^static const uint32_t limits\[BR_COUNT\]=\{(.*),BR_MANIFEST_MAX\};$',texts['backup_refresh.c'],re.M)
    require(len(limits)==1 and [int(x,16) for x in limits[0].split(',')]==[modules[m][1] for m in MEMBER_MODULES],'member limits')
    return 'the boot record, the pending reply, the confirm shim, the running AP and seven member limits'

# One wrong number for each rule of constants(): every one must be refused.
WRONG = (('hooks.h','0x4f544156u'),('hooks.h','0x50454e44u'),('hooks.h','0x41444f50u'),('hooks.h','0xffffffffu'),
         ('hooks.h','BR_REC_MAGIC_AT 0x20u'),('hooks.h','BR_REC_STATE_AT 0x24u'),('hooks.h','0x22184u'),
         ('target.h','0x30190000u'),('target.h','0x9f0000u'),('backup_refresh.c','0xf3000'),('trampolines.S','mov r0,r5\n b.w br_hook_confirm'))
def wrong(text, number):
    require(text.count(number)==1, 'not once in its source: '+number)
    return text.replace(number,number[:-2]+('7' if number[-2]!='7' else '6')+number[-1])

def check(ap, ledger):
    spec = json.loads((FW/'build-inputs.json').read_text())
    require(spec['stockBase']=='1.0.7.22', 'the tree is not on stock 1.0.7.22')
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
    # br_ready_ldr (hooks.c br_literal): ldr r3,[pc,#0x24] at 0x1085bd98 loads the word at 0x1085bdc0, and the next
    # instruction, stlb r2,[r3] with r2 = 1, sets the byte there.
    require(linked.get('br_ready_ldr',0x1085bd99)==0x1085bd99 and
            ap[0x1085bd96-BASE:0x1085bd9e-BASE]==b'\x01\x22\x09\x4b\xc3\xe8\x8f\x2f' and
            ((0x1085bd98+4)&~3)+9*4==0x1085bdc0,'advertising byte load')
    # One object everywhere: the init (0x109eb3da), the remote dispatch (0x10868a44) and the local start (0x10868ae4) take
    # r0 from the same getter, which returns the literal at 0x1085a14c. hooks.c reads the busy fields at offsets from it.
    def bl_target(a):
        lo,hi=struct.unpack_from('<HH',ap,a-BASE);s=(lo>>10)&1
        d=((1^s^((hi>>13)&1))<<23)|((1^s^((hi>>11)&1))<<22)|((lo&1023)<<12)|((hi&2047)<<1)
        return a+4+d-(s<<24)
    require(all(bl_target(a)==0x1085a118 for a in (0x109eb3b8,0x10868a3c,0x10868ae0)) and
            ap[0x109eb3bc-BASE:0x109eb3be-BASE]==b'\x04\x46' and ap[0x109eb3d8-BASE:0x109eb3da-BASE]==b'\x20\x46' and
            ap[0x1086861e-BASE:0x10868620-BASE]==b'\x28\x46','one update service object')
    # br_confirm_shim: the caller keeps the record state in r5 (mov r5,r0 after the idle read at 0x10862024).
    require(bl_target(0x10862024)==0x10868fc0 and ap[0x10862028-BASE:0x1086202a-BASE]==b'\x05\x46','confirm state in r5')

if __name__=='__main__':
    data,installer=read_stock(Path(sys.argv[1]))
    abi=json.loads((HERE/'abi.json').read_text())
    for label in REFUSED_LABELS:
        require(not emulator_label(label), 'label accepted as the emulation profile: '+repr(label))
    require(emulator_label('EMU-ONLY-P725'), 'emulator label refused')
    print('PASS label: EMU-ONLY-P725 accepted;', len(REFUSED_LABELS), 'TMG, candidate and malformed labels refused')
    for emu_only, label in ((True, 'TMG27'), (False, 'EMU-ONLY-P725'), (False, '')):
        try:
            profile(emu_only, label)
        except ValueError:
            continue
        raise ValueError('a mixed profile is accepted: %s, %r' % (emu_only, label))
    print('PASS profile:', profile(json.loads((FW/'build-inputs.json').read_text())['emuOnly'], (FW/'RELEASE').read_text().strip()))
    check(data,abi)
    texts=sources()
    print('PASS constants:',constants(data,installer,texts))
    for name,number in WRONG:
        if installer is None and name in ('target.h','backup_refresh.c'):
            continue
        planted={**texts,name:wrong(texts[name],number)}
        try:
            constants(data,installer,planted)
        except ValueError:
            continue
        raise ValueError('a wrong number is accepted: '+number)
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
