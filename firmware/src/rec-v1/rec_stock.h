#ifndef TIO_REC_STOCK_H
#define TIO_REC_STOCK_H
/* Everything of stock the recorder list guard calls (1.0.7.22). Addresses are in link.ld with their rows in
 * build-inputs.json newOnly. */
/* VenusRecordDataManager's load of recordings_info.json (no argument): 1 when the list is loaded, or there is none, or it
 * is empty; 0 when it is refused (another version, a cut-off file, an entry it cannot read) or cannot be read. A refusal
 * leaves no state behind: the file is closed, the parse freed, the loaded flag still 0, so a second call loads anew. */
extern int stock_rec_load(void);
/* RecorderService's own store maker (its vtable slot after init's list load): 60 bytes, state "stopped", kept in the
 * service. A failed allocation leaves the service without a store, as stock's own init would. */
extern void stock_rec_store_new(void *service);
/* rename(from, to): 0, or -1 with errno set. An existing file at `to` is replaced (the VFS unlinks it first). */
extern int stock_rename(const char *from, const char *to);
extern int *tap_fs_errno(void);
extern void native_log(unsigned, unsigned, unsigned, unsigned, const char *, ...);
/* The list load's call in RecorderService::init comes here, with the service (trampolines.S rec_hook_load). Its answer
 * goes back to init in place of the loader's. */
int rec_load(void *service);
#endif
