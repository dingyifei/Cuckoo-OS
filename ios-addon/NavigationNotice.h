// The navigation service's change notice, as code that cannot link the service reads it: HomeTabBridge.m is built in
// every configuration, NavigationService.m only with TIO_MAPKIT_ENABLED. NavigationService.m posts it under this name
// (TIONavigationServiceDidChangeNotification) with this userInfo; HomeTabLayout.m reads it, and MusicPlayer.m the first key.
#define TIONavigationNoticeName @"TIONavigationServiceDidChange"
#define TIONavigationNoticeRunning @"running"          // NSNumber BOOL: a trip runs
#define TIONavigationNoticeMinutesLeft @"minutesLeft"  // NSNumber: whole minutes left (1 or more), -1 when not known or arrived
#define TIONavigationNoticeArrived @"arrived"          // NSNumber BOOL: the trip has arrived; it ends about 3 s later
