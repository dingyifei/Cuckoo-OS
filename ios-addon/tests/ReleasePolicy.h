// The version policy of the phone release, written out by hand from releases.json (not from FirmwarePins.h),
// so a wrong generated value fails the tests that use it.
#import <Foundation/Foundation.h>
// C39 (TMG26 on stock 1.0.6.11, for the 1.0.21 full host): flashes glasses that report 1.0.5.12
// (TMG11) or 1.0.6.11. Its releases.json entry must say the same, or these tests fail.
// TRPTmg: the package under test is a TMG build. Only a stock package of a newer version asks for the installer reading,
// and only a stock package can "already run" on the glasses.
#if TRP_C41_TMG27
// C41's first package on the 1.0.37 host: TMG27, for glasses on stock 1.0.7.22 only (test.py's tmg4-wizard-1037-tmg27 run,
// with the tree's own C41 pins). It calls itself 1.0.7.22, the version the glasses already report.
static inline NSArray *TRPAccepted(void){return @[@"Strix OS 1.0.7.22"];}
static NSString *const TRPTarget=@"Strix OS 1.0.7.22";
static NSString *const TRPFolder=@"Strix_OS_1.0.7.22";
static const BOOL TRPTmg=YES;
#elif TFH_HOST_1037
// The 1.0.37 host's firmware: stock 1.0.7.22 alone, the release C40 (or the same pins from tests/stock1722_pins.py).
static inline NSArray *TRPAccepted(void){return @[@"Strix OS 1.0.6.11"];}
static NSString *const TRPTarget=@"Strix OS 1.0.7.22";
static NSString *const TRPFolder=@"Strix_OS_1.0.7.22";
static const BOOL TRPTmg=NO;
#else
static inline NSArray *TRPAccepted(void){return @[@"Strix OS 1.0.5.12",@"Strix OS 1.0.6.11"];}
static NSString *const TRPTarget=@"Strix OS 1.0.6.11";
static NSString *const TRPFolder=@"Strix_OS_1.0.6.11";
static const BOOL TRPTmg=YES;
#endif
// The installer reading is asked for exactly when a stock package of 1.0.7.22 is under test.
static inline BOOL TRPAsked(void){return [TRPTarget isEqual:@"Strix OS 1.0.7.22"]&&!TRPTmg;}
// Every glasses version any release names, plus near misses: each one not in TRPAccepted() must be refused.
static inline NSArray *TRPKnown(void){return @[@"Strix OS 1.0.3.15",@"Strix OS 1.0.4.12",@"Strix OS 1.0.5.5",@"Strix OS 1.0.5.12",@"Strix OS 1.0.5.6",@"Strix OS 1.0.5.120",@"1.0.5.12",@"Strix OS 1.0.5.12 ",@"Strix OS 1.0.6.11",@"Strix OS 1.0.6.1",@"1.0.6.11",@"Strix OS 1.0.7.22",@"Strix OS 1.0.7.2",@"1.0.7.22"];}
