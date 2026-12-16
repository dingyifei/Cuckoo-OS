/* Fixed private A/B paths, cap+1 reads and checked durability; no repair read. */
static const char *const tt_paths[]={TT_FILE_0,TT_FILE_1};
static int tt_path_read(const char *path,uint8_t *p,size_t cap){
 void *f=tap_fs_fopen(path,"rb");if(!f)return *tap_fs_errno()==2?0:-1;
 size_t used=0;bool ok=true;while(used<cap){size_t n=tap_fs_fread(p+used,1,cap-used,f);if(n>cap-used||tap_fs_ferror(f)){ok=false;break;}used+=n;if(tap_fs_feof(f))break;if(!n){ok=false;break;}}
 if(tap_fs_fclose(f))ok=false;return ok?(int)used:-1;
}
#ifdef TT_TUNER_TILE
/* The order of a build without the tuner (version 3, six tiles) is taken over: a bank that has no version-4 file yet reads its
 * version-3 file, with the ids from My Apps on one higher (order and hide mask) and the tuner behind the others. The first
 * store writes the other bank as version 4 with the next generation, so the newest of the two is right throughout. Nothing
 * is written to a version-3 file. A damaged or unreadable one counts as none. */
static const char *const tt_v3_paths[]={TT_V3_FILE_0,TT_V3_FILE_1};
enum {TT_TUNER_ID=4};
static int tt_v3_read(unsigned bank,uint8_t *p,size_t cap){
 if(tt_path_read(tt_v3_paths[bank],p,cap)!=32||memcmp(p,"TTC1",4)||p[4]!=3||p[5]!=TT_ITEMS-1||u32(p+28)!=tt_crc(p,28))return 0;
 const unsigned hide=p[6]|(unsigned)p[7]<<8,low=(1u<<TT_TUNER_ID)-1u;TTConfig c={.hide=(uint16_t)((hide&low)|(hide&~low)<<1)};
 for(unsigned i=0;i<TT_ITEMS-1;i++)c.order[i]=(uint8_t)(p[12+i]+(p[12+i]>=TT_TUNER_ID));
 c.order[TT_ITEMS-1]=TT_TUNER_ID;tt_file_encode(p,&c,u32(p+8));return 32;
}
#endif
static int tt_file_read(void *ctx,unsigned bank,uint8_t *p,size_t cap){
 (void)ctx;if(bank>1||cap!=33)return -1;int n=tt_path_read(tt_paths[bank],p,cap);
#ifdef TT_TUNER_TILE
 if(!n)n=tt_v3_read(bank,p,cap);
#endif
 return n;
}
static bool tt_file_write(void *ctx,unsigned bank,const uint8_t *p,size_t n){
 (void)ctx;if(bank>1||n!=32)return false;void *f=tap_fs_fopen(tt_paths[bank],"wb");if(!f)return false;
 size_t used=0;bool ok=true;while(used<n){size_t k=tap_fs_fwrite(p+used,1,n-used,f);if(!k||k>n-used||tap_fs_ferror(f)){ok=false;break;}used+=k;}
 if(ok&&tap_fs_fflush(f))ok=false;if(ok){int fd=tap_fs_fileno(f);if(fd<0||tap_fs_fsync(fd))ok=false;}if(tap_fs_fclose(f))ok=false;return ok;
}
static const TTIO tt_io={NULL,tt_file_read,tt_file_write};
