#pragma once
#import <UIKit/UIKit.h>
#import <QuartzCore/CAMetalLayer.h>

// One retained snapshot per present. UIKit owns the views on the main thread.
@interface LPMTVOutput : NSObject
@property(nonatomic, strong) CAMetalLayer* layer;
@property(nonatomic) NSInteger refresh;
@end

__attribute__((visibility("default")))
@interface LPMGameDisplay : NSObject
@property(atomic, strong, readonly) LPMTVOutput* output;
#if __has_include(<UIKit/UISceneAccessory.h>)
+ (UISceneAccessoryRegistration*)probeOn:(UIViewController*)owner API_AVAILABLE(ios(27.0));
#endif
- (void)startWithLayer:(CAMetalLayer*)layer;
- (void)stop;
@end
