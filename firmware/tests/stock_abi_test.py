"""Offline byte pins for the existing carousel RAM ABI and raw input call path, on the tree's stock base."""
from pathlib import Path
import argparse,hashlib,importlib.util,json,struct,zipfile
FW=Path(__file__).resolve().parents[1]
# The 11 ranges as pinned on stock 1.0.5.5 (TMG3..TMG9). On another base each range is mapped through the rebase
# table chain (tools/rebase_apply.py TABLES: 1.0.5.5 to 1.0.5.12, then 1.0.5.12 to 1.0.6.11 once that file exists),
# each table's stockAbiRanges partner (equal bytes except moved branch targets), with that base's hash.
RANGES=[
 (0x10669be6,36,'1112e6219badce0aad1978cc1809d4dcad97603f85465818616cc6a8bb49112d'),
 (0x1071e648,16,'f3cc17451ec4e8ed124d7d08c8c1d4534bc5e83da7843347bf82f6ae658d2af6'),
 (0x1071e5f4,68,'6a8dd2fa23a77707ec33105aefeb4e09b1d7046c10b1f35b46ee45fc3e165648'),
 (0x1066a820,74,'4e80f580596e4fafcc6c018e3c203115e437c1bee02f1c6e2f269c4370e86bf7'),
 (0x10669b8c,24,'c1cdae9d2d6b25b3ff14c10df123f86f6f56105dbb5784d7ec2edb88bb1f938f'),
 (0x105ebc3c,32,'376277e584a942c2db2f865978737d7e4ad7f76c00ad69c3bac9d7c3f63c2273'),
 (0x10568dac,24,'f8215195eb9c84cf913c179b3a05d6ed89deadd7d2dae27eebda2ae300e20f37'),
 (0x10568d4e,28,'ac7476097f2ba2bce8427130eff0a7705a7860cd551134860d11e17ede188d73'),
 (0x1066a712,18,'77ae3ae8ee8475e1f9525e348b6f8304daa4e0e81d6ca9b5366c1cea1ff908e5'),
 (0x106fb1d0,54,'10f510dff1985bfa38bc7d5166e19d20674c94294857102b183274bb70f000b3'),
 (0x10566aa4,112,'53bb9c1c48fff0408f3107a3029b2909c8fcd7e9b50872e82b3d83532dffafc4'),
]
KEYS=('offset','address','before','kind','target','pad')
# A range a table marks "changed" (format 2 verdict) must be listed here with the table's newSHA256: {(to, new): (newSHA256, reason)}.
# Each hash is the sha256 of the new range's bytes in the AP of the table's `to` base. expected() compares every listed
# hash with its table's newSHA256 for every format-2 table of the chain, also one the tree has not reached yet (the
# 1.0.7.22 ones while the tree is on 1.0.6.11); main() re-hashes only the ranges of the tree's base from the stock ZIP,
# so the 1.0.7.22 bytes are re-read once the tree is on 1.0.7.22.
# The 18-byte range at new 0x106a4fd6 has the same bytes as before, so its verdict is shift and it is not listed.
REVIEWED_ABI_CHANGES={
 ('1.0.6.11','0x106a44aa'):('755509019f74cc45d6b956024ed6e79ffd0e69085e23441ad69593edf84dc845','menu ctor: count movs r1,#7 became #8, and the strd/str/strb fields moved by +0x10'),
 ('1.0.6.11','0x106a50e0'):('dfe8def906c2a6575bdf8549503c5baafadef808cf58b63c41fa539def28e64b','native_snap: fields 0xab/0xac/0x90/0x88 moved by +0x10'),
 ('1.0.6.11','0x106a4450'):('23a5c4565dd9c124e612bf70b677aa32e26d8e3bbf2141bc0be98e5fde25913d','field 0x88 became 0x98, and adds r0,#0xa0 became #0xb0'),
 ('1.0.6.11','0x105a4bc4'):('1767276c38151d69283d70e4a1fbe87a5a30e3dc6cf1cdf49851d0ff5369d150','the pool word at +108 is the code pointer of the 24-byte range at old 0x1058_280c (new 0x105a_6eb0): 0x1058_280d became 0x105a_6eb1'),
 # 1.0.6.11 to 1.0.7.22: the menu constructor's motion wrapper and initializer (P16: the 1.0.7.22 constructor hook arms on
 # the count they store), each through a reviewed site pair, and the input event monitor's registration span. The keys
 # are written with digit separators, so this file holds no 1.0.7.22 address token while the tree is on 1.0.6.11.
 ('1.0.7.22',hex(0x108b_ce2a)):('1a376c30355ed32bb0e3d977eb641a9789039b8caf03dd7af893e57d2d6c5a7b','motion wrapper: 42 bytes of body where 1.0.6.11 has 16 (it sets up more state); its call at +8 still reaches the initializer'),
 ('1.0.7.22',hex(0x108f_2af4)):('0b30edd896a35da4586eacb86d139da21a31538e3c9b6b6655976c2898db3442','motion initializer: its stores reordered (70 bytes of body); the count is still clamped to at least 1 and stored at +0x24 / +0x28'),
 ('1.0.7.22',hex(0x105d_ca54)):('0a6d4908560f0cf1a69c588714d2b355a70d38d60d70243ab41a4b6cc41a88a1','input event monitor registration: its owner flag and fields moved by +0x20 and a second registration was added'),
}
# An edit whose before changed other than in BL/B.W immediates must be listed with exactly this new before:
# {(to, role): newBefore}. Typed from the bytes of the 1.0.6.11 AP
# (sha256 9bbf7be31ebb7f8600e6ea4bf51831a151e2af6d4eb8e6ccfcf55d67f2e71260) at the readiness addresses.
REVIEWED_BEFORE_CHANGES={
 ('1.0.6.11','Menu replacement frame_start'):'1e2380b5',   # clamp to 6 replaced by usat 0..7; b.w covers two instructions
 ('1.0.6.11','Menu replacement label_index'):'90b581f3',   # clamp to 6 replaced by usat 0..7; full replacement
 ('1.0.6.11','284-byte menu allocation'):'4ff4867050f07cfc',   # mov.w r0,#0x10c + bl, 8 bytes (pad 2)
 ('1.0.6.11','Carousel item count 7 to 13'):'0821',   # stock count 8
 ('1.0.6.11','File callback registration'):'00242048214b84610360',   # the two ldr literal offsets moved by 4 bytes
 ('1.0.6.11','816-byte board allocation'):'4ff430704ef006ff',   # TMG23 addRawEdits: movs r0,#0xf8 became mov.w r0,#0x2c0 + bl
 # 1.0.6.11 to 1.0.7.22 (DESIGN-TABLE-R2 section 2): the resized stock objects, read from the 1.0.7.22 AP by the derive.
 ('1.0.7.22','284-byte menu allocation'):'4ff42f7064f06cfc',   # mov.w r0,#0x2bc + bl (stock menu object 0x10c -> 0x2bc)
 ('1.0.7.22','816-byte board allocation'):'4ff4327062f08cfb',   # mov.w r0,#0x2c8 + bl (BoardView 0x2c0 -> 0x2c8)
}
# A format-2 raw edit keeps newAfter == oldAfter (the patched bytes stay the TMG3 ones) unless listed here with exactly
# this new after: {(to, role): (newAfter, reason)}. Ships empty; filling it is an owner decision in a reviewed commit.
REVIEWED_AFTER_CHANGES={('1.0.6.11','Carousel item count 7 to 13'):('0e21','8 stock + 6 module tiles (F4)')}
# The edits of each base's newOnly block (owner decision 2026-12-06, build.py check_new_only), by base, in block order,
# each with its module target. main() holds a tree's newOnly edits to the list of its base: the same roles in the same
# order, kind bw for an entry trampoline row and bl for a call site, and the listed target. Once a table leaving that base
# is committed the tree has no newOnly block: that table retires some of them (retireEdits) and carries the others as
# ordinary rows, which the tree then holds at the table's own site, before and pad, and which the chain walk takes from
# the table's row into the next base (each a BL call site, pad 0).
NEW_ONLY_EDITS={'1.0.6.11':{'Call site board_show':'m8_hook_board_show','Initialize board tail after stock constructor':'m8_hook_board_ctor',
                            'Call site notif_layout_font':'notif_card_layout_thunk'},
                # port-1 S4: the menu as a list of app records (steps 4b-4d) and the rows the 1.0.6.11 to 1.0.7.22 table
                # retires and carries (DESIGN-TABLE-R2 section 6)
                '1.0.7.22':{'Call site records (build)':'m8_records_shim','Call site records (rebuild)':'m8_rebuild_shim',
                            'Call site tile':'m8_hook_tile','Entry trampoline label_key':'m8_hook_label_key',
                            'Call site launch_id':'m8_hook_launch_id','Entry trampoline knob':'m8_hook_knob',
                            'Entry trampoline show':'m8_hook_show','Entry trampoline hide':'m8_hook_hide',
                            'Entry trampoline destroy':'m8_hook_destroy','Entry trampoline event':'m8_hook_event',
                            'Entry trampoline wheel_read':'lock_hook_wheel_read',
                            'Initialize tail after new stock constructor':'m8_hook_ctor',
                            'Call site board_show':'m8_hook_board_show',
                            'Initialize board tail after stock constructor':'m8_hook_board_ctor',
                            'Call site dnd_refresh_lang':'dnd_refresh',
                            'Call site dump_select':'dump_hook_select',
                            # the Live Rewind lock rule: the RecallController trigger entry (owner question 5 of the
                            # 1.0.7.22 device plan)
                            'Entry trampoline recall_trigger':'lock_hook_recall_trigger',
                            # the lock's microphone rules (TMG27): MuseChat's recorder start
                            'Call site muse_recorder_start':'lock_hook_muse_start',
                            # and the assistant's second recorder, openNormalRecorder
                            'Call site normal_recorder':'lock_hook_normal_recorder',
                            # the recorder list guard: the list load's call in RecorderService::init
                            'Call site rec_load':'rec_hook_load',
                            # a card whose notification is gone from the phone is skipped (notif-v1/notif_gone.c)
                            'Call site ancs_removed':'notif_gone_cancel','Call site notif_waiting':'notif_gone_may_show',
                            # the text size: Simplified Chinese error and Do Not Disturb pages
                            'Call site font_zh':'tft_zh_font',
                            # the tuner: stock's algo record session gives plain samples to a session of ours
                            'Call site algo_mode':'tuner_mode_shim','Call site algo_reader':'tuner_reader_shim',
                            # EMU ONLY: the backup refresh's observer (src/recovery-v1/observe.c); not in a candidate
                            'Call site re_init_log':'re_init_log','Call site re_confirm_log':'re_confirm_log',
                            'Call site re_dispatch_log':'re_dispatch_log','Call site re_observe_idle':'re_observe_idle',
                            # the backup refresh (src/recovery-v1/hooks.c): the confirm, its stage cleanup, the update
                            # service's init and the two starts of a new update
                            'Call site br_confirm':'br_confirm_shim','Call site br_confirm_cleanup':'br_hook_confirm_cleanup',
                            'Call site br_service_init':'br_hook_service_init','Call site br_remote_start':'br_hook_remote_start',
                            'Call site br_local_start':'br_hook_local_start'}}
# trampolines.S m8_rebuild_shim leaves stock's list rebuild from inside it. That is right only while stock's bytes from the
# rebuild's entry to the records call are exactly these: push {r4,r5,r7,lr}; mov r4,r0; sub sp,#16; add r7,sp,#0; adds r0,r7,#4.
REBUILD_PROLOGUE='b0b5044684b000af381d'
REBUILD_LEAVE='\n1:\nadd sp,#16\npop {r4,r5,r7,pc}'
FORMATS=('turboio-rebase-1','turboio-rebase-2')
VERDICTS=('shift','changed')
def load(path,name):
 spec=importlib.util.spec_from_file_location(name,path);module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
def branch_free(raw):
 """Thumb instruction units of `raw`, with the immediate of every BL/B.W masked out (the T4 type bits stay)."""
 out,i=[],0
 while i<len(raw):
  h=struct.unpack_from('<H',raw,i)[0]
  if h>>11 in (0x1d,0x1e,0x1f) and i+4<=len(raw):
   g=struct.unpack_from('<H',raw,i+2)[0]
   out.append(('branch',g&0xd000) if h>>11==0x1e and g&0xd000 in (0xd000,0x9000) else ('w',raw[i:i+4]));i+=4
  else:out.append(('h',raw[i:i+2]));i+=2
 return out
def expected(spec):
 """(ranges, the audited TMG3 patch set) on the tree's stock base, walked through the table chain from 1.0.5.5."""
 chain=load(FW/'tools/rebase_apply.py','stock_abi_rebase').table_chain(FW)
 original=json.loads((FW/'baseline/tmg3-build-inputs.json').read_text())
 assert len(original['edits'])==25,'the audited TMG3 patch set is 25 edits'
 base=spec['stockBase']
 assert chain and chain[0]['from']=='1.0.5.5','the table chain does not start at 1.0.5.5'
 assert [(int(r['old'],16),r['bytes'],r['oldSHA256']) for r in chain[0]['stockAbiRanges']]==RANGES,'rebase table ranges are not these 11'
 # Every review must be in use: for each format-2 table, the reviewed keys for its `to` are exactly its changed
 # ranges, each with exactly the table's newSHA256 (whether or not the walk below reaches that table), and no review
 # names a base that no format-2 table in the chain leads to.
 two_to=set()
 for t in chain:
  if t.get('format')!='turboio-rebase-2':continue
  two_to.add(t['to'])
  reviewed={k for k in REVIEWED_ABI_CHANGES if k[0]==t['to']}
  changed={(t['to'],r['new']) for r in t['stockAbiRanges'] if r.get('verdict')=='changed'}
  assert reviewed==changed,'%s to %s: reviewed ABI changes %s are not the changed ranges %s'%(t['from'],t['to'],sorted(reviewed),sorted(changed))
  for r in t['stockAbiRanges']:
   if r.get('verdict')=='changed':
    assert REVIEWED_ABI_CHANGES[(t['to'],r['new'])][0]==r['newSHA256'],'%s to %s: the reviewed hash of changed ABI range %s is not the table\'s newSHA256 %s'%(t['from'],t['to'],r['new'],r['newSHA256'])
 assert all(k[0] in two_to for k in REVIEWED_ABI_CHANGES),'reviewed ABI changes for a base with no format-2 table: %s'%sorted(k for k in REVIEWED_ABI_CHANGES if k[0] not in two_to)
 ranges,edits,at=RANGES,original['edits'],'1.0.5.5'
 for t in chain:
  if at==base:break
  assert t['from']==at,'table chain gap at %s'%at
  assert t.get('format') in FORMATS,'%s to %s: unknown table format %r'%(t['from'],t['to'],t.get('format'))
  two=t['format']=='turboio-rebase-2'
  if two:
   for r in t['stockAbiRanges']+t['edits']:assert r.get('verdict') in VERDICTS,'%s to %s: row verdict %r is not shift or changed'%(t['from'],t['to'],r.get('verdict'))
  for (to,role) in REVIEWED_AFTER_CHANGES:
   assert to!=t['to'] or two,'reviewed after for a format-1 table: %r'%role
  universe=t.get('provenance',{}).get('reviewed',{}).get('universe',{}) if two else {}
  # A format-2 table may retire old ranges and edits (rows with no counterpart on its `to`, or carried there as newOnly
  # rows): each must be one the walk holds, and leaves it here.
  retired_ranges=set(universe.get('retireAbiRanges',{}))
  assert retired_ranges<={hex(a) for a,_,_ in ranges},'%s to %s retires ABI ranges the walk does not hold: %s'%(t['from'],t['to'],sorted(retired_ranges-{hex(a) for a,_,_ in ranges}))
  ranges=[r for r in ranges if hex(r[0]) not in retired_ranges]
  carried_only=NEW_ONLY_EDITS.get(t['from'],{})
  retired_edits=set(universe.get('retireEdits',{}))
  assert retired_edits<={e['role'] for e in edits}|set(carried_only),'%s to %s retires edits the walk does not hold: %s'%(t['from'],t['to'],sorted(retired_edits-{e['role'] for e in edits}-set(carried_only)))
  edits=[e for e in edits if e['role'] not in retired_edits]
  carried_only={role:target for role,target in carried_only.items() if role not in retired_edits}
  # Ranges: the old column must be the previous result; a changed range must be reviewed with its new hash.
  assert [(int(r['old'],16),r['bytes'],r['oldSHA256']) for r in t['stockAbiRanges']]==ranges,'%s to %s ranges are not the previous ones'%(t['from'],t['to'])
  for r in t['stockAbiRanges']:
   if two and r['verdict']=='changed':
    listed=REVIEWED_ABI_CHANGES.get((t['to'],r['new']))
    assert listed and listed[0]==r['newSHA256'],'unreviewed changed ABI range %s on %s'%(r['new'],t['to'])
  ranges=[(int(r['new'],16),r['bytes'],r['newSHA256']) for r in t['stockAbiRanges']]
  rows={r['role']:r for r in t['edits']}
  # Edits added on this base: exactly the table's reviewed addEdits, then its addCallSites, then its addRawEdits (format
  # 2). An entry trampoline's before is the same on both bases; a call site's before is a BL on both (its new target is
  # the callee's new address, which rebase_derive.py and rebase_independent_test.py check from the images); a raw edit's
  # new before is the one listed in REVIEWED_BEFORE_CHANGES here, and each of its befores ends in its only BL/B.W, a BL,
  # with its pad (len - 4) / 2. Every earlier edit must still be a row.
  call_sites=dict(universe.get('addCallSites',{}))
  raw_edits=dict(universe.get('addRawEdits',{}))
  reviewed_add={**universe.get('addEdits',{}),**call_sites,**raw_edits}
  added=[r for r in t['edits'] if r['role'] not in {e['role'] for e in edits}]
  assert len(t['edits'])==len(rows) and all(e['role'] in rows for e in edits),'%s to %s edits'%(t['from'],t['to'])
  assert [r['role'] for r in added if r['role'] not in carried_only]==list(reviewed_add) and {r['role'] for r in added}-set(reviewed_add)==set(carried_only), \
   '%s to %s: added edits %s are not the reviewed addEdits %s and the carried newOnly edits %s'%(t['from'],t['to'],[r['role'] for r in added],list(reviewed_add),sorted(carried_only))
  for (to,role),value in REVIEWED_BEFORE_CHANGES.items():
   assert to!=t['to'] or role in rows,'reviewed before for unknown role %r'%role
  for (to,role) in REVIEWED_AFTER_CHANGES:
   assert to!=t['to'] or (role in rows and rows[role].get('oldAfter') is not None),'reviewed after for unknown raw role %r'%role
  mapped=[]
  for e in edits:
   r=rows[e['role']];assert (r['oldOffset'],r['oldAddress'],r['oldBefore'])==(e['offset'],e['address'],e['before']),e['role']
   if 'oldPad' in r:assert r['oldPad']==e['pad'],e['role']
   if two and e['kind']=='raw':
    # Both after columns are required: the old one ties to the previous after (TMG3 at the start), the new one must
    # equal it unless reviewed.
    assert 'oldAfter' in r and 'newAfter' in r,'%s: format-2 raw edit without oldAfter/newAfter'%e['role']
    assert r['oldAfter']==e['after'],'%s: oldAfter is not the previous after'%e['role']
    listed=REVIEWED_AFTER_CHANGES.get((t['to'],e['role']))
    if listed is not None:assert r['newAfter']==listed[0],'%s: newAfter %s is not the reviewed %s'%(e['role'],r['newAfter'],listed[0])
    else:assert r['newAfter']==r['oldAfter'],'%s: unreviewed after change %s -> %s'%(e['role'],r['oldAfter'],r['newAfter'])
   else:assert 'oldAfter' not in r and 'newAfter' not in r,'%s: after columns on a %s row of a %s table'%(e['role'],e['kind'],t['format'])
   listed=REVIEWED_BEFORE_CHANGES.get((t['to'],e['role']))
   if listed is not None:assert r['newBefore']==listed,'%s: newBefore %s is not the reviewed %s'%(e['role'],r['newBefore'],listed)
   else:assert branch_free(bytes.fromhex(r['oldBefore']))==branch_free(bytes.fromhex(r['newBefore'])),'unreviewed before change: '+e['role']
   n={**e,'offset':r['newOffset'],'address':r['newAddress'],'before':r['newBefore']}
   if two:assert r.get('newPad')==((len(r['newBefore'])//2-4)//2 if e['kind']!='raw' else 0),'%s: newPad %r does not fit newBefore'%(e['role'],r.get('newPad'))
   if 'newPad' in r:n['pad']=r['newPad']
   if two and e['kind']=='raw':n['after']=r['newAfter']
   mapped.append(n)
  for r in added:
   if r['role'] in carried_only:
    # A former newOnly call site of the from base: a BL on both bases (its new target is the callee's new address, which
    # rebase_derive.py and rebase_independent_test.py check from the images), pad 0, no after columns.
    for k in ('oldBefore','newBefore'):
     b=bytes.fromhex(r[k]);h1,h2=int.from_bytes(b[:2],'little'),int.from_bytes(b[2:4],'little')
     assert r['role'].startswith('Call site ') and len(b)==4 and h1>>11==0b11110 and h2>>14==0b11 and h2>>12&1,'carried newOnly edit %s: %s %s is not a BL'%(r['role'],k,r[k])
    assert (r['kind'],r.get('oldPad'),r['newPad'])==('bl',0,0) and 'oldAfter' not in r and 'newAfter' not in r,'carried newOnly edit %s: kind, pads or after columns'%r['role']
    mapped.append({'offset':r['newOffset'],'address':r['newAddress'],'before':r['newBefore'],'role':r['role'],'kind':'bl','target':carried_only[r['role']],'pad':0})
    continue
   a=reviewed_add[r['role']]
   if r['role'] in raw_edits:
    ends=[branch_free(bytes.fromhex(r[k])) for k in ('oldBefore','newBefore')]
    assert all(len(u)>=2 and u[-1]==('branch',0xd000) and not any(x[0]=='branch' for x in u[:-1]) for u in ends),'raw edit %s: a before does not end in its only BL/B.W, a BL'%r['role']
    assert r['newBefore']==REVIEWED_BEFORE_CHANGES.get((t['to'],r['role'])),'raw edit %s: newBefore %s is not the reviewed before change'%(r['role'],r['newBefore'])
    assert (r['oldAddress'],r['newAddress'],r['oldBefore'],r['kind'],r['oldPad'],r['newPad'])==(a['old'],a['new'],a['before'],'bl',(len(a['before'])//2-4)//2,(len(r['newBefore'])//2-4)//2),'added raw edit %s is not its reviewed entry'%r['role']
   elif r['role'] in call_sites:
    nb=bytes.fromhex(r['newBefore']);h1,h2=int.from_bytes(nb[:2],'little'),int.from_bytes(nb[2:4],'little')
    assert r['role'].startswith('Call site ') and len(nb)==4 and h1>>11==0b11110 and h2>>14==0b11 and h2>>12&1,'call site %s: newBefore %s is not a BL'%(r['role'],r['newBefore'])
    assert (r['oldAddress'],r['newAddress'],r['oldBefore'],r['kind'],r['newPad'])==(a['old'],a['new'],a['before'],'bl',0),'added call site %s is not its reviewed entry'%r['role']
   else:
    assert (r['oldAddress'],r['newAddress'],r['oldBefore'],r['newBefore'],r['kind'],r['newPad'])==(a['old'],a['new'],a['before'],a['before'],a['kind'],0),'added edit %s is not its reviewed entry'%r['role']
   mapped.append({'offset':r['newOffset'],'address':r['newAddress'],'before':r['newBefore'],'role':r['role'],'kind':r['kind'],'target':a['target'],'pad':r['newPad']})
  edits,at=mapped,t['to']
 assert at==base,'stock base %r has no rebase column'%base
 return ranges,edits
def first_difference(tree,expected):
 """The tree's edits must equal the expected list in KEYS; a failure names the first differing row and field."""
 for i,(e,x) in enumerate(zip(tree,expected)):
  for k in KEYS:
   if e.get(k)!=x.get(k):
    raise AssertionError('edit %d %r: %s is %r, the expected list has %r (its row %r)'%(i,e.get('role'),k,e.get(k),x.get(k),x.get('role')))
 if len(tree)!=len(expected):
  i=min(len(tree),len(expected))
  raise AssertionError('the tree has %d edits, the expected list %d: the first unmatched row is %d %r'%(
   len(tree),len(expected),i,(tree if len(tree)>len(expected) else expected)[i].get('role')))
def elf32(symbols,text):
 """A minimal 32-bit little-endian ELF (null, .text, .symtab, .strtab, .shstrtab section headers; .text has no bytes):
 `symbols` are (name, value, bind, type, section index: 1 .text, 0xfff1 absolute, 0 undefined)."""
 shstr=b'\0.text\0.symtab\0.strtab\0.shstrtab\0';strtab=b'\0';syms=[bytes(16)]
 for name,value,bind,kind,index in symbols:
  syms.append(struct.pack('<IIIBBH',len(strtab),value,0,bind<<4|kind,0,index));strtab+=name.encode()+b'\0'
 symtab=b''.join(syms);body=symtab+strtab+shstr;shoff=(52+len(body)+3)&~3
 heads=[(0,)*10,(1,8,6,text[0],0,text[1],0,0,4,0),(7,2,0,0,52,len(symtab),3,1,4,16),(15,3,0,0,52+len(symtab),len(strtab),0,0,1,0),
        (23,3,0,0,52+len(symtab)+len(strtab),len(shstr),0,0,1,0)]
 head=b'\x7fELF\x01\x01\x01'+bytes(9)+struct.pack('<HHIIIIIHHHHHH',2,40,1,0,0,shoff,0,52,0,0,40,len(heads),4)
 return head+body+bytes(shoff-52-len(body))+b''.join(struct.pack('<10I',*h) for h in heads)
def module_symbol_plants(spec):
 """build.py module_functions (B1-1 of the S5 review): the edits' targets and the Entry trampolines' stock_<name> copies
 come from one global function each in the module .text. A synthetic module ELF holding the tree's names passes; each
 plant on one target and on one stock_ copy (a static function of the same name, the definition made local, a second
 global, a weak one, an object, a link.ld row, an address outside .text, no definition) is refused. Returns the plants."""
 build=load(FW/'build.py','stock_abi_build')
 branched=[e for e in spec['edits'] if e['kind']!='raw']
 names=sorted({e['target'] for e in branched}|{'stock_'+e['role'].removeprefix('Entry trampoline ') for e in branched if e['role'].startswith('Entry trampoline ')})
 assert names and any(n.startswith('stock_') for n in names),'no edit target or stock_ copy to plant on'
 text=(int(spec['moduleVA'],16),0x1000)
 address={n:text[0]+4*i|1 for i,n in enumerate(names)}
 clean=[(n,address[n],1,2,1) for n in names]
 assert build.module_functions(*build.elf_symbols(elf32(clean,text)),names)==address,'the clean symbol table was not read back'
 planted=0
 for name in (sorted(n for n in names if not n.startswith('stock_'))[0],sorted(n for n in names if n.startswith('stock_'))[0]):
  a,rest=address[name],[r for r in clean if r[0]!=name]
  for why,rows,want in (('a static function of the same name',rest+[(name,a,1,2,1),(name,a+0x40,0,2,1)],'2 definitions'),
                        ('the definition made local',rest+[(name,a,0,2,1)],'not a global function'),
                        ('a second global definition',rest+[(name,a,1,2,1),(name,a+0x40,1,2,1)],'2 definitions'),
                        ('a weak definition',rest+[(name,a,2,2,1)],'not a global function'),
                        ('an object, not a function',rest+[(name,a,1,1,1)],'not a global function'),
                        ('a link.ld row (absolute)',rest+[(name,a,1,0,0xfff1)],'not a global function'),
                        ('an address outside the module .text',rest+[(name,text[0]+text[1]|1,1,2,1)],'not a global function'),
                        ('no definition (undefined only)',rest+[(name,0,1,0,0)],'0 definitions')):
   try:build.module_functions(*build.elf_symbols(elf32(rows,text)),names)
   except AssertionError as e:
    assert str(e).startswith('module symbol %s: %s'%(name,want)),(why,str(e));planted+=1;continue
   raise SystemExit('FAIL stock ABI: build.py module_functions accepted %s for %s'%(why,name))
 return planted
def binders(scope,name):
 """The nodes under `scope` that bind `name`: a name stored or deleted (assignments, loop, with and walrus targets,
 comprehension variables), a def or class, an import alias (including *), an argument, an except name, a match capture, or a global
 or nonlocal declaration."""
 import ast
 match=tuple(getattr(ast,k) for k in ('MatchAs','MatchStar') if hasattr(ast,k))
 out=[]
 for n in ast.walk(scope):
  if (isinstance(n,ast.Name) and n.id==name and not isinstance(n.ctx,ast.Load)
      or isinstance(n,(ast.FunctionDef,ast.AsyncFunctionDef,ast.ClassDef)) and n.name==name
      or isinstance(n,ast.alias) and (n.name=='*' or (n.asname or n.name.split('.')[0])==name)
      or isinstance(n,ast.arg) and n.arg==name
      or isinstance(n,ast.ExceptHandler) and n.name==name
      or match and isinstance(n,match) and n.name==name
      or hasattr(ast,'MatchMapping') and isinstance(n,ast.MatchMapping) and n.rest==name
      or isinstance(n,(ast.Global,ast.Nonlocal)) and name in n.names):
   out.append(n)
 return out
def build_wiring(source):
 """build.py build() encodes the edits from module_functions() (G-new-1 of the S5 fix check: module_symbol_plants shows
 what that function refuses, not that build() uses it). Read from build.py's syntax tree (`source`):
  - in build(), the name `functions` is bound exactly once (binders: no second assignment, loop target, import, nested
    def or argument of that name), by functions = module_functions(*elf_symbols(...), names);
  - every load of `functions` in build() is the value of a read subscript functions[...] or the functions.items() call
    that a for loop iterates (the llvm-nm cross-check): no subscript store or delete, no other method call (update,
    setdefault, pop), no alias and no passing the table on;
  - in the whole of build.py, module_functions and elf_symbols are bound only by their one top-level def each, so no
    local or module-level rebinding replaces them;
  - every expression in build() that reads an edit's target (written e['target']) or names an Entry trampoline's module
    copy ('stock_' + ...) is the key of a functions[...] read or part of the `names` list given to module_functions,
    with at least one read of each kind.
 So build() takes an edit's target and stock_ copy from module_functions' table, and that table is not changed after
 it is made. This is a syntax check: it does not follow names reached dynamically (exec, globals(), setattr on the
 module) or the 'target' key spelt another way (e.get('target')). Returns the number of functions[...] reads of the
 two kinds."""
 import ast
 tree=ast.parse(source)
 fns=[n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name=='build']
 assert len(fns)==1,'build.py has %d top-level functions named build, not 1'%len(fns)
 parent={}
 for node in ast.walk(fns[0]):
  for child in ast.iter_child_nodes(node):parent[child]=node
 top={n.name:n for n in tree.body if isinstance(n,ast.FunctionDef)}
 for name in ('module_functions','elf_symbols'):
  where=binders(tree,name)
  assert where==[top.get(name)],'build.py binds %s at lines %s, not only by its one top-level def'%(
   name,sorted(getattr(n,'lineno',0) for n in where))
 bound=binders(fns[0],'functions')
 assert len(bound)==1,'build.py build() binds the name functions %d times, not once'%len(bound)
 call=parent[bound[0]].value if isinstance(parent[bound[0]],ast.Assign) and parent[bound[0]].targets==[bound[0]] else None
 assert (isinstance(call,ast.Call) and isinstance(call.func,ast.Name) and call.func.id=='module_functions' and len(call.args)==2
         and isinstance(call.args[0],ast.Starred) and isinstance(call.args[0].value,ast.Call) and isinstance(call.args[0].value.func,ast.Name)
         and call.args[0].value.func.id=='elf_symbols' and isinstance(call.args[1],ast.Name) and call.args[1].id=='names'),\
  'build.py build(): functions is not bound by functions = module_functions(*elf_symbols(...), names)'
 for n in ast.walk(fns[0]):
  if not (isinstance(n,ast.Name) and n.id=='functions' and isinstance(n.ctx,ast.Load)):continue
  p=parent[n]
  if isinstance(p,ast.Subscript) and p.value is n and isinstance(p.ctx,ast.Load):continue
  call=parent.get(p)
  if (isinstance(p,ast.Attribute) and p.attr=='items' and isinstance(call,ast.Call) and call.func is p and not call.args
      and not call.keywords and isinstance(parent.get(call),ast.For) and parent[call].iter is call):continue
  raise AssertionError('build.py build() line %d uses functions other than to read functions[...] or to loop over '
                       'functions.items() (a store, a delete, another call, an alias or a hand-off)'%n.lineno)
 names=[n for n in ast.walk(fns[0]) if isinstance(n,ast.Assign) and [t.id for t in n.targets if isinstance(t,ast.Name)]==['names']]
 assert len(names)==1,'build.py build() assigns names %d times, not once'%len(names)
 inside_names={id(n) for n in ast.walk(names[0].value)}
 def kind(n):
  if isinstance(n,ast.Subscript) and isinstance(n.slice,ast.Constant) and n.slice.value=='target':return 'target'
  if isinstance(n,ast.BinOp) and isinstance(n.op,ast.Add) and isinstance(n.left,ast.Constant) and n.left.value=='stock_':return 'stock_'
  return None
 keyed={'target':0,'stock_':0}
 for n in ast.walk(fns[0]):
  k=kind(n)
  if k is None or id(n) in inside_names:continue
  p=parent[n]
  if isinstance(p,ast.Subscript) and p.slice is n and isinstance(p.value,ast.Name) and p.value.id=='functions':keyed[k]+=1;continue
  raise AssertionError('build.py build() line %d reads %s outside the functions table (module_functions) and the names list'%(
   n.lineno,"an edit's target" if k=='target' else 'a stock_ copy'))
 assert all(keyed.values()),'build.py build() has no functions[...] subscript by %s'%[k for k,v in keyed.items() if not v]
 return sum(keyed.values())
def wiring_plants(source):
 """build_wiring's self-check: each plant adds one line to build.py's source in memory, in build() right after or
 right before the functions binding (at its indent) or at the end of the file, and must be refused by its named line.
 Returns the number refused."""
 import ast
 fn=[n for n in ast.parse(source).body if isinstance(n,ast.FunctionDef) and n.name=='build'][0]
 bind=[n for n in ast.walk(fn) if isinstance(n,ast.Assign) and any(isinstance(t,ast.Name) and t.id=='functions' for t in n.targets)]
 assert len(bind)==1,'build_wiring self-check: no single functions binding to plant around'
 bind=bind[0]
 lines=source.splitlines(keepends=True)
 after,before,end,pad=bind.end_lineno,bind.lineno-1,len(lines),' '*bind.col_offset
 refused=0
 for why,at,line,want in (
   ("an in-place rewrite from llvm-nm's table",after,pad+'for k in list(functions): functions[k] = symbols[k] | 1','uses functions other than'),
   ("an update() from llvm-nm's table",after,pad+'functions.update({k: v | 1 for k, v in symbols.items()})','uses functions other than'),
   ('a subscript store alone',after,pad+'functions[names[0]] = 1','uses functions other than'),
   ('items outside a for loop',after,pad+'functions.items()','uses functions other than'),
   ('a deleted row',after,pad+'del functions[names[0]]','uses functions other than'),
   ('an alias',after,pad+'table = functions','uses functions other than'),
   ('the table handed to another function',after,pad+'print(functions)','uses functions other than'),
   ('a second binding of functions',after,pad+'functions = dict(functions)','binds the name functions 2 times'),
   ('functions as a loop target',after,pad+'for functions in ():pass','binds the name functions 2 times'),
   ('a local module_functions before the binding',before,pad+'module_functions = lambda sections, rows, names: {n: symbols[n] | 1 for n in names}','binds module_functions'),
   ('a local elf_symbols before the binding',before,pad+'elf_symbols = lambda data: (None, None)','binds elf_symbols'),
   ('module_functions imported under its name',before,pad+'from json import loads as module_functions','binds module_functions'),
   ('a star import',end,'from helpers import *','binds module_functions'),
   ('a module-level rebinding of module_functions',end,'module_functions = lambda sections, rows, names: {}','binds module_functions')):
  planted=''.join(lines[:at]+[line+'\n']+lines[at:])
  try:build_wiring(planted)
  except AssertionError as e:
   if want not in str(e):raise SystemExit('FAIL stock ABI: build_wiring refused %s with %r, not "%s"'%(why,str(e),want))
   refused+=1;continue
  raise SystemExit('FAIL stock ABI: build_wiring accepted %s'%why)
 return refused
def main():
 parser=argparse.ArgumentParser();parser.add_argument('--stock',type=Path,required=True);args=parser.parse_args()
 with zipfile.ZipFile(args.stock) as z:raw=z.read('nuttx_ap.bin')
 spec=json.loads((FW/'build-inputs.json').read_text());assert hashlib.sha256(raw).hexdigest()==spec['stockAP']
 ranges,original=expected(spec)
 # newOnly edits (the base-only rows, build.py check_new_only) follow the table's edits, in their newOnly order, each
 # with exactly its newOnly site, before and pad; the block's roles are the base's NEW_ONLY_EDITS in order, each edit's
 # kind is its row's (bw for an entry trampoline, bl for a call site) and its target the listed one
 by_role={e['role']:e for e in spec['edits']}
 if 'newOnly' in spec:
  listed=NEW_ONLY_EDITS.get(spec['stockBase'],{})
  assert [r['role'] for r in spec['newOnly']['edits']]==list(listed),'newOnly edits %s are not the reviewed %s of %s'%(
   [r['role'] for r in spec['newOnly']['edits']],list(listed),spec['stockBase'])
 for row in spec.get('newOnly',{}).get('edits',[]):
  e=by_role.get(row['role']);assert e is not None and all(e[k]==row[k] for k in ('offset','address','before','pad')),'newOnly edit '+row['role']
  want=('bw' if 'entry' in row else 'bl',NEW_ONLY_EDITS[spec['stockBase']][row['role']])
  assert (e['kind'],e['target'])==want,'newOnly edit %s: kind %s and target %s, not the reviewed %s and %s'%(row['role'],e['kind'],e['target'],*want)
  original=original+[e]
  if e['target']=='m8_rebuild_shim':
   assert row['context'][0].endswith(REBUILD_PROLOGUE),'m8_rebuild_shim: stock\'s rebuild no longer starts as its leave path undoes'
   shim=(FW/'trampolines.S').read_text().split('\nm8_rebuild_shim:\n');assert len(shim)==2 and shim[1].split('\n\n')[0].endswith(REBUILD_LEAVE),'m8_rebuild_shim: its leave path is not the reviewed one'
 # The table leaving the tree's base, when it is committed (1.0.6.11 to 1.0.7.22 while the tree is still on 1.0.6.11):
 # the tree holds none of the edits it retires, and holds the former newOnly edits it carries (NEW_ONLY_EDITS) as
 # ordinary edits, after the others in block order, each at exactly the table's old site, before and pad.
 leaving=[t for t in load(FW/'tools/rebase_apply.py','stock_abi_leaving').table_chain(FW) if t['from']==spec['stockBase']]
 retired,carried=set(),[]
 if leaving:
  t=leaving[0];assert t['format']=='turboio-rebase-2' and 'newOnly' not in spec,'newOnly rows in a tree whose base a committed table leaves'
  retired=set(t['provenance']['reviewed']['universe'].get('retireEdits',{}))
  known={e['role'] for e in original}|set(NEW_ONLY_EDITS.get(spec['stockBase'],()))
  assert retired<=known,'%s to %s retires edits the tree never had: %s'%(t['from'],t['to'],sorted(retired-known))
  rows={r['role']:r for r in t['edits']}
  for role in NEW_ONLY_EDITS.get(spec['stockBase'],()):
   if role in retired:continue
   e,r=by_role.get(role),rows.get(role)
   assert e is not None and r is not None and (e['offset'],e['address'],e['before'],e['pad'])==(r['oldOffset'],r['oldAddress'],r['oldBefore'],r['oldPad']),'carried newOnly edit '+role
   carried.append(e)
  original=[e for e in original if e['role'] not in retired]+carried
 for address,n,sha in ranges:assert hashlib.sha256(raw[address-0x10190000:address-0x10190000+n]).hexdigest()==sha,hex(address)
 assert len(spec['edits'])==spec['editCount'],'editCount %r, but %d edits'%(spec['editCount'],len(spec['edits']))
 first_difference(spec['edits'],original)
 assert [e for e in spec['edits'] if e['kind']=='raw']==[e for e in original if e['kind']=='raw']
 for e in original:at=int(e['offset'],16);assert raw[at:at+len(e['before'])//2].hex()==e['before'],'stock bytes at '+e['role']
 audited={e['role'] for e in json.loads((FW/'baseline/tmg3-build-inputs.json').read_text())['edits']}
 kept=sum(1 for e in original if e['role'] in audited)
 planted=module_symbol_plants(spec)
 source=(FW/'build.py').read_text()
 wired=build_wiring(source)
 wiring_refused=wiring_plants(source)
 print('PASS stock ABI (%s): %d exact ranges (%d reviewed changes on this base), synchronous raw listener route, %d unchanged patch sites/raw bytes and %d reviewed added sites'%(
  spec['stockBase'],len(ranges),sum(1 for k in REVIEWED_ABI_CHANGES if k[0]==spec['stockBase']),kept,len(original)-kept)+
  (' (%d of them newOnly)'%len(spec['newOnly']['edits']) if 'newOnly' in spec else '')+
  ('; the %s to %s table retires %d edits (%d of the 25 audited ones) and carries %d newOnly edit(s) as rows'%(
   leaving[0]['from'],leaving[0]['to'],len(retired),len(retired&audited),len(carried)) if leaving else '')+
  '; build.py takes each edit target and stock_ copy from one global function in the module .text (%d planted symbol tables refused), '
  'and build() encodes them from that table only, unchanged after it is made (%d functions[...] reads in its syntax tree; '
  '%d planted build.py edits refused)'%(planted,wired,wiring_refused))
if __name__=='__main__':main()
