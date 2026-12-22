// The floating Cuckoo button (EntryButton.h): its host window is never one of ours, and what hides it.
#import "EntryButton.h"
#include <assert.h>
#include <math.h>
#include <string.h>
int main(void){@autoreleasepool{
    TIOEntryWindowInfo host={NO,NO,NO,0,420,912},pill={YES,YES,NO,2000+100,64,18},entry={YES,NO,NO,1,58,44};
    // Case: the key window is ours (the REC pill at alert+100, 64 x 18): the host's own window is chosen.
    TIOEntryWindowInfo w1[]={host,pill,entry};assert(TIOEntryHostIndex(w1,3)==0);
    TIOEntryWindowInfo w1b[]={pill,entry,host};assert(TIOEntryHostIndex(w1b,3)==2);
    // The pill, even unmarked and key, is not at the normal level: never chosen. Alone, nothing is chosen.
    TIOEntryWindowInfo unmarked=pill;unmarked.ours=NO;
    TIOEntryWindowInfo w2[]={unmarked,host};assert(TIOEntryHostIndex(w2,2)==1);
    TIOEntryWindowInfo w3[]={pill,entry};assert(TIOEntryHostIndex(w3,2)==NSNotFound);assert(TIOEntryHostIndex(w2,1)==NSNotFound);
    // The key window is the host's: chosen over a larger one.
    TIOEntryWindowInfo keyHost=host;keyHost.key=YES;keyHost.width=300;TIOEntryWindowInfo w4[]={host,keyHost};assert(TIOEntryHostIndex(w4,2)==1);
    // Case: the host root was replaced by a new window (the old one hidden, no key window): the shown one with the largest area.
    TIOEntryWindowInfo old=host;old.hidden=YES;old.width=1000;TIOEntryWindowInfo small=host;small.width=100;
    TIOEntryWindowInfo w5[]={old,small,host,pill};assert(TIOEntryHostIndex(w5,4)==2);
    // No window, a zero-sized one, or NAN sizes: nothing.
    TIOEntryWindowInfo zero=host;zero.width=0;TIOEntryWindowInfo nan=host;nan.height=NAN;
    TIOEntryWindowInfo w6[]={zero,nan};assert(TIOEntryHostIndex(w6,2)==NSNotFound);assert(TIOEntryHostIndex(NULL,0)==NSNotFound);
    // Case: nothing presented vs presented (the host's UI may itself be presented): shown; an alert on top: hidden;
    // the hub open, also with an alert inside it; no host. Fields: hostFound, presented, alert, hubOpen.
    assert(!strcmp(TIOEntryState((TIOEntryInputs){YES,NO,NO,NO}),"shown"));
    assert(!strcmp(TIOEntryState((TIOEntryInputs){YES,YES,NO,NO}),"shown"));
    assert(!strcmp(TIOEntryState((TIOEntryInputs){YES,YES,YES,NO}),"alert"));
    assert(!strcmp(TIOEntryState((TIOEntryInputs){YES,YES,YES,YES}),"hub-open"));
    assert(!strcmp(TIOEntryState((TIOEntryInputs){YES,YES,NO,YES}),"hub-open"));
    assert(!strcmp(TIOEntryState((TIOEntryInputs){NO,YES,YES,NO}),"no-host"));
    TIOEntryRect r=TIOEntryFrame(420,59,44);assert(r.x==350&&r.y==139&&r.width==58&&r.height==44);
    NSLog(@"PASS: the floating button's host window is never ours (REC pill key); it hides only over an alert, with the hub open or without a host");
}return 0;}
