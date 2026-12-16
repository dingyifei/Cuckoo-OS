#include "near_roads.h"
#include <math.h>
#include <string.h>
#define NR_TOUCH 2.5      /* lines this near meet: tile coordinates are whole units of about half a metre, simplified */
#define NR_PROBE 10.0     /* an arm's bearing is read this far out, past the jog of a joint */
#define NR_STUB 3.0       /* shorter leftovers are no arm; more than NR_TOUCH */
#define NR_SAME_ARM 25.0  /* arms closer than this are one road drawn twice, or a fork too narrow to tell */
#define NR_ARMS 12u
static const double kPi=3.14159265358979323846;
static double turned(double d){d=fmod(d,360);return d<0?d+360:d;}
static double turn(double from,double to){double d=fmod(to-from,360);if(d>180)d-=360;if(d<=-180)d+=360;return d;}
static double axis_gap(double a,double b){double d=fabs(turn(a,b));return d>90?180-d:d;}
static double apart(NRPoint a,NRPoint b){return hypot(a.x-b.x,a.y-b.y);}
static double bearing(NRPoint a,NRPoint b){return turned(atan2(b.x-a.x,b.y-a.y)*180/kPi);}
static NRPoint at(const NRMap *m,const NRRoad *r,uint32_t i){return m->points[r->first+i];}
static NRPoint toward(NRPoint a,NRPoint b,double t){return (NRPoint){a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t};}
static int grade(const NRRoad *r){return r->layer?r->layer:r->flags&NR_BRIDGE?1:r->flags&NR_TUNNEL?-1:0;}
static bool usable(const NRRoad *r){return !(r->flags&(NR_BARRED|NR_NAME_ONLY));}
/* The foot of p on a..b: its place 0..1, and the distance. */
static double foot(NRPoint p,NRPoint a,NRPoint b,double *t){
 double dx=b.x-a.x,dy=b.y-a.y,den=dx*dx+dy*dy,u=den>0?((p.x-a.x)*dx+(p.y-a.y)*dy)/den:0;
 *t=u<0?0:u>1?1:u;return apart(p,toward(a,b,*t));
}
bool nr_map_ok(const NRMap *m){
 if(!m||(m->road_count&&!m->roads)||(m->point_count&&!m->points)||!(m->edge>=0))return false;
 for(uint32_t i=0;i<m->road_count;i++){const NRRoad *r=&m->roads[i];if(r->count<2||r->count>m->point_count||r->first>m->point_count-r->count)return false;}
 for(uint32_t i=0;i<m->point_count;i++)if(!(fabs(m->points[i].x)<=1e5&&fabs(m->points[i].y)<=1e5))return false;
 return true;
}
/* One segment on along a line; a closed line (a roundabout) goes round. False at its end. */
static bool onward(const NRMap *m,const NRRoad *r,uint32_t *seg,int dir){
 bool closed=r->count>3&&apart(at(m,r,0),at(m,r,r->count-1))<0.5;
 if(dir>0){if(*seg+2<r->count)++*seg;else if(closed)*seg=0;else return false;}
 else{if(*seg)--*seg;else if(closed)*seg=r->count-2;else return false;}
 return true;
}
/* Walks up to `want` metres from p on segment seg; returns how far the line went and where that is. */
static double probe(const NRMap *m,const NRRoad *r,uint32_t seg,NRPoint p,int dir,double want,NRPoint *out){
 double gone=0;
 for(uint32_t n=0;n<=r->count;n++){
  NRPoint next=at(m,r,dir>0?seg+1:seg);double d=apart(p,next);
  if(gone+d>=want){*out=d>0?toward(p,next,(want-gone)/d):next;return want;}
  gone+=d;p=next;if(!onward(m,r,&seg,dir))break;
 }
 *out=p;return gone;
}
static bool at_end(const NRMap *m,const NRRoad *r,NRPoint p){return apart(p,at(m,r,0))<=NR_TOUCH||apart(p,at(m,r,r->count-1))<=NR_TOUCH;}
/* A road's name, or that of the name line lying along it. */
uint32_t nr_name_at(const NRMap *m,uint32_t road,NRPoint p,double along){
 if(m->roads[road].name)return m->roads[road].name;
 uint32_t name=0;double best=8;
 for(uint32_t i=0;i<m->road_count;i++){const NRRoad *r=&m->roads[i];if(!(r->flags&NR_NAME_ONLY)||!r->name)continue;
  for(uint32_t j=0;j+1<r->count;j++){double t,d=foot(p,at(m,r,j),at(m,r,j+1),&t);if(d<best&&axis_gap(bearing(at(m,r,j),at(m,r,j+1)),along)<=20){best=d;name=r->name;}}
 }
 return name;
}
typedef struct {uint32_t road,seg;int dir;NRPoint start;double bearing;} Arm;
/* Every way that leaves x, except the one the wearer came in on: their own line backwards (`dir` is their way along it),
 * which need not be opposite to the way on, since a street may bend right here. */
static unsigned arms_at(const NRMap *m,NRPoint x,uint32_t own,int own_dir,double way,Arm out[NR_ARMS]){
 const NRRoad *mine=&m->roads[own];unsigned n=0;bool own_end=at_end(m,mine,x);double came_from=turned(way+180);
 for(uint32_t k=0;k<=m->road_count;k++){   /* the wearer's own line first, so that its arm stands for a copy of it */
  uint32_t i=k?k-1:own;if(k&&i==own)continue;const NRRoad *r=&m->roads[i];
  if(!usable(r)||(i!=own&&(r->flags&NR_MINOR)&&!(mine->flags&NR_MINOR)))continue;
  double best=NR_TOUCH,place=0;uint32_t seg=0;bool near=false;
  for(uint32_t j=0;j+1<r->count;j++){double t,d=foot(x,at(m,r,j),at(m,r,j+1),&t);if(d<=best){if(d<best||!near){best=d;seg=j;place=t;}near=true;}}
  if(!near||(i!=own&&grade(r)!=grade(mine)&&!own_end&&!at_end(m,r,x)))continue;
  NRPoint start=toward(at(m,r,seg),at(m,r,seg+1),place);
  for(int side=0;side<2;side++){   /* the wearer's own line: first the way back */
   int dir=side?own_dir:-own_dir;NRPoint far;if(probe(m,r,seg,start,dir,NR_PROBE,&far)<NR_STUB)continue;
   double b=bearing(start,far);if(!k&&!side){came_from=b;continue;}if(fabs(turn(b,came_from))<NR_SAME_ARM)continue;
   bool known=false;for(unsigned a=0;a<n;a++)if(fabs(turn(out[a].bearing,b))<NR_SAME_ARM)known=true;
   if(!known&&n<NR_ARMS)out[n++]=(Arm){i,seg,dir,start,b};
  }
 }
 return n;
}
/* The next place on a..b, beyond `from` metres, where another line crosses or ends. */
static bool contact(const NRMap *m,uint32_t own,NRPoint a,NRPoint b,double len,double from,double *where){
 double best=len+1;bool minor=m->roads[own].flags&NR_MINOR;
 double x0=fmin(a.x,b.x)-NR_TOUCH,x1=fmax(a.x,b.x)+NR_TOUCH,y0=fmin(a.y,b.y)-NR_TOUCH,y1=fmax(a.y,b.y)+NR_TOUCH,dx=b.x-a.x,dy=b.y-a.y;
 for(uint32_t i=0;i<m->road_count;i++){const NRRoad *r=&m->roads[i];if(i==own||!usable(r)||((r->flags&NR_MINOR)&&!minor))continue;
  for(uint32_t j=0;j+1<r->count;j++){NRPoint c=at(m,r,j),d=at(m,r,j+1);
   if(fmax(c.x,d.x)<x0||fmin(c.x,d.x)>x1||fmax(c.y,d.y)<y0||fmin(c.y,d.y)>y1)continue;
   double ex=d.x-c.x,ey=d.y-c.y,den=dx*ey-dy*ex;
   if(fabs(den)>1e-9){double t=((c.x-a.x)*ey-(c.y-a.y)*ex)/den,u=((c.x-a.x)*dy-(c.y-a.y)*dx)/den;
    if(t>=0&&t<=1&&u>=0&&u<=1&&t*len>from&&t*len<best)best=t*len;}
   for(int e=0;e<2;e++){if(e?j+2!=r->count:j!=0)continue;double t,gap=foot(e?d:c,a,b,&t);if(gap<=NR_TOUCH&&t*len>from&&t*len<best)best=t*len;}
  }
 }
 *where=best;return best<=len;
}
/* Where the wearer's street goes on: the same line, the same name, else the straightest way; -1 when it ends. */
static int straight_on(const NRMap *m,const Arm *arms,unsigned n,uint32_t own,uint32_t street,double way){
 int best=-1;double least=45;
 for(unsigned i=0;i<n;i++)if(arms[i].road==own)return (int)i;
 for(unsigned i=0;i<n;i++){double t=fabs(turn(way,arms[i].bearing));if(street&&t<=60&&nr_name_at(m,arms[i].road,arms[i].start,arms[i].bearing)==street)return (int)i;if(t<=least){least=t;best=(int)i;}}
 return best;
}
/* Records x when it is an intersection. `go` receives the arm the street goes on by, or -1. */
static bool junction(const NRMap *m,NRView *v,NRPoint x,uint32_t own,uint32_t street,double way,double metres,const Arm *arms,unsigned n,int *go){
 *go=n==1?0:straight_on(m,arms,n,own,street,way);if(n<2)return false;
 NRJunction q={.at=x,.metres=metres,.ends=*go<0};bool counts=!(m->roads[own].flags&NR_MINOR);unsigned cls=256;
 for(unsigned i=0;i<n;i++){
  q.arms|=(uint16_t)(1u<<((unsigned)((turned(arms[i].bearing-way)+11.25)/22.5)&15u));if((int)i==*go)continue;
  const NRRoad *r=&m->roads[arms[i].road];uint32_t name=nr_name_at(m,arms[i].road,arms[i].start,arms[i].bearing);
  if(!(r->flags&NR_MINOR)||name)counts=true;
  if(!name||name==street||name==q.cross)continue;
  if(!q.cross||r->cls<cls){q.cross_other=q.cross;q.cross=name;cls=r->cls;}else if(!q.cross_other)q.cross_other=name;
 }
 if(!counts||v->count>=NR_JUNCTIONS)return false;
 v->next[v->count++]=q;return true;
}
static void add(NRView *v,NRPoint p){if(v->path_count<NR_PATH&&(!v->path_count||apart(v->path[v->path_count-1],p)>0.5))v->path[v->path_count++]=p;}
/* Along the street from where the wearer is. */
static void ahead(const NRMap *m,NRView *v,uint32_t road,uint32_t seg,int dir,NRPoint p,uint32_t street){
 double gone=0,last=-1e9,joined=-1e9;Arm arms[NR_ARMS];add(v,p);v->end_metres=-1;
 for(unsigned step=0;step<4096&&gone<NR_AHEAD_M&&v->count<NR_JUNCTIONS;step++){
  const NRRoad *r=&m->roads[road];NRPoint b=at(m,r,dir>0?seg+1:seg);double len=apart(p,b),way=len>0.01?bearing(p,b):v->way,from=-1,s;int go;
  for(unsigned n=0;n<64&&len>0.01&&v->count<NR_JUNCTIONS&&contact(m,road,p,b,len,from,&s);n++){
   from=s+0.01;if(gone+s<last+2*NR_STUB||gone+s<joined+NR_STUB||gone+s>NR_AHEAD_M)continue;
   NRPoint x=toward(p,b,s/len);unsigned k=arms_at(m,x,road,dir,way,arms);
   if(junction(m,v,x,road,street,way,gone+s,arms,k,&go))last=gone+s;
  }
  gone+=len;v->way=way;p=b;if(gone<=NR_AHEAD_M)add(v,p);
  if(onward(m,r,&seg,dir))continue;
  /* The line ends: another piece, an intersection, or the end of the street. */
  unsigned k=arms_at(m,p,road,dir,way,arms);
  if(!k){if(!v->count&&gone<=NR_AHEAD_M&&fabs(p.x)<m->edge-NR_PROBE&&fabs(p.y)<m->edge-NR_PROBE)v->end_metres=gone;break;}
  bool again=gone<last+2*NR_STUB;
  if(again||v->count>=NR_JUNCTIONS||gone>NR_AHEAD_M)go=k==1?0:straight_on(m,arms,k,road,street,way);
  else if(junction(m,v,p,road,street,way,gone,arms,k,&go))last=gone;
  if(go<0){if(v->count&&gone<last+2*NR_STUB)v->next[v->count-1].ends=true;break;}
  road=arms[go].road;seg=arms[go].seg;dir=arms[go].dir;p=arms[go].start;joined=gone;
  uint32_t name=nr_name_at(m,road,p,arms[go].bearing);if(name)street=name;
 }
}
/* The ways of both halves. The two ends of one side street lie a little apart: neighbours count as one way. */
static uint16_t both(uint16_t a,uint16_t b){
 for(unsigned i=0;i<16;i++)if((b>>i&1)&&!(a&(1u<<i|1u<<((i+1)&15)|1u<<((i+15)&15))))a|=(uint16_t)(1u<<i);
 return a;
}
/* The other half of a divided street: the same name, alongside, 5 to 35 m away. Side streets on that side end there, so
 * what it meets belongs to the street too. The same place met by both halves is one intersection with the ways of both. */
static void other_half(const NRMap *m,NRView *v,double way){
 uint32_t road=0,seg=0;NRPoint on={0,0};double best=35,axis=0;if(!v->street)return;
 for(uint32_t i=0;i<m->road_count;i++){const NRRoad *r=&m->roads[i];if(i==v->road||!usable(r)||(r->flags&NR_MINOR))continue;
  for(uint32_t j=0;j+1<r->count;j++){NRPoint a=at(m,r,j),b=at(m,r,j+1);double t,d=foot(v->on,a,b,&t),g=bearing(a,b);NRPoint p=toward(a,b,t);
   if(d<5||d>=best||axis_gap(g,way)>20||axis_gap(bearing(v->on,p),way)<60||nr_name_at(m,i,p,g)!=v->street)continue;best=d;road=i;seg=j;on=p;axis=g;}
 }
 if(best>=35)return;
 NRView far;memset(&far,0,sizeof far);far.way=way;far.street=v->street;ahead(m,&far,road,seg,fabs(turn(axis,way))<90?1:-1,on,v->street);
 uint16_t inward=turn(way,bearing(v->on,on))>0?0xfe00:0x00fe; /* from the far half back to the wearer's: a link between the two, no way on */
 for(unsigned i=0;i<far.count;i++){NRJunction q=far.next[i];unsigned k=0;bool known=false;q.arms&=(uint16_t)~inward;
  for(;k<v->count;k++){NRJunction *o=&v->next[k];double d=fabs(o->metres-q.metres);
   if((q.cross&&(q.cross==o->cross||q.cross==o->cross_other)&&d<45)||d<12){o->arms=both(o->arms,q.arms);if(!o->cross)o->cross=q.cross;else if(!o->cross_other&&q.cross!=o->cross)o->cross_other=q.cross;known=true;break;}}
  if(known||!(q.arms&(q.arms-1)))continue;   /* one way left: only the link */
  q.ends=false;for(k=0;k<v->count&&v->next[k].metres<q.metres;k++){}
  if(k>=NR_JUNCTIONS||(k&&v->next[k-1].ends))continue; /* not past the end of the wearer's own half */
  for(unsigned n=v->count<NR_JUNCTIONS?v->count:NR_JUNCTIONS-1;n>k;n--)v->next[n]=v->next[n-1];
  v->next[k]=q;if(v->count<NR_JUNCTIONS)v->count++;
 }
}
typedef struct {bool found;double cost,d,axis;uint32_t road,seg;NRPoint on;} Match;
bool nr_look(const NRMap *m,NRTrack *k,const NRFix *f,NRView *v){
 if(!v)return false;memset(v,0,sizeof *v);v->way=-1;v->end_metres=-1;
 if(!k||!f||!nr_map_ok(m)||!isfinite(f->at.x)||!isfinite(f->at.y)||!isfinite(f->accuracy)||!isfinite(f->heading))return false;
 bool any=false;for(uint32_t i=0;i<m->road_count;i++)if(usable(&m->roads[i]))any=true;
 if(!any){v->state=NR_NO_ROADS;return true;}
 if(f->accuracy<0||f->accuracy>50){v->state=NR_WEAK;return true;} /* what is remembered stays: one bad fix under a bridge is no new street */
 double reach=fmin(45,fmax(20,10+1.5*f->accuracy)),sigma=fmax(8,0.7*f->accuracy),heading=f->heading<0?-1:turned(f->heading);
 /* Pavements are often drawn as lines of their own beside the street: the street wins unless it is some 18 m farther. */
 Match best={0},same={0};
 for(uint32_t i=0;i<m->road_count;i++){const NRRoad *r=&m->roads[i];if(!usable(r))continue;
  for(uint32_t j=0;j+1<r->count;j++){
   NRPoint a=at(m,r,j),b=at(m,r,j+1);double t,d=foot(f->at,a,b,&t);if(d>reach||apart(a,b)<0.01)continue;
   Match c={true,(d/sigma)*(d/sigma)+(r->flags&NR_MINOR?5:0),d,bearing(a,b),i,j,toward(a,b,t)};
   if(heading>=0){double g=axis_gap(c.axis,heading)/35;c.cost+=fmin(4,g*g);}
   if(!best.found||c.cost<best.cost)best=c;
   if(!k->valid)continue;
   double gap=apart(k->on,c.on),side=gap*fabs(sin((bearing(k->on,c.on)-k->axis)*kPi/180));
   bool kept=(gap<25&&side<6&&axis_gap(c.axis,k->axis)<20)||(r->name&&r->name==k->name&&axis_gap(c.axis,k->axis)<30);
   if(kept&&(!same.found||c.cost<same.cost))same=c;
  }
 }
 if(!best.found){k->valid=false;k->strikes=0;v->state=NR_OFF_ROAD;return true;}
 /* A parallel street or a corner cut by a noisy fix must win three times, or by far. */
 bool stay=false;
 if(same.found){
  if(same.cost<=best.cost+0.5){stay=true;k->strikes=0;}
  else if(same.cost-best.cost<=6&&++k->strikes<3)stay=true;
 }
 Match c=stay?same:best;bool kept=stay;if(!stay)k->strikes=0;
 double way=-1;
 if(heading>=0){double g=fabs(turn(c.axis,heading));if(g<=60)way=c.axis;else if(g>=120)way=turned(c.axis+180);}
 if(way<0&&kept&&k->way>=0)way=fabs(turn(c.axis,k->way))<90?c.axis:turned(c.axis+180);
 if(!kept||way<0||k->way<0||fabs(turn(k->way,way))>120)k->coming=k->passed=false;
 v->road=c.road;v->street=nr_name_at(m,c.road,c.on,c.axis);v->on=c.on;v->offset=c.d;v->way=way;
 k->valid=true;k->on=c.on;k->axis=c.axis;k->way=way;k->name=v->street;
 if(way<0){v->state=NR_ON_ROAD;return true;}
 ahead(m,v,c.road,c.seg,fabs(turn(c.axis,way))<90?1:-1,c.on,v->street);v->way=way;other_half(m,v,way);
 /* Both halves of a divided street are one intersection: once its first half is behind, the second is not "next". */
 if(v->count&&k->coming&&apart(k->coming_at,v->next[0].at)>10&&apart(c.on,k->coming_at)<30){k->passed=true;k->passed_at=k->coming_at;k->passed_cross=k->coming_cross;}
 while(v->count&&k->passed&&k->passed_cross&&v->next[0].cross==k->passed_cross&&apart(v->next[0].at,k->passed_at)<45){
  for(unsigned i=1;i<v->count;i++)v->next[i-1]=v->next[i];v->count--;memset(&v->next[v->count],0,sizeof v->next[0]);}
 k->coming=v->count>0;if(v->count){k->coming_at=v->next[0].at;k->coming_cross=v->next[0].cross;}
 v->state=v->count?NR_AHEAD:v->end_metres>=0?NR_DEAD_END:NR_CLEAR;return true;
}
void nr_shift(NRTrack *k,double dx,double dy){
 if(!k)return;k->on.x-=dx;k->on.y-=dy;k->coming_at.x-=dx;k->coming_at.y-=dy;k->passed_at.x-=dx;k->passed_at.y-=dy;
}
double nr_heading(NRHeading *h,double now,double speed,double course,double course_error,double compass,double compass_error){
 if(!h)return -1;
 bool moving=speed>=0.7&&course>=0&&course<=360&&course_error>=0&&course_error<=35;
 bool held=compass>=0&&compass<=360&&compass_error>=0&&compass_error<=25;
 if(moving||held){
  double seen=turned(moving?course:compass),gap=h->source==NR_HEAD_NONE?180:fabs(turn(h->degrees,seen));
  /* A little smoothing for a steady picture; a real turn, or a first reading, counts at once. */
  h->degrees=gap>45||now-h->at>5?seen:turned(h->degrees+0.5*turn(h->degrees,seen));
  h->at=now;h->source=moving?NR_HEAD_MOVING:NR_HEAD_COMPASS;return h->degrees;
 }
 if(h->source!=NR_HEAD_NONE&&now>=h->at&&now-h->at<=NR_HOLD_S){h->source=NR_HEAD_HELD;return h->degrees;}
 h->source=NR_HEAD_NONE;return -1;
}
