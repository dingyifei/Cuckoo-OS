// The version policy of the phone release, written out by hand from releases.json (not from FirmwarePins.h),
// so a wrong generated value fails the tests that use it.
#import <Foundation/Foundation.h>
// C39, the only release (TMG26 on stock 1.0.6.11, for the 1.0.21 full host): flashes glasses that report 1.0.5.12
// (TMG11) or 1.0.6.11. Its releases.json entry must say the same, or these tests fail.
#if TFH_HOST_1037
// The 1.0.37 host's firmware: stock 1.0.7.22 alone (the test-only pins of tests/stock1722_pins.py; no such release exists yet).
static inline NSArray *TRPAccepted(void){return @[@"Strix OS 1.0.6.11",@"Strix OS 1.0.7.22"];}
static NSString *const TRPTarget=@"Strix OS 1.0.7.22";
static NSString *const TRPFolder=@"Strix_OS_1.0.7.22";
#else
static inline NSArray *TRPAccepted(void){return @[@"Strix OS 1.0.5.12",@"Strix OS 1.0.6.11"];}
static NSString *const TRPTarget=@"Strix OS 1.0.6.11";
static NSString *const TRPFolder=@"Strix_OS_1.0.6.11";
#endif
// Every glasses version any release names, plus near misses: each one not in TRPAccepted() must be refused.
static inline NSArray *TRPKnown(void){return @[@"Strix OS 1.0.3.15",@"Strix OS 1.0.4.12",@"Strix OS 1.0.5.5",@"Strix OS 1.0.5.12",@"Strix OS 1.0.5.6",@"Strix OS 1.0.5.120",@"1.0.5.12",@"Strix OS 1.0.5.12 ",@"Strix OS 1.0.6.11",@"Strix OS 1.0.6.1",@"1.0.6.11",@"Strix OS 1.0.7.22",@"Strix OS 1.0.7.2",@"1.0.7.22"];}
