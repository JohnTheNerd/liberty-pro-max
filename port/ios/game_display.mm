#import "game_display.h"
#include <cstdio>

@implementation LPMTVOutput
@end

#if __has_include(<UIKit/UISceneAccessory.h>)
@interface LPMGameDisplay ()
@property(atomic, strong, readwrite) LPMTVOutput* output;
@property(nonatomic, weak) UIViewController* owner;
@property(nonatomic, strong) UISceneAccessoryRegistration* registration API_AVAILABLE(ios(27.0));
@property(nonatomic, strong) UIView* cover;
@property(nonatomic, weak) CAMetalLayer* phone;
@end

// The registration owns its userInfo. Keep the reference back to the renderer weak.
@interface LPMDisplayContext : NSObject
@property(nonatomic, weak) LPMGameDisplay* display;
@end
@implementation LPMDisplayContext
@end

API_AVAILABLE(ios(27.0))
@interface LPMTVScene : UIResponder <UIWindowSceneDelegate>
@property(nonatomic, strong) UIWindow* window;
@end

@implementation LPMGameDisplay

+ (UISceneAccessoryRegistration*)probeOn:(UIViewController*)owner {
  // Observe availability in the launcher without taking over the receiver.
  UISceneConfiguration* config = [UISceneConfiguration new];
  config.delegateClass = LPMTVScene.class;
  UISceneAccessory* accessory = [UISceneAccessory externalNonInteractiveSceneAccessoryWithConfiguration:config];
  UISceneAccessoryRegistration* probe = [owner registerSceneAccessory:accessory];
  probe.enabled = NO;
  return probe;
}

- (void)startWithLayer:(CAMetalLayer*)layer {
  if (!NSThread.isMainThread) {
    dispatch_async(dispatch_get_main_queue(), ^{ [self startWithLayer:layer]; });
    return;
  }
  UIView* view = (UIView*)layer.delegate;
  if (![view isKindOfClass:UIView.class]) return;
  UIViewController* owner = view.window.rootViewController;
  if (!owner) return;
  [owner setNeedsStatusBarAppearanceUpdate];
  [owner setNeedsUpdateOfHomeIndicatorAutoHidden];
  self.owner = owner;
  self.phone = layer;
  if (@available(iOS 27.0, *)) {
    UISceneConfiguration* config = [UISceneConfiguration new];
    config.delegateClass = LPMTVScene.class;
    LPMDisplayContext* context = [LPMDisplayContext new];
    context.display = self;
    UISceneAccessory* accessory = [UISceneAccessory externalNonInteractiveSceneAccessoryWithConfiguration:config
                                                                                            userInfo:context];
    self.registration = [owner registerSceneAccessory:accessory];
    self.registration.enabled = YES;
    std::fprintf(stderr, "display: external output requested, available=%d\n", self.registration.available);
  }
}

- (void)showOutput:(LPMTVOutput*)output {
  if (self.output == output) return;
  self.output = output;
  if (!output) {
    [self.cover removeFromSuperview];
    self.cover = nil;
    std::fprintf(stderr, "display: returning to device\n");
    return;
  }
  // Hide the last local drawable underneath the touch controls. Leave the
  // SDL window key, visible and interactive throughout the handoff.
  if (!self.cover) {
    UIView* root = self.owner.view;
    UILabel* cover = [[UILabel alloc] initWithFrame:root.bounds];
    cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    cover.backgroundColor = UIColor.blackColor;
    cover.textAlignment = NSTextAlignmentCenter;
    cover.textColor = UIColor.darkGrayColor;
    cover.text = @"Playing on external display";
    cover.userInteractionEnabled = NO;
    [root insertSubview:cover atIndex:0];
    self.cover = cover;
  }
  CGSize size = output.layer.drawableSize;
  std::fprintf(stderr, "display: external Metal output %.0fx%.0f at %ld Hz\n",
               size.width, size.height, long(output.refresh));
}

- (void)stop {
  if (!NSThread.isMainThread) {
    dispatch_async(dispatch_get_main_queue(), ^{ [self stop]; });
    return;
  }
  [self showOutput:nil];
  self.phone = nil;
  if (@available(iOS 27.0, *)) {
    if (self.registration) [self.owner unregisterSceneAccessory:self.registration];
    self.registration = nil;
  }
  self.owner = nil;
}
@end

@interface LPMTVView : UIView
@end
@implementation LPMTVView
+ (Class)layerClass { return CAMetalLayer.class; }
@end

@interface LPMTVController : UIViewController
@property(nonatomic, weak) LPMGameDisplay* display;
@property(nonatomic, strong) LPMTVOutput* target;
@property(nonatomic) BOOL connected;
- (void)withdraw;
@end

@implementation LPMTVController
- (void)loadView { self.view = [LPMTVView new]; }
- (BOOL)prefersStatusBarHidden { return YES; }
- (void)viewDidLayoutSubviews {
  [super viewDidLayoutSubviews];
  UIScreen* screen = self.view.window.windowScene.screen;
  CGSize size = self.view.bounds.size;
  CAMetalLayer* phone = self.display.phone;
  if (!self.connected || !phone || !screen || size.width < 1 || size.height < 1) return;
  CAMetalLayer* layer = (CAMetalLayer*)self.view.layer;
  if (!layer.device) {
    layer.device = phone.device;
    layer.pixelFormat = phone.pixelFormat;
    layer.framebufferOnly = YES;
    layer.maximumDrawableCount = 2;
    layer.developerHUDProperties = phone.developerHUDProperties;
  }
  layer.contentsScale = screen.scale;
  CGSize pixels = CGSizeMake(round(size.width * screen.scale), round(size.height * screen.scale));
  if (!CGSizeEqualToSize(layer.drawableSize, pixels)) layer.drawableSize = pixels;
  NSInteger hz = screen.maximumFramesPerSecond;
  if (!self.target || self.target.refresh != hz) {
    LPMTVOutput* output = [LPMTVOutput new];
    output.layer = layer;
    output.refresh = hz;
    self.target = output;
  }
  [self.display showOutput:self.target];
}
- (void)withdraw {
  self.connected = NO;
  if (self.display.output == self.target) [self.display showOutput:nil];
  self.target = nil;
}
@end

@implementation LPMTVScene
- (void)scene:(UIScene*)scene willConnectToSession:(UISceneSession*)session
      options:(UISceneConnectionOptions*)options {
  LPMDisplayContext* context = options.sceneAccessoryUserInfo;
  if (!context.display.phone || ![scene isKindOfClass:UIWindowScene.class]) return;
  LPMTVController* controller = [LPMTVController new];
  controller.display = context.display;
  controller.connected = YES;
  self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene*)scene];
  self.window.rootViewController = controller;
  self.window.hidden = NO;
  [controller.view setNeedsLayout];
  [controller.view layoutIfNeeded];
}
- (void)sceneDidEnterBackground:(UIScene*)scene {
  [(LPMTVController*)self.window.rootViewController withdraw];
}
- (void)sceneWillEnterForeground:(UIScene*)scene {
  LPMTVController* controller = (LPMTVController*)self.window.rootViewController;
  controller.connected = YES;
  [controller.view setNeedsLayout];
}
- (void)sceneDidDisconnect:(UIScene*)scene {
  [(LPMTVController*)self.window.rootViewController withdraw];
  self.window.hidden = YES;
  self.window = nil;
}
@end
#else
@implementation LPMGameDisplay
- (void)startWithLayer:(CAMetalLayer*)layer {}
- (void)stop {}
@end
#endif
