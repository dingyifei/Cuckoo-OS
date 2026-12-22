#import "EntryButton.h"
#include <math.h>
NSUInteger TIOEntryHostIndex(const TIOEntryWindowInfo *windows,NSUInteger count){
    if(!windows)return NSNotFound;
    // A usable host window is shown, has an area, sits at the normal level and is not ours. The REC pill (level alert+100,
    // 64 x 18) fails on both counts even if it were key, so the button never lands in it.
    #define USABLE(w) (!(w).ours&&!(w).hidden&&fabs((w).level)<0.5&&isfinite((w).width)&&isfinite((w).height)&&(w).width>0&&(w).height>0)
    for(NSUInteger i=0;i<count;i++)if(windows[i].key&&USABLE(windows[i]))return i;
    NSUInteger best=NSNotFound;double area=0;
    for(NSUInteger i=0;i<count;i++)if(USABLE(windows[i])&&windows[i].width*windows[i].height>area){area=windows[i].width*windows[i].height;best=i;}
    #undef USABLE
    return best;
}
const char *TIOEntryState(TIOEntryInputs inputs){
    if(!inputs.hostFound)return "no-host";
    if(inputs.hubOpen)return "hub-open";
    if(inputs.alert)return "alert";
    return "shown";
}
TIOEntryRect TIOEntryFrame(double hostWidth,double safeTop,double hit){
    return (TIOEntryRect){hostWidth-70,safeTop+80,58,hit};
}
