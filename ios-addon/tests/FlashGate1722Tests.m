// Glasses that run stock 1.0.7.22, through the real gate (ExperimentalOTAFlash.m, adapted by test.py like tmg4-wizard-1037) and the page's model
// on the full 1.0.37 host, with a package table of its own over the files of stock 1.0.7.22: stock, and the same files as a TMG build, both for
// 1.0.6.11 and 1.0.7.22. The rule: the version read on this connection takes the place of the installer reading; a TMG build never goes
// onto 1.0.6.11. argv: <stock 1.0.7.22 dir> <home root>. No device I/O.
#import "TMG4WizardHost.h"
#import "FullHostFixture.h"
#import "ExperimentalOTAFlash.h"
#import "ExperimentalOTA.h"
#import "ExperimentalOTAGuard.h"
#import "FirmwarePins.h"
#import "InstallerMark.h"
#import "OTAWizardModel.h"
#import "TIOLanguage.h"
#import <mach-o/loader.h>
#import <objc/runtime.h>
#include <assert.h>
static NSString *Home;static NSTimeInterval Clock=100;static void (^AtNow)(void);   // runs once, at the gate's next look at the clock: between its checks and its lock
static NSDictionary *Prefs,*Host;static const struct mach_header *Image;
NSString *TMG4Home(void){return Home;}
NSTimeInterval TMG4Now(void){void (^b)(void)=AtNow;AtNow=nil;if(b)b();return Clock;}
NSDictionary *TMG4HostInfo(void){return Host;}
NSDictionary *TMG4Prefs(void){return Prefs;}
BOOL TDPPhonePauseForOTA(void){return YES;}
const struct mach_header *TMG4MainImage(void){return Image;}
static NSUInteger FeedLooks;static void (^AtStops)(void);   // runs once, at the second look at the feed: Authorize has noted the version and the connection by then
NSDictionary *TIOExperimentalOTAFeedStatus(void){if(AtStops&&++FeedLooks==2){void (^b)(void)=AtStops;AtStops=nil;b();}return @{@"bootstrapEligible":@YES,@"running":@YES,@"healthPassed":@YES,@"foreignRequests":@0};}
// Runs once, when the gate has just authorized and TIOOTAFlashAuthorize hasn't yet looked again at what that rests on: no seam is there, so the
// gate's own method is wrapped.
static void (^AfterFiles)(void);
static void WrapPrepare(void){
    SEL prepare=@selector(prepareDirectory:package:device:uptime:error:);Method m=class_getInstanceMethod(TIOOTAFlashGate.class,prepare);assert(m);
    typedef BOOL (*Prepare)(id,SEL,NSURL *,NSUInteger,NSString *,NSTimeInterval,NSError **);Prepare real=(Prepare)method_getImplementation(m);
    method_setImplementation(m,imp_implementationWithBlock(^BOOL(id gate,NSURL *dir,NSUInteger index,NSString *device,NSTimeInterval now,NSError **error){
        BOOL ok=real(gate,prepare,dir,index,device,now,error);void (^b)(void)=AfterFiles;AfterFiles=nil;if(b){assert(ok);b();}return ok;}));
}
static NSString *const Old=@"Strix OS 1.0.6.11",*const New=@"Strix OS 1.0.7.22",*const Peer=@"fixture-peer";
NSArray *TMG4TestPackages(NSArray *real){
    assert(real.count==1&&[real[0][@"kind"] isEqual:@"STOCK"]&&[real[0][@"otaVersion"] isEqual:New]);
    NSMutableDictionary *stock=[real[0] mutableCopy];stock[@"acceptOsVersions"]=@[Old,New];stock[@"acceptVersionsText"]=@"1.0.6.11 or 1.0.7.22";
    NSMutableDictionary *tmg=[stock mutableCopy];tmg[@"kind"]=@"TMG";tmg[@"name"]=@"TMG27-TEST";return @[stock,tmg];
}
static const struct mach_header *FakeImage(NSString *uuid){
    struct {struct mach_header_64 h;struct uuid_command u;} *f=calloc(1,sizeof *f);assert(f);f->h.magic=MH_MAGIC_64;f->h.filetype=MH_EXECUTE;f->h.ncmds=1;f->h.sizeofcmds=sizeof(struct uuid_command);
    f->u.cmd=LC_UUID;f->u.cmdsize=sizeof(struct uuid_command);[[[NSUUID alloc]initWithUUIDString:uuid] getUUIDBytes:f->u.uuid];return (const struct mach_header *)f;
}
static void Var(NSMutableData *d,NSUInteger n){do{uint8_t b=n&127;n>>=7;if(n)b|=128;[d appendBytes:&b length:1];}while(n);}
static NSData *Frame(NSUInteger type,id json){NSMutableData *d=[NSMutableData new];Var(d,8);Var(d,1);Var(d,16);Var(d,type);NSData *j=[NSJSONSerialization dataWithJSONObject:json options:0 error:nil];Var(d,26);Var(d,j.length);[d appendData:j];return d;}
static void Reply(NSString *version,BOOL confirmed,NSString *peer){TIOOTAFlashObserveEvent(@{@"eventType":@"messageReceived",@"message":@{@"businessId":@9,@"deviceId":peer,@"payload":Frame(1,@{@"OsVersion":version,@"OtaValidationConfirmed":@(confirmed)})}});}
static void Word(NSString *word){TIOOTAFlashObserveLink(@{@"eventType":@"bleStateChanged",@"newState":word,@"device":@{@"id":Peer,@"isConnected":@YES}});}
static void Version(NSString *version){Word(@"authSuccess");Reply(version,YES,Peer);}   // Bluetooth LE is up and the glasses said it
static void Drop(void){Word(@"interrupt");}
static BOOL Start(void){return !TIOOTAFlashBlockCall(@{@"method":@"rayneonet_sendMessage",@"arguments":@{@"businessId":@9,@"deviceId":Peer,@"payload":Frame(4,@{@"Mode":@2})}});}
static NSInteger Stage(void){return [TIOOTAFlashStatus()[@"stage"] integerValue];}
static BOOL Read(void){return [TIOOTAFlashStatus()[@"recentTargetVersionRead"] boolValue];}
static NSDictionary *Page(void){return TIOOTAWizardSnapshot(@{@"installer":@{@"stand":@(TIOInstallerStandNotRead)},@"flash":TIOOTAFlashStatus(),@"feed":TIOExperimentalOTAFeedStatus(),@"guard":TIOOTAGuardStatus(),@"prefs":Prefs,@"packageOK":@YES,@"directoryOK":@YES});}
// "Turn off Auto Update" on the wizard's page: with one account's switch it is off afterwards, in the form it had. With two accounts, or a value
// it doesn't know, nothing is guessed and nothing changes. The preferences are a file in this run's own folder: a process's standard ones go by
// its name and are the user's, so two runs at the same time would change each other's.
static void AutoUpdateOff(void){
    NSUserDefaults *d=[[NSUserDefaults alloc]initWithSuiteName:[Home stringByAppendingPathComponent:@"preferences"]];Method m=class_getClassMethod(NSUserDefaults.class,@selector(standardUserDefaults));
    IMP real=method_setImplementation(m,imp_implementationWithBlock(^id(__unused id c){return d;}));NSString *one=@"one_ota_firmware_auto_update",*two=@"two_ota_firmware_auto_update";
    void (^clear)(void)=^{[d removeObjectForKey:one];[d removeObjectForKey:two];};clear();assert(!TIOOTAFlashDisableAutoUpdate());
    for(id on in @[@YES,@"true"]){[d setObject:on forKey:one];assert(TIOOTAFlashDisableAutoUpdate()&&[[d objectForKey:one] isEqual:[on isEqual:@YES]?@NO:@"false"]&&TIOOTAAutoUpdateDisabled(d.dictionaryRepresentation));}
    [d setObject:@1.5 forKey:one];assert(!TIOOTAFlashDisableAutoUpdate()&&[[d objectForKey:one] isEqual:@1.5]);
    [d setObject:@YES forKey:one];[d setObject:@YES forKey:two];assert(!TIOOTAFlashDisableAutoUpdate()&&[[d objectForKey:one] isEqual:@YES]&&[[d objectForKey:two] isEqual:@YES]);clear();method_setImplementation(m,real);
}
static NSUInteger Asked,Dropped;   // installer questions so far; authorizations ended by the connection so far
static BOOL Authorize(NSString **why){NSError *e=nil;BOOL ok=TIOOTAFlashAuthorize(&e);assert(ok==!e);if(why)*why=e.localizedDescription;return ok;}
// Nothing is authorized, the reason is this one, on the page too, and no start goes out.
static void Ended(NSString *key){
    NSString *text=TIOText(key);assert(text.length&&![text isEqual:key]);NSDictionary *s=TIOOTAFlashStatus();assert([s[@"stage"] integerValue]==0&&[s[@"revoked"] isEqual:text]);
    NSDictionary *p=Page();BOOL stays=[key isEqual:@"ota.installer.droppedAgain"];
    assert([p[@"suggestedStep"] integerValue]==3&&[p[@"installText"] isEqual:[p[@"canAuthorize"] boolValue]&&!stays?TIOText(@"ota.install.again"):text]);
    assert(!Start()&&Stage()==0&&[TIOOTAFlashStatus()[@"revoked"] isEqual:text]);
}
static void EndedByDrop(void){Ended(Dropped++?@"ota.installer.droppedAgain":@"ota.version.dropped");assert(!Read()&&![Page()[@"canAuthorize"] boolValue]);}
int main(int argc,char **argv){@autoreleasepool{
    assert(argc==3);TIOSetUILanguageOverride(@"en");NSFileManager *fm=NSFileManager.defaultManager;
    Home=[@(argv[2]) stringByAppendingPathComponent:NSUUID.UUID.UUIDString];NSString *dir=[Home stringByAppendingPathComponent:[@"Library/Application Support/ota/" stringByAppendingString:TIO_FW_OTA_FOLDER]];
    assert([fm createDirectoryAtPath:dir.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil]&&[fm copyItemAtPath:@(argv[1]) toPath:dir error:nil]);
    Host=TFHFullInfo();Image=FakeImage(TFH_UUID);Prefs=@{@"fixture_ota_firmware_auto_update":@NO};WrapPrepare();TIOOTARecordTransportHookReady();assert(TIOOTAFullHost()&&TIOOTAFlashProtected()&&TIOOTAPackageCount()==2);AutoUpdateOff();
    TIOOTAFlashSetInstallerCheck(^NSString *(NSString *d){assert([d isEqual:Peer]);Asked++;return nil;});   // copy A, whenever it is asked
    for(NSUInteger i=0;i<2;i++){
        NSDictionary *package=TIOOTAPackageAt(i);BOOL tmg=[package[@"kind"] isEqual:@"TMG"];NSString *recheck=[NSString stringWithFormat:TIOText(@"ota.version.recheck"),package[@"acceptVersionsText"]],*why=nil;
        assert(TIOOTASelectPackage(i,nil));NSUInteger asked=Asked;
        // 1. The version counts only on the connection on which it was read.
        Version(New);assert(Read()&&[Page()[@"canAuthorize"] boolValue]&&![Page()[@"installerNeeded"] boolValue]);
        Drop();assert(!Read()&&![Page()[@"canAuthorize"] boolValue]&&!Authorize(&why)&&[why isEqual:recheck]&&Stage()==0&&!Start());
        // 2. Read again: authorized without the installer question. The same reply again changes nothing.
        Version(New);assert(Authorize(NULL)&&Asked==asked&&Stage()==1);Version(New);assert(Stage()==1);
        // 3. A drop before the start, and one while the files are read.
        Drop();EndedByDrop();assert(!Authorize(&why)&&[why isEqual:recheck]);Version(New);assert([Page()[@"canAuthorize"] boolValue]);
        AtNow=^{Drop();};assert(!Authorize(&why)&&!AtNow&&[why isEqual:TIOOTAFlashStatus()[@"revoked"]]);EndedByDrop();
        // 4. The glasses say something else: another version, an update that isn't confirmed, other glasses, a version nobody lists.
        NSArray *others=@[^{Version(Old);},^{Reply(New,NO,Peer);},^{Reply(New,YES,@"other-peer");},^{Version(@"Strix OS 1.0.3.15");}];
        for(dispatch_block_t other in others){
            Version(New);assert(Authorize(NULL)&&Stage()==1);other();Ended(@"ota.version.changed");
            Version(New);AtNow=other;assert(!Authorize(&why)&&!AtNow&&[why isEqual:TIOText(@"ota.version.changed")]);Ended(@"ota.version.changed");
            Version(New);FeedLooks=0;AtStops=other;assert(!Authorize(&why)&&!AtStops&&[why isEqual:TIOText(@"ota.version.changed")]);Ended(@"ota.version.changed");   // a moment earlier
        }
        // A start in the moment between the files and Authorize's second look: the drop or the other reply came before the authorization stood, so
        // only the start's own look at it can refuse. It does, and ends the authorization with the reason.
        if(!i)for(dispatch_block_t other in @[others[0],^{Drop();}]){
            __block BOOL went=NO;Version(New);AtNow=other;AfterFiles=^{assert(Stage()==1);went=Start();};
            assert(!Authorize(&why)&&!AtNow&&!AfterFiles&&!went&&Stage()==0);if(other==others[0])Ended(@"ota.version.changed");else EndedByDrop();
        }
        // 5. A start that was checked before the authorization, or under an earlier one, doesn't go out under this one.
        Version(New);assert(Stage()==0);AtNow=^{assert(Authorize(NULL)&&Stage()==1);};assert(!Start()&&!AtNow&&Stage()==1);
        AtNow=^{assert(TIOOTAFlashCancel()&&Authorize(NULL)&&Stage()==1);};assert(!Start()&&!AtNow&&Stage()==1);
        // The same when the authorization is replaced while that start's own checks run.
        if(!i){FeedLooks=1;AtStops=^{assert(TIOOTAFlashCancel()&&Authorize(NULL)&&Stage()==1);};assert(!Start()&&!AtStops&&Stage()==1);}assert(TIOOTAFlashCancel()&&Asked==asked);
        // 6. Glasses on 1.0.6.11: stock asks the installer question, a TMG build on 1.0.7.22 is refused without it, also with copy A.
        Version(Old);assert([TIOOTAFlashStatus()[@"installerCheck"] boolValue]==!tmg&&Read()==!tmg&&Authorize(&why)==!tmg&&Asked==asked+!tmg);
        if(tmg)assert([why isEqual:recheck]&&Stage()==0&&!Start());else assert(Stage()==1&&TIOOTAFlashCancel());
    }
    // 7. Over MFi alone, while RayNeo AI still tries Bluetooth LE: the page says to wait, the button stays, and an authorization that a try ends
    // doesn't count as a dropped connection. An MFi event that names the state does the same as a word; one of other glasses says nothing.
    NSString *waits=TIOText(@"ota.install.waits"),*again=TIOText(@"ota.install.again");assert(TIOOTASelectPackage(0,nil)&&Dropped>1);
    for(int i=0;i<3;i++){
        Word(@"connecting");Reply(New,YES,Peer);assert([Page()[@"canAuthorize"] boolValue]&&[Page()[@"installText"] isEqual:waits]);
        assert(Authorize(NULL)&&Stage()==1&&[Page()[@"installText"] isEqual:@""]);Word(@"connected");
        NSDictionary *s=TIOOTAFlashStatus(),*p=Page();assert([s[@"stage"] integerValue]==0&&[s[@"revoked"] isEqual:TIOText(@"ota.version.dropped")]&&[p[@"installText"] isEqual:s[@"revoked"]]&&!Start());
        Reply(New,YES,Peer);assert([Page()[@"installText"] isEqual:waits]);Word(@"authSuccess");assert([Page()[@"installText"] isEqual:again]);
    }
    for(NSString *state in @[@"connecting",@"authSuccess"]){TIOOTAFlashObserveLink(@{@"eventType":@"mfiStateChanged",@"newState":@"connected",@"device":@{@"id":Peer,@"isConnected":@YES,@"bleState":state}});assert([Page()[@"installText"] isEqual:[state isEqual:@"connecting"]?waits:again]);}
    TIOOTAFlashObserveLink(@{@"eventType":@"mfiStateChanged",@"newState":@"connected",@"device":@{@"id":@"other-peer",@"isConnected":@YES,@"bleState":@"connecting"}});assert([Page()[@"installText"] isEqual:again]);
    // A real loss counts, also for an authorization given that early: once Bluetooth LE has come up, and when MFi goes too.
    Word(@"connected");Reply(New,YES,Peer);assert(Authorize(NULL));Word(@"authSuccess");assert(Stage()==1);Drop();EndedByDrop();
    Word(@"connecting");Reply(New,YES,Peer);assert(Authorize(NULL)&&Stage()==1);
    TIOOTAFlashObserveLink(@{@"eventType":@"mfiStateChanged",@"newState":@"disconnected",@"device":@{@"id":Peer,@"isConnected":@NO,@"bleState":@"connecting"}});EndedByDrop();
    // Bluetooth LE comes up while Authorize still checks: the authorization isn't an early one any more, so the next drop counts.
    Word(@"connecting");Reply(New,YES,Peer);FeedLooks=0;AtStops=^{Word(@"authSuccess");};assert(Authorize(NULL)&&!AtStops&&Stage()==1);Drop();EndedByDrop();
    // An event about Bluetooth LE without a word is not "up": the word from before it doesn't stand.
    Version(New);assert(TIOOTAFlashCancel()&&[Page()[@"installText"] isEqual:@""]);
    TIOOTAFlashObserveLink(@{@"eventType":@"bleStateChanged",@"device":@{@"id":Peer,@"isConnected":@YES}});Reply(New,YES,Peer);assert([Page()[@"installText"] isEqual:waits]);
    // 8. Once the transfer runs, neither the connection nor a reply breaks it off.
    Version(New);assert(Authorize(NULL)&&Start()&&Stage()==2);Drop();Version(Old);Clock+=2000;assert(Stage()==2&&[TIOOTAFlashStatus()[@"revoked"] isEqual:@""]);
    [fm removeItemAtPath:Home error:nil];printf("PASS flash gate 1.0.7.22: stock and a TMG build on the version read on this connection; drops, other replies and early starts refused; deviceIO=false\n");
}return 0;}
