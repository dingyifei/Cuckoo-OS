"""The backup status word is read only by construction (backup_probe.c and its glue in diagnostics_service.c).

  python3 -I firmware/tests/backup_readonly_test.py

backup_probe.c calls no function outside its own file except through the TDBackupIO table (stat, read, volume, clock) and
memset/memcpy/memcmp. The glue in diagnostics_service.c between its two markers calls only stat, fopen with "rb", fread,
ferror, feof, fclose, statfs and errno, plus the heap scratch and the clock; it names no write, remove, rename, mkdir, sync
or mount. Each rule is also mutated once and must then fail. Nothing here touches a device or writes a file."""
import re,sys
from pathlib import Path
SRC=Path(__file__).resolve().parents[1]/'src'/'diagnostics-v1'
PROBE_CALLS={'memset','memcpy','memcmp','sizeof','if','for','while','switch','return','same','hex','ws','string','number','literal','value','object','array',
             'unsure','bad','elapsed','kib','parse','member','begin','timed','head_checked','td_backup_window','td_backup_kept','td_backup_step','td_backup_probe','_Static_assert'}
GLUE_CALLS={'stock_stat','tap_fs_errno','tap_fs_fopen','tap_fs_fread','tap_fs_ferror','tap_fs_feof','tap_fs_fclose','tap_fs_statfs','td_nand_metrics','stream_tick',
            'stream_memalign','stream_free','td_backup_kept','td_backup_step','br_light_pass','br_light_state','memcpy','memset','sizeof','if','while','return'}
FORBIDDEN=re.compile(r'fwrite|unlink|remove|rename|mkdir|fsync|fflush|mount|truncate|"w|"a|"r\+')
def calls(text):
    text=re.sub(r'/\*.*?\*/','',text,flags=re.S);text=re.sub(r'"(?:\\.|[^"\\])*"','""',text)
    return set(re.findall(r'\b([A-Za-z_]\w*)\s*\(',text))
def glue(service):
    m=re.search(r'/\* ---- the backup status word.*?(?=static void enrich)',service,re.S)
    if not m:raise SystemExit('backup glue markers not found in diagnostics_service.c')
    return m.group(0)
def check(probe,service):
    fails=[]
    io_calls={'stat','read','volume','clock','known'}   # only as io->NAME(
    extra=calls(probe)-PROBE_CALLS-io_calls
    if extra:fails.append('backup_probe.c calls '+', '.join(sorted(extra)))
    if re.search(r'(?<!io->)\b(stat|read|volume|clock|known)\s*\(',re.sub(r'/\*.*?\*/','',probe,flags=re.S).replace('int (*stat)','').replace('int (*read)','').replace('bool (*volume)','').replace('uint32_t (*clock)','')):
        fails.append('backup_probe.c calls stat/read/volume/clock other than through io->')
    g=glue(service);extra=calls(g)-GLUE_CALLS-{'bk_stat','bk_read','bk_volume','bk_clock','backup_word'}
    if extra:fails.append('backup glue calls '+', '.join(sorted(extra)))
    nocomment=lambda t:re.sub(r'/\*.*?\*/','',t,flags=re.S)
    if FORBIDDEN.search(nocomment(g)) or FORBIDDEN.search(nocomment(probe)):fails.append('a write, remove, rename, mkdir, sync or mount name, or a write mode')
    if g.count('tap_fs_fopen(')!=1 or 'tap_fs_fopen(path,"rb")' not in g:fails.append('fopen is not exactly one read-only open')
    return fails
def main():
    probe=(SRC/'backup_probe.c').read_text();service=(SRC/'diagnostics_service.c').read_text()
    fails=check(probe,service)
    if fails:print('FAIL backup read-only: '+'; '.join(fails));sys.exit(1)
    mutations=[('a direct known in the probe',probe.replace('io->known(io->ctx,NULL','known(io->ctx,NULL'),service),
               ('fopen "wb"',probe,service.replace('tap_fs_fopen(path,"rb")','tap_fs_fopen(path,"wb")')),
               ('a remove call',probe,service.replace('static uint32_t bk_clock','static void bk_x(void){remove("x");}\nstatic uint32_t bk_clock')),
               ('a direct stat in the probe',probe.replace('int r=io->stat(io->ctx,path,&bytes);','int r=stock_stat(path,&bytes);'),service),
               ('an fwrite in the probe',probe.replace('memset(out,0,sizeof *out);\n if(!io','fwrite(0,0,0,0);memset(out,0,sizeof *out);\n if(!io'),service)]
    for name,p,s in mutations:
        if p==probe and s==service:print('FAIL backup read-only: mutation did not apply: '+name);sys.exit(1)
        if not check(p,s):print('FAIL backup read-only: mutation not refused: '+name);sys.exit(1)
    print('PASS backup read-only: the probe reaches files only through its io table; the glue opens "rb" once and calls no writer (%d mutations refused)'%len(mutations))
if __name__=='__main__':main()
