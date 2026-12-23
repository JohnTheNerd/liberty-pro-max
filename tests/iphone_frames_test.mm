// Offscreen test with synthetic scene, camera, depth and a stationary HUD.
#import "frame_generation.h"
#include <cstring>

#define CHECK(x) do { if (!(x)) { std::fprintf(stderr, "failed at %d: %s\n", __LINE__, #x); return 1; } } while (0)
int main() {
  @autoreleasepool {
    id<MTLDevice> gpu = MTLCreateSystemDefaultDevice();
    if (!gpu) return 77;
    if (@available(macOS 26.0, *)) {
      if (![MTLFXFrameInterpolatorDescriptor supportsDevice:gpu]) return 77;
    } else return 77;
    NSError* error = nil;
    auto lib = [gpu newLibraryWithSource:@(kPCFrameMotion) options:nil error:&error];
    if (!lib) NSLog(@"%@", error);
    CHECK(lib);
    auto queue = [gpu newCommandQueue];
    PCFrameGenerator generator;
    PCFrameCamera camera = {{1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1}, 0.1f, 1000, 60, false, false, 1};
    for (int w : {960, 1024}) {
      const int h = 540;
      auto texture = [&](MTLPixelFormat pf, int factor) {
        auto d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:pf width:w*factor height:h*factor mipmapped:NO];
        d.storageMode = MTLStorageModePrivate;
        d.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
        return [gpu newTextureWithDescriptor:d];
      };
      auto scene = texture(MTLPixelFormatBGRA8Unorm, 1);
      auto depth = texture(MTLPixelFormatDepth32Float, 1);
      auto full = texture(MTLPixelFormatBGRA8Unorm, 2);
      for (int i = 0; i < 9; ++i) {
        auto cb = [queue commandBuffer];
        camera.seconds += i == 6 ? 1.0 : 1.0 / 30;
        camera.reset = i == 3;
        camera.previousClip[12] = i == 0 ? 0 : .01f;
        for (id<MTLTexture> surface in @[scene,full]) {
          auto rp = [MTLRenderPassDescriptor renderPassDescriptor];
          rp.colorAttachments[0].texture = surface;
          rp.colorAttachments[0].loadAction = MTLLoadActionClear;
          rp.colorAttachments[0].clearColor = MTLClearColorMake(.1,.3,.6,1.);
          rp.colorAttachments[0].storeAction = MTLStoreActionStore;
          if (surface == scene) {
            rp.depthAttachment.texture = depth;
            rp.depthAttachment.loadAction = MTLLoadActionClear;
            rp.depthAttachment.clearDepth = 0.7;
            rp.depthAttachment.storeAction = MTLStoreActionStore;
          }
          [[cb renderCommandEncoderWithDescriptor:rp] endEncoding];
        }
        if (i != 4) generator.Encode(lib, cb, scene, depth, full, camera);
        CHECK(generator.Take() == (i == 1 || i == 2 || i == 7 || i == 8));
        [cb commit];
        [cb waitUntilCompleted];
        if (cb.error) NSLog(@"%@", cb.error);
        CHECK(cb.status == MTLCommandBufferStatusCompleted);
      }
    }
    NSLog(@"MetalFX frame pairs passed on %@", gpu.name);
  }
}
