/* Test the observer without invoking an updater, timer, lock or filesystem. */
#include <assert.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include "../../src/recovery-v1/observe.h"

static REObservation block;
static int tid=81,reads;
static unsigned seen,forwarded;
static unsigned now;
static bool present;
static const char plain[]="event",dispatch[]="message %lu module %d";
static char last[192];
int td_gettid(void){return tid;}
uint32_t stream_tick(void){return now;}
const REObservation *lock_recovery_head(void){return present?&block:NULL;}
uint32_t re_idle_read(void){reads++;return 0x50454e44u;}
void native_log(unsigned a,unsigned b,unsigned c,unsigned d,const char *fmt,...){
    va_list ap;va_start(ap,fmt);
    if(fmt==plain||fmt==dispatch){
        assert(a==11&&b==12&&c==13&&d==14);forwarded++;
        if(fmt==dispatch){
            assert(va_arg(ap,unsigned long)==7);
            assert(va_arg(ap,int)==(forwarded==3?8:10));
        }
    }else{
        vsnprintf(last,sizeof last,fmt,ap);
        assert(strstr(last,"[BRobs]"));seen++;
    }
    va_end(ap);
}
int main(void){
    re_init_log(11,12,13,14,plain);
    assert(forwarded==1&&seen==1&&strstr(last,"init")&&strstr(last,"head=not-seen"));
    re_observe_boot(&block);present=true;now=250;
    re_observe_tick(&block,true);assert(strstr(last,"timer")&&strstr(last,"tid=81"));
    unsigned n=seen;re_observe_tick(&block,true);assert(n==seen);
    re_confirm_log(11,12,13,14,plain);
    assert(forwarded==2&&strstr(last,"confirm")&&strstr(last,"boot=81"));
    n=seen;re_dispatch_log(11,12,13,14,dispatch,7,8);assert(seen==n&&forwarded==3);
    re_dispatch_log(11,12,13,14,dispatch,7,10);
    assert(forwarded==4&&strstr(last,"dispatch")&&strstr(last,"head=seen"));
    assert(re_observe_idle()==0x50454e44u&&reads==1&&strstr(last,"idle"));
    present=false;tid=92;now=300;re_dispatch_log(11,12,13,14,dispatch,7,10);
    assert(strstr(last,"tid=92")&&strstr(last,"head=not-seen")&&forwarded==5);
    tid=81;now=500;re_observe_tick(&block,false);assert(strstr(last,"head=not-seen"));
    now=750;re_observe_tick(&block,true);assert(strstr(last,"head=seen"));
    re_observe_tick(NULL,true);re_observe_boot(NULL);
    puts("PASS observation: missing state, task identity, displaced anchor, stock arguments and result");
}
