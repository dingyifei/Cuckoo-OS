#import "BoardLensView.h"
#import "BoardWords.h"
#import "TIODesign.h"
#import "TIOLanguage.h"

/* Solid, thin and hollow digits in the phone's font, in the boxes that the glasses give theirs. */
@interface TIOBoardLensClocks:UIView
@property(nonatomic) TIOBoardLensResult result;
@end
@implementation TIOBoardLensClocks
- (void)setResult:(TIOBoardLensResult)result{_result=result;[self setNeedsDisplay];}
- (void)drawRect:(CGRect)rect{
 CGFloat s=self.bounds.size.width/TIO_BOARD_LENS_W;CGContextRef g=UIGraphicsGetCurrentContext();if(s<=0)return;
 for(unsigned i=0;i<_result.clocks;i++){
  const TIOBoardLensClock *c=&_result.clock[i];NSString *text=@(c->text);
  UIFontWeight weight=c->style==TB_STYLE_THIN?UIFontWeightLight:UIFontWeightRegular;
  UIFont *any=TIODesignLensFont(TIOLensHeroSize,1,weight),*font=TIODesignLensFont(c->h*any.pointSize/any.capHeight,s,weight);   /* digits as high as the box */
  UIColor *ink=TIODesignColor(c->gray==0xff?TIODesignColorLensFull:TIODesignColorLensHigh);
  NSMutableDictionary *look=[@{NSFontAttributeName:font,NSForegroundColorAttributeName:ink} mutableCopy];
  if(c->style==TB_STYLE_HOLLOW){look[NSStrokeWidthAttributeName]=@3;look[NSStrokeColorAttributeName]=ink;}   /* an outline and no fill */
  CGFloat wide=[text sizeWithAttributes:look].width,box=c->w*s,narrow=wide>box?box/wide:1;wide*=narrow;
  CGContextSaveGState(g);
  /* Four characters stand at the right end of a box made for five. */
  CGContextTranslateCTM(g,c->x*s+(text.length<5?box-wide:(box-wide)/2),(c->y+c->h)*s);CGContextScaleCTM(g,narrow,1);
  [text drawAtPoint:CGPointMake(0,-font.ascender) withAttributes:look];
  CGContextRestoreGState(g);
 }
}
@end

@implementation TIOBoardLensView{
 TIOBoardLayout _layout;unsigned _scene;NSData *_drawn;   /* what the picture was made from */
 CALayer *_picture;TIOBoardLensClocks *_clocks;NSTimer *_minute;
}
- (instancetype)initWithFrame:(CGRect)frame{
 if(!(self=[super initWithFrame:frame]))return nil;
 TIODesignStyleLensPreview(self,TIOText(@"board.preview"));tio_board_default(&_layout);
 _picture=[CALayer layer];_picture.magnificationFilter=kCAFilterNearest;_picture.actions=@{@"contents":NSNull.null,@"bounds":NSNull.null,@"position":NSNull.null};[self.layer addSublayer:_picture];
 _clocks=[TIOBoardLensClocks new];_clocks.opaque=NO;_clocks.backgroundColor=nil;_clocks.contentMode=UIViewContentModeRedraw;_clocks.userInteractionEnabled=NO;[self addSubview:_clocks];
 [self.heightAnchor constraintEqualToAnchor:self.widthAnchor multiplier:TIOLensMenuH/TIOLensPageW].active=YES;
 return self;
}
- (void)dealloc{[_minute invalidate];}
- (void)layoutSubviews{[super layoutSubviews];_picture.frame=self.bounds;_clocks.frame=self.bounds;}

- (void)showLayout:(const TIOBoardLayout *)layout page:(int)pos scene:(unsigned)scene{
 int by=pos-_pos;_layout=*layout;_pos=pos;_scene=scene;
 if(by&&_drawn&&self.window){
  /* The pages move under the wheel; with Reduce Motion one fades into the other. */
  CATransition *move=[CATransition animation];move.type=TIODesignReduceMotion()?kCATransitionFade:kCATransitionPush;move.subtype=by>0?kCATransitionFromRight:kCATransitionFromLeft;
  move.duration=.25;move.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];[self.layer addAnimation:move forKey:@"page"];
 }
 [self refresh];
}
- (void)refresh{
 NSDate *date=_now?_now():NSDate.date;int64_t now=(int64_t)floor(date.timeIntervalSince1970)+[NSTimeZone.localTimeZone secondsFromGMTForDate:date];
 TIOBoardLensWant want={.now=now-now%60,.zh=[TIOGlassesLanguage() isEqual:TIOLangChinese],.scene=(uint8_t)_scene,.level=80};
 uint8_t record[TB_REC_MAX];size_t n=tio_board_encode(&_layout,0,record,NULL,NULL);
 NSMutableData *from=[NSMutableData dataWithBytes:record length:n];
 int64_t rest[]={want.now,want.zh,want.scene,_pos};[from appendBytes:rest length:sizeof rest];
 if(![from isEqual:_drawn]){
  _drawn=from;NSMutableData *gray=[NSMutableData dataWithLength:TIO_BOARD_LENS_W*TIO_BOARD_LENS_H];
  tio_board_lens_draw(record,n,_pos,&want,gray.mutableBytes,&_result);
  CGImageRef image=[self image:gray];_picture.contents=(__bridge id)image;CGImageRelease(image);_clocks.result=_result;
 }
 /* The words can be in another language than before while the picture is the same. */
 self.accessibilityLabel=TIOText(@"board.preview");self.accessibilityValue=TIOBoardSpoken(&_layout,_pos,_result.shown);
}
/* The levels are the green of the lens colours; the rest is black. */
- (CGImageRef)image:(NSData *)gray CF_RETURNS_RETAINED{
 NSMutableData *pixels=[NSMutableData dataWithLength:gray.length*4];const uint8_t *from=gray.bytes;uint8_t *to=pixels.mutableBytes;
 for(NSUInteger i=0;i<gray.length;i++)to[4*i+1]=from[i];
 CGDataProviderRef bytes=CGDataProviderCreateWithCFData((__bridge CFDataRef)pixels);CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
 CGImageRef image=CGImageCreate(TIO_BOARD_LENS_W,TIO_BOARD_LENS_H,8,32,TIO_BOARD_LENS_W*4,space,(CGBitmapInfo)kCGImageAlphaNoneSkipLast,bytes,NULL,false,kCGRenderingIntentDefault);
 CGColorSpaceRelease(space);CGDataProviderRelease(bytes);return image;
}

/* The clock in the picture goes on while it can be seen. */
- (void)didMoveToWindow{
 [super didMoveToWindow];[_minute invalidate];_minute=nil;if(!self.window)return;
 [self refresh];[self waitForMinute];
}
- (void)waitForMinute{
 __weak typeof(self) weak=self;double second=fmod(NSDate.date.timeIntervalSince1970,60);
 _minute=[NSTimer scheduledTimerWithTimeInterval:60-second+.05 repeats:NO block:^(NSTimer *t){
  TIOBoardLensView *v=weak;if(!v)return;NSData *was=v->_drawn;[v refresh];[v waitForMinute];if(v.drew&&![was isEqual:v->_drawn])v.drew();
 }];
}

- (void)setStep:(void(^)(int))step{
 _step=[step copy];
 for(UIGestureRecognizer *g in self.gestureRecognizers.copy)[self removeGestureRecognizer:g];
 if(!step)return;
 for(NSNumber *way in @[@(UISwipeGestureRecognizerDirectionLeft),@(UISwipeGestureRecognizerDirectionRight)]){
  UISwipeGestureRecognizer *g=[[UISwipeGestureRecognizer alloc]initWithTarget:self action:@selector(swiped:)];g.direction=way.unsignedIntegerValue;[self addGestureRecognizer:g];
 }
}
- (void)swiped:(UISwipeGestureRecognizer *)g{if(_step)_step(g.direction==UISwipeGestureRecognizerDirectionLeft?1:-1);}
- (UIAccessibilityTraits)accessibilityTraits{return UIAccessibilityTraitImage|(_step?UIAccessibilityTraitAdjustable:0);}
- (void)accessibilityIncrement{if(_step)_step(1);}
- (void)accessibilityDecrement{if(_step)_step(-1);}
@end
