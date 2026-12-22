#import <Foundation/Foundation.h>
/* The name of the firmware that runs on the glasses, by the build code of their status reply (64 hex digits): "Cuckoo OS TMG27" for a
 * released build of ours and the build this app carries (FirmwarePins.h TIO_KNOWN_BUILDS), "Cuckoo OS, unknown build" for any other
 * code, "Not known" for nil, a wrong form and all zeros. The Strix OS version can't tell: our builds report RayNeo's own. Pass only the
 * code of the answer that counts now (TDPhoneRun.h currentBuild), never a stored one. For display only: nothing may be allowed or
 * refused by the name. */
NSString *TIOFirmwareShown(NSString *build);
/* The same with another table (build code to label), for tests and previews. */
NSString *TIOFirmwareShownIn(NSDictionary<NSString *,NSString *> *builds,NSString *build);
