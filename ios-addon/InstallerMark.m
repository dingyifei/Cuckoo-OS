#import "InstallerMark.h"
#import "FlashDump.h"

static const uint32_t RecordAt=0x180000,RecordBytes=512;   /* the smallest piece the region gives */
static uint32_t Word(const uint8_t *p){return (uint32_t)p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;}
/* The word at 4 names the copy. The word at 0 is ffffffff whenever the installer or the main firmware has written the record, and
 * TMG26 refuses every install while it is anything else. So with another value there the answer is neither A nor B. */
TIOInstallerCopy TIOInstallerCopyFromRecord(NSData *bytes){
 if(bytes.length!=RecordBytes)return TIOInstallerCopyNotRead;
 const uint8_t *p=bytes.bytes;uint32_t copy=Word(p+4);if(Word(p)!=0xffffffffu)return TIOInstallerCopyUnclear;
 return copy==0xffffffffu?TIOInstallerCopyA:copy==0x5a5a5a5au?TIOInstallerCopyB:TIOInstallerCopyUnclear;
}
BOOL TIOInstallerMarkRequest(NSData *carrier){
 uint8_t raw[32];TDDCommand q;
 if(![carrier isKindOfClass:NSData.class]||!tdd_uncarrier(carrier.bytes,carrier.length,raw,false)||!tdq_decode(raw,32,&q)||!q.sequence)return NO;
 if(q.op==TDD_OP_SEGMENT)return q.session&&q.region==TDD_REGION_NOR&&q.offset==RecordAt&&q.length==RecordBytes&&q.flags==TDD_F_CONFIRM;
 if(q.flags||q.offset||q.length)return NO;
 return q.op==TDD_OP_HELLO?!q.session&&!q.region:q.op==TDD_OP_REGION?q.session&&q.region<TDD_REGIONS:q.op==TDD_OP_CANCEL&&q.session&&!q.region;
}
@implementation TIOInstallerMark{TIOInstallerCopy _found;NSString *_peer,*_build;NSUInteger _change;}
- (instancetype)initWithSandbox:(NSURL *)sandbox{
 if((self=[super init])){
  __weak TIOInstallerMark *weak=self;_changes=^NSUInteger{return 0;};
  _reader=[[TIOFlashDump alloc]initWithSandbox:sandbox region:TDD_REGION_NOR offset:RecordAt length:RecordBytes taken:^(NSData *bytes){
   TIOInstallerMark *mark=weak;if(mark)mark->_found=TIOInstallerCopyFromRecord(bytes);
  }];
 }
 return self;
}
- (NSString *)buildNow{return self.reader.firmware()[@"build"];}
- (BOOL)read{
 if([self.reader refusal])return NO;
 _lapsed=NO;_found=TIOInstallerCopyNotRead;_peer=self.reader.peer();_build=[self buildNow];_change=self.changes();return [self.reader startWithPersonal:NO];
}
- (void)noteGlasses{   /* a build that is unknown for now is no change */
 NSString *build=[self buildNow];
 if(self.reader.installing())_found=TIOInstallerCopyNotRead;   /* the authorization used it up */
 else if(![self.reader.peer() isEqual:_peer]||self.changes()!=_change)[self lapse];
 else if(build&&![build isEqual:_build])_found=TIOInstallerCopyNotRead;
}
- (void)lapse{if(_found!=TIOInstallerCopyNotRead)_lapsed=YES;_found=TIOInstallerCopyNotRead;}
- (void)linkDown{[self lapse];[self.reader linkDown];}
- (void)lost:(NSString *)glasses{if([glasses isEqual:_peer])[self linkDown];}
- (TIOInstallerCopy)inUse{[self noteGlasses];return _found;}
@end
