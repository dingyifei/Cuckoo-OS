// C40: flash authorization asks whether the release was made for the running host (TIO_FW_HOSTS, from releases.json through the pins).
// The real gate, with test.py's host seams, on the full 1.0.21 host or (-DTFH_HOST_1037=1) the full 1.0.37 host.
// argv: <home root> allowed|refused <folder of package 0> [<folder of package 1>], one folder per package of the compiled pins.
// allowed: every package is authorized. refused: every package is refused with this check's own text, stage 0 and no transfer frame
// passes; whatever else is wrong is named first, with its own text, so the check only adds a refusal at the end.
#import "TMG4WizardHost.h"
#import "FullHostFixture.h"
#import "ExperimentalOTAFlash.h"
#import "ExperimentalOTA.h"
#import "ExperimentalOTAGuard.h"
#import "HostCompatibility.h"
#import "FirmwarePins.h"
#import "TIOLanguage.h"
#import <mach-o/loader.h>
static NSString *Home;static NSDictionary *Prefs,*Host;static const struct mach_header *Image;static BOOL Healthy=YES,Idle=YES;static id Foreign=@0;static unsigned Checks;
#define CHECK(c) do{Checks++;if(!(c)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#c);exit(1);}}while(0)
NSString *TMG4Home(void){return Home;} NSTimeInterval TMG4Now(void){return 100;} NSDictionary *TMG4HostInfo(void){return Host;} NSDictionary *TMG4Prefs(void){return Prefs;}
BOOL TDPPhonePauseForOTA(void){return Idle;} const struct mach_header *TMG4MainImage(void){return Image;}
NSDictionary *TIOExperimentalOTAFeedStatus(void){return @{@"bootstrapEligible":@YES,@"running":@YES,@"healthPassed":@(Healthy),@"foreignRequests":Foreign};}
static const struct mach_header *FakeImage(NSString *uuid){
    static struct {struct mach_header_64 h;struct uuid_command u;} f[2];static int n;int i=n++%2;
    f[i].h.magic=MH_MAGIC_64;f[i].h.filetype=MH_EXECUTE;f[i].h.ncmds=1;f[i].h.sizeofcmds=sizeof f[i].u;f[i].u.cmd=LC_UUID;f[i].u.cmdsize=sizeof f[i].u;
    [[[NSUUID alloc]initWithUUIDString:uuid] getUUIDBytes:f[i].u.uuid];return (const struct mach_header *)&f[i];
}
static void Var(NSMutableData *d,NSUInteger n){do{uint8_t b=n&127;n>>=7;if(n)b|=128;[d appendBytes:&b length:1];}while(n);}
static NSData *Frame(NSUInteger type,id json){NSMutableData *d=[NSMutableData new];Var(d,8);Var(d,1);Var(d,16);Var(d,type);if(json){NSData *j=[NSJSONSerialization dataWithJSONObject:json options:0 error:nil];Var(d,26);Var(d,j.length);[d appendData:j];}return d;}
static BOOL Send(NSUInteger type,id json){return !TIOOTAFlashBlockCall(@{@"method":@"rayneonet_sendMessage",@"arguments":@{@"businessId":@9,@"deviceId":@"fixture-peer",@"payload":Frame(type,json)}});}
static void Read(NSString *version){TIOOTAFlashObserveEvent(@{@"eventType":@"messageReceived",@"message":@{@"businessId":@9,@"deviceId":@"fixture-peer",@"payload":Frame(1,@{@"OsVersion":version,@"OtaValidationConfirmed":@YES})}});}
static int Stage(void){return [TIOOTAFlashStatus()[@"stage"] intValue];}
static NSString *Refusal(void){NSError *e=nil;CHECK(!TIOOTAFlashAuthorize(&e)&&e.localizedDescription.length&&Stage()==0);CHECK(!Send(4,@{@"Mode":@2})&&!Send(5,@{@"OtaVersion":TIO_FW_OTA_VERSION})&&Stage()==0);return e.localizedDescription;}
static NSString *Prefix(NSString *key){NSString *t=TIOText(key);NSRange r=[t rangeOfString:@"%"];return r.location==NSNotFound?t:[t substringToIndex:r.location];}

int main(int argc,char **argv){@autoreleasepool{
    CHECK(argc>=4&&(!strcmp(argv[2],"allowed")||!strcmp(argv[2],"refused")));BOOL allowed=!strcmp(argv[2],"allowed");
    CHECK(TIOOTAPackageCount()==(NSUInteger)argc-3);NSFileManager *fm=NSFileManager.defaultManager;
    Home=[@(argv[1]) stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *folder=[TIOOTAAppDownloadFolder().path stringByAppendingPathComponent:TIO_FW_OTA_FOLDER];CHECK([folder hasPrefix:Home]);
    CHECK([fm createDirectoryAtPath:folder.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil]);
    NSDictionary *off=@{@"fixture_ota_firmware_auto_update":@NO};Host=TFHFullInfo();Image=FakeImage(TFH_UUID);Prefs=off;TIOOTARecordTransportHookReady();
    CHECK(TIOOTAFullHost()&&TIOOTAFlashProtected()&&TFH_HOST_MATCHES(Host)&&[TIOOTAReleaseHostName(Host) isEqual:@"" TFH_D "-full"]);
    CHECK([TIOOTAReleaseHosts() containsObject:@"" TFH_D "-full"]==allowed);
    // This test asks only about the host. Stock 1.0.7.22 also needs the answer that installer copy A is in use (TMG4WizardTests.m tries the real gate without it), so it is given here.
    TIOOTAFlashSetInstallerCheck(^NSString *(NSString *device){(void)device;return nil;});
    for(NSString *language in @[@"en",@"zh"])for(NSUInteger i=0;i<TIOOTAPackageCount();i++){
        TIOSetUILanguageOverride(language);NSError *e=nil;CHECK(TIOOTASelectPackage(i,&e));NSDictionary *package=TIOOTASelectedPackage();
        [fm removeItemAtPath:folder error:nil];CHECK([fm copyItemAtPath:@(argv[3+i]) toPath:folder error:nil]);
        Read([package[@"acceptOsVersions"] lastObject]);
        if(allowed){e=nil;CHECK(TIOOTAFlashAuthorize(&e)&&!e&&Stage()==1&&[TIOOTAFlashStatus()[@"package"] isEqual:package[@"name"]]);CHECK(TIOOTAFlashCancel()&&Stage()==0);continue;}
        NSString *own=TIOText(@"ota.authorize.release");CHECK(own.length>20&&![own isEqual:@"ota.authorize.release"]);CHECK([Refusal() isEqual:own]);
        // Everything wrong before it keeps its own text.
        Image=FakeImage(@"00000000-0000-0000-0000-000000000001");CHECK([Refusal() isEqual:TIOText(@"ota.authorize.host")]);Image=FakeImage(TFH_UUID);
        Healthy=NO;CHECK([Refusal() isEqual:TIOText(@"未确认本机下载来源与健康检查，未授权。")]);Healthy=YES;
        Idle=NO;CHECK(![Refusal() isEqual:own]);Idle=YES;
        Prefs=@{@"fixture_ota_firmware_auto_update":@YES};CHECK([Refusal() isEqual:TIOText(@"请先在官方眼镜软件版本页关闭自动更新；未读到明确关闭状态，不授予试刷权限。")]);Prefs=off;
        Read(@"Strix OS 1.0.4.12");CHECK([Refusal() hasPrefix:Prefix(@"ota.version.recheck")]);Read([package[@"acceptOsVersions"] lastObject]);
        NSString *member=[folder stringByAppendingPathComponent:@"smf.json"],*kept=[Home stringByAppendingPathComponent:@"kept"];CHECK([fm moveItemAtPath:member toPath:kept error:nil]);CHECK([Refusal() hasPrefix:@"smf.json"]);CHECK([fm moveItemAtPath:kept toPath:member error:nil]);
        Foreign=@1;CHECK([Refusal() hasPrefix:Prefix(@"ota.stop.request")]);Foreign=@0;CHECK([Refusal() isEqual:own]);
    }
    [fm removeItemAtPath:Home error:nil];
    printf("PASS release host: release %s, hosts [%s], on the full " TFH_NAME " host: %s, %lu package(s) (%u checks)\n",TIOOTARelease().UTF8String,[TIOOTAReleaseHosts() componentsJoinedByString:@" "].UTF8String,argv[2],(unsigned long)TIOOTAPackageCount(),Checks);
}return 0;}
