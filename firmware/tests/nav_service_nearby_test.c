/* The map without a route in the production navigation service: the question the tile sends, the answer, two minutes, and that only the wearer opens
 * the page again. The harness is nav_service_test.c's own (its main is left out), so a change there is tested here too. Run by
 * nav_service_host_test.py. */
#define main nav_service_test_main
#include "nav_service_test.c"
#undef main
static Reply say(unsigned op,uint32_t sid,uint32_t seq,unsigned nearby,unsigned answer){
 uint8_t b[512];TNScene s=scene(80);if(nearby){s=(TNScene){.nearby=1,.distance_m=80,.remaining_s=0x1010,.remaining_m=answer};strcpy(s.turn,"Cameron Rd");}
 size_t n=tn_encode(b,sizeof b,(enum TNOp)op,sid,seq,&s);assert(n);now_ms+=150;TIONativeMessage m={.id=TN_MESSAGE_ID,.data=b,.bytes=(uint32_t)n};
 unsigned before=replies;tn_message_dispatch(&m);assert(replies==before+1&&last.sid==sid&&last.seq==seq);return last;
}
static uint32_t seq_at;
static void seconds(unsigned n){for(unsigned i=0;i<n;i++){if(i%10==0)assert(say(TN_UPDATE,ctl()->runtime.sid,seq_at++,1,0).result==TN_OK&&last.active);run_check();}}
static void press(void){event_key=TIO_STOCK_KEY_CONFIRM;back_key();event_key=TIO_STOCK_KEY_BACK;}
static bool page_up(void){Control *c=ctl();return c->runtime.active&&!c->runtime.hidden&&c->view&&c->view->open&&held_token;}
static bool page_kept(void){Control *c=ctl();return c->runtime.active&&c->runtime.hidden&&c->stash&&!held_token&&!c->view;}
static void view(uint32_t sid){reset();assert(say(TN_START,sid,1,1,0).result==TN_OK&&last.awake&&page_up());seq_at=2;}
int main(void){
 /* 1. The tile with nothing running: the waiting page asks once, and once more for a press. Its minute runs out: the panel goes dark and nothing is
  * asked again, so nothing lights it later. A press after that asks again. */
 {reset();assert(tn_slot_open(slot)&&!replies);now_ms+=100;run_tick();assert(replies==1&&last.result==TN_OK&&!last.sid&&!last.seq&&!last.active&&last.awake);
  for(unsigned i=0;i<40;i++){now_ms+=1000;run_tick();}assert(replies==1);press();run_tick();run_tick();assert(replies==2&&!last.sid);
  for(unsigned i=0;i<200;i++){now_ms+=1000;run_tick();}assert(replies==2&&sleeps&&!held_token);press();run_tick();assert(replies==3);
  /* The answer turns the waiting page into the map; no page is made or left. */
  unsigned made=roots_created;assert(say(TN_START,900,1,1,1).result==TN_OK&&last.awake&&page_up()&&roots_created==made&&!ctl()->waiting);finish();}
 /* The waiting page says what is missing after five seconds, also without a phone; the map takes its place as before. */
 for(unsigned with=0;with<2;with++){reset();linked=with;assert(tn_slot_open(slot));now_ms+=4900;run_tick();TNView *v=ctl()->view;assert(!*v->frames[v->active].visual.wide);
  render_idle=false;now_ms+=200;run_tick();assert(!*v->frames[v->active].visual.wide);render_idle=true;run_tick();
  const TNVisual *p=&v->frames[v->active].visual;assert(!strcmp(p->wide,"Open RayNeo AI on the phone")&&!strcmp(p->road,"No position")&&p->nearby&&!p->distance[0]);
  if(with){assert(say(TN_START,920,1,1,1).result==TN_OK&&page_up());p=&v->frames[v->active].visual;assert(!*p->wide&&!strcmp(p->turn,"Cameron Rd"));}finish();}
 /* 2. No phone: no question. A route kept in the background: its page, no question. */
 {reset();linked=false;assert(tn_slot_open(slot));for(unsigned i=0;i<8;i++){now_ms+=1000;run_tick();}assert(!replies);finish();}
 {reset();start_visible(901);keep_by_back();unsigned n=replies;assert(tn_slot_open(slot));for(unsigned i=0;i<4;i++)run_check();assert(replies==n&&page_up());finish();}
 /* 3. The wearer closed the waiting page before the answer came: it opens nothing. The button on the phone does. */
 {reset();assert(tn_slot_open(slot));now_ms+=100;run_tick();back_key();run_tick();assert(!ctl()->view&&!held_token);unsigned made=roots_created;
  assert(say(TN_START,902,1,1,1).result==TN_UI_FAILED&&!ctl()->runtime.active&&!held_token&&roots_created==made);
  assert(say(TN_START,903,1,1,0).result==TN_OK&&page_up());finish();}
 /* 4. Two minutes without a press, with the phone's updates coming in all the time, and the page closes; a press starts them again. The session and the
  * map stay, the phone sees the page is gone, and it doesn't come back for half an hour. The tile brings it back, with no question. */
 {view(904);seconds(110);assert(page_up());press();seconds(110);assert(page_up());seconds(12);assert(page_kept()&&!last.awake);
  unsigned h=holds,n=replies;uint32_t s=seq_at;seconds(1800);assert(page_kept()&&holds==h&&replies-n==seq_at-s);
  assert(tn_slot_open(slot)&&page_up()&&holds==h+1);seconds(115);assert(page_up());seconds(8);assert(page_kept());finish();}
 /* 5. However it went away, only the tile opens it: the Back key, going home (the launcher shows its board, then the menu hides), another app, and then
  * the launcher with nothing in the way. */
 for(unsigned way=0;way<4;way++){view(905+way);unsigned h=holds;
  if(way==0)back_key();else if(way==1){put_word(vm+TIO_STOCK_MANAGER_STATE,0);tn_slot_hidden(slot);}else if(way==2){top=apps[1];run_check();}else tn_slot_hidden(slot);
  run_tick();assert(page_kept());seconds(30);top=apps[1];seconds(20);top=LAUNCHER;seconds(60);assert(page_kept()&&holds==h&&roots_created==1);
  assert(tn_slot_open(slot)&&page_up());finish();}
 /* 6. The kept session ends under stock Navigation and with the phone's link, as a kept route does. */
 {view(910);back_key();run_tick();top=NAVIGATION;run_check();assert(!ctl()->runtime.active&&!ctl()->stash&&events_42(1)==1);finish();}
 {view(911);back_key();run_tick();linked=false;run_check();assert(!ctl()->runtime.active&&!ctl()->stash);finish();}
 /* 7. A route takes the open page over in the same session: the same page, no two minutes any more, and the menu sees a trip. */
 {view(912);seconds(60);Control *c=ctl();TNView *page=c->view;TSLive l;memset(&l,0,sizeof l);tn_slot_live(slot,&l);assert(!l.nav_active);
  for(unsigned i=0;i<300;i++){if(i%10==0)assert(say(TN_UPDATE,912,seq_at++,0,0).result==TN_OK&&last.awake);run_check();}
  assert(page_up()&&c->view==page&&roots_created==1);tn_slot_live(slot,&l);assert(l.nav_active&&l.nav_remaining_m==1200);finish();}
 /* 7b. The link was gone for three seconds and the phone's session with it: the page says its data is old. A press asks for the map from the same page, at once
  * or, pressed before the link is back, when it is; a busy renderer takes a tick more. The answer fills it. Without a press nothing is asked. */
 for(unsigned way=0;way<3;way++){view(940+2*way);seconds(20);replies=0;linked=false;for(unsigned i=0;i<3;i++)run_check();Control *c=ctl();TNView *page=c->view;assert(c->runtime.stale&&page_up());
  if(way==1)press();else{linked=true;for(unsigned i=0;i<10;i++)run_check();assert(!replies&&c->runtime.active);if(way==2)render_idle=true;press();if(way==2)render_idle=false;}
  if(way==1){for(unsigned i=0;i<3;i++)run_check();assert(!replies&&c->runtime.active);linked=true;}
  if(way==2){run_tick();assert(!replies&&c->runtime.active);render_idle=true;}
  run_tick();assert(replies==1&&!last.sid&&!last.seq&&c->waiting&&!c->runtime.active&&held_token&&c->view==page&&page->open&&!page->map_state.valid);
  assert(!strstr(page->trip_text[page->trip_bank],"stale"));run_check();assert(replies==1);
  assert(say(TN_START,941+2*way,1,1,1).result==TN_OK&&last.awake&&page_up()&&c->view==page&&roots_created==1);
  seq_at=2;seconds(20);press();run_tick();assert(page_up()&&c->runtime.sid==941+2*way&&!c->waiting);finish();}
 /* The phone fell silent with the link up, and the tile brought the old map back: the same press. */
 {view(950);seconds(20);replies=0;back_key();run_tick();for(unsigned i=0;i<12;i++)run_check();assert(tn_slot_open(slot));for(unsigned i=0;i<25;i++)run_check();assert(ctl()->runtime.stale&&!replies);press();run_tick();assert(replies==1&&ctl()->waiting);finish();}
 /* A route's page doesn't do this. */
 {reset();start_visible(960);linked=false;run_check();linked=true;unsigned n=replies;press();for(unsigned i=0;i<4;i++)run_check();assert(replies==n&&ctl()->runtime.active&&!ctl()->waiting);finish();}
#ifdef DND_UP_H
 /* 8. Where a route's page comes back by itself (nr(1) to nr(1c), whose harness has these switches): this one doesn't, after the assistant, a fold, Do Not
  * Disturb or the PIN lock, on a lit panel or a dark one. */
 {view(930);talking=true;run_check();run_tick();assert(page_kept());unsigned h=holds;seconds(5);talking=false;seconds(60);assert(page_kept()&&holds==h);
  is_folded=dark=true;seconds(5);is_folded=false;seconds(20);dark=false;seconds(60);assert(page_kept()&&holds==h);
  dnd(true);seconds(10);dnd(false);seconds(60);pin=true;seconds(10);pin=false;seconds(60);assert(page_kept()&&holds==h&&roots_created==1);
  assert(tn_slot_open(slot)&&page_up());talking=true;run_check();run_tick();talking=false;seconds(60);assert(page_kept()&&holds==h+1);finish();tio_focus_manager=NULL;}
#endif
 printf("PASS nav_service nearby: one question per press, a late answer opens nothing, two minutes, only the tile brings the page back, a route takes it over\n");
 return 0;
}
