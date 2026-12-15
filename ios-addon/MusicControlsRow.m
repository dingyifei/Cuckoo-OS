#import "MusicControlsRow.h"
@implementation TMMusicControlsRow {NSArray<UIButton *> *_buttons;BOOL _playing,_shown;}
- (instancetype)initWithLabels:(NSArray<NSString *> *)labels{
 if((self=[super initWithFrame:CGRectZero])){
  self.axis=UILayoutConstraintAxisHorizontal;self.distribution=UIStackViewDistributionFillEqually;
  self.alignment=UIStackViewAlignmentFill;   // each button is as tall as the row: at least the 44 pt target
  self.spacing=12;
  NSMutableArray *buttons=[NSMutableArray array];
  NSArray *ids=@[@"music-control-previous",@"music-control-play",@"music-control-next"];
  for(NSUInteger i=0;i<3;i++){
   UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];
   button.tag=(NSInteger)i;button.accessibilityLabel=i<labels.count?labels[i]:nil;button.accessibilityIdentifier=ids[i];
   [button addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
   [self addArrangedSubview:button];[buttons addObject:button];
  }
  _buttons=[buttons copy];
  [_buttons[0] setImage:[UIImage systemImageNamed:@"backward.end.fill"] forState:UIControlStateNormal];
  [_buttons[2] setImage:[UIImage systemImageNamed:@"forward.end.fill"] forState:UIControlStateNormal];
 }
 return self;
}
- (NSArray<UIButton *> *)buttons{return _buttons;}
- (void)tapped:(UIButton *)sender{if(_pressed)_pressed(sender.tag-1);}
- (void)showPlaying:(BOOL)playing playingValue:(NSString *)playingValue pausedValue:(NSString *)pausedValue enabled:(BOOL(^)(NSInteger))enabled{
 UIButton *middle=_buttons[1];
 if(!_shown||playing!=_playing)[middle setImage:[UIImage systemImageNamed:playing?@"pause.fill":@"play.fill"] forState:UIControlStateNormal];
 _shown=YES;_playing=playing;
 NSString *value=playing?playingValue:pausedValue;
 if(!(middle.accessibilityValue==value||[middle.accessibilityValue isEqual:value]))middle.accessibilityValue=value;
 for(NSUInteger i=0;i<3;i++){BOOL on=enabled?enabled((NSInteger)i-1):NO;if(_buttons[i].enabled!=on)_buttons[i].enabled=on;}
}
@end
