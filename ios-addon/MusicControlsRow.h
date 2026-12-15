#import <UIKit/UIKit.h>
/* The Music page's controls row for a song from another app (TMG25, C38): Previous, Play or Pause, Next, as three 44 pt buttons
 * (tags 0, 1, 2). It is built once and updated in place (symbol, enabled, VoiceOver value), so the page's 0.5 s refresh never
 * replaces a button under a finger or VoiceOver's focus. A press calls `pressed` with which = tag - 1: -1 Previous, 0 Play or
 * Pause (by what the row shows), 1 Next (TMPlayer -pressControl:). */
@interface TMMusicControlsRow : UIStackView
@property(nonatomic,copy) void(^pressed)(NSInteger which);
@property(nonatomic,readonly) NSArray<UIButton *> *buttons;
- (instancetype)initWithLabels:(NSArray<NSString *> *)labels;   // Previous, Play or pause, Next (VoiceOver labels)
/* The shown state: the middle symbol and its VoiceOver value (playingValue or pausedValue), and each button's enabled state. */
- (void)showPlaying:(BOOL)playing playingValue:(NSString *)playingValue pausedValue:(NSString *)pausedValue
            enabled:(BOOL(^)(NSInteger which))enabled;
@end
