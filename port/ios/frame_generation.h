#pragma once
#import <Metal/Metal.h>
#import <MetalFX/MetalFX.h>
#include <algorithm>
#include <cmath>
#include <cstdio>

// Only the encoder uses these objects. Record camera data by value, since the
// game thread can be drawing the next frame before the encoder sees this one.
struct PCFrameCamera {
  float previousClip[16];
  float nearZ, farZ, verticalDegrees;
  bool reversed, reset;
  double seconds;
};

constexpr const char* kPCFrameMotion = R"(
#include <metal_stdlib>
using namespace metal;
kernel void pc_frame_motion(depth2d<float, access::read> source [[texture(0)]],
                            texture2d<float, access::write> depth [[texture(1)]],
                            texture2d<float, access::write> flow [[texture(2)]],
                            constant float4x4& prior [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
  const uint2 size(flow.get_width(), flow.get_height());
  if (any(p >= size)) return;
  const float2 uv = (float2(p) + 0.5f) / float2(size);
  float d = source.read(p);
  float4 v = prior * float4(uv * float2(2,-2) + float2(-1,1), d, 1);
  float2 delta = v.xy / max(v.w, 1.e-6f) * float2(0.5f,-0.5f) + 0.5f - uv;
  if (v.w <= 0 || !all(isfinite(delta))) delta = float2(0);
  depth.write(float4(d), p);
  flow.write(float4(clamp(delta, -1.f, 1.f) * float2(size), 0, 0), p);
}
)";

struct PCFrameGenerator {
  id<MTLTexture> middle = nil, clean = nil;
  bool ready = false;
  double halfPeriod = 0;

  // A missing camera, a skipped composite or a menu invalidates just the
  // preceding pair. No timeout or retry loop is needed to resume gameplay.
  bool Take() {
    if (!captured) previousTime = 0;
    const bool present = captured && ready;
    captured = ready = false;
    return present;
  }

  void Encode(id<MTLLibrary> lib, id<MTLCommandBuffer> cb, id<MTLTexture> scene,
              id<MTLTexture> z, id<MTLTexture> finalScene, const PCFrameCamera& camera) {
    if (@available(iOS 26.0, macOS 26.0, *)) {
      if (failed || !scene || !z || !finalScene || scene.width != z.width || scene.height != z.height ||
          z.sampleCount != 1 || scene.pixelFormat != MTLPixelFormatBGRA8Unorm ||
          finalScene.pixelFormat != MTLPixelFormatBGRA8Unorm) return;
      if (!Setup(lib, scene.width, scene.height, finalScene.width, finalScene.height)) return;
      const double dt = camera.seconds - previousTime;
      const bool prime = !previousTime || camera.reset || dt <= 0 || dt > 0.25;
      halfPeriod = prime ? 0 : std::min(dt / 2, 1.0 / 30.0);
      previousTime = camera.seconds;
      id<MTLComputeCommandEncoder> e = [cb computeCommandEncoder];
      e.label = @"PC camera motion";
      [e setComputePipelineState:motionPass];
      [e setTexture:z atIndex:0];
      [e setTexture:depth atIndex:1];
      [e setTexture:motion atIndex:2];
      [e setBytes:camera.previousClip length:sizeof camera.previousClip atIndex:0];
      [e dispatchThreads:MTLSizeMake(scene.width, scene.height, 1) threadsPerThreadgroup:MTLSizeMake(16, 8, 1)];
      [e endEncoding];

      // Snapshot the full-size pre-HUD scene, and keep the smaller unjittered
      // scene for interpolation. Neither texture is a drawable.
      id<MTLBlitCommandEncoder> blit = [cb blitCommandEncoder];
      [blit copyFromTexture:finalScene toTexture:clean];
      [blit copyFromTexture:scene toTexture:colors[index]];
      [blit endEncoding];
      id<MTLFXFrameInterpolator> fx = interpolator;
      fx.colorTexture = colors[index];
      fx.prevColorTexture = colors[prime ? index : (index ^ 1)];
      fx.depthTexture = depth;
      fx.motionTexture = motion;
      fx.outputTexture = middle;
      fx.motionVectorScaleX = 1;
      fx.motionVectorScaleY = 1;
      fx.nearPlane = camera.nearZ;
      fx.farPlane = camera.farZ;
      fx.depthReversed = camera.reversed;
      fx.fieldOfView = camera.verticalDegrees;
      fx.aspectRatio = float(scene.width) / float(scene.height);
      fx.deltaTime = prime ? 1.f / 30.f : float(dt);
      fx.shouldResetHistory = prime;
      [fx encodeToCommandBuffer:cb];
      index ^= 1;
      captured = true;
      ready = !prime;
    }
  }

 private:
  id interpolator = nil;
  id<MTLComputePipelineState> motionPass = nil;
  id<MTLTexture> colors[2] = {}, depth = nil, motion = nil;
  int index = 0;
  double previousTime = 0;
  bool captured = false, failed = false;

  bool Setup(id<MTLLibrary> lib, NSUInteger w, NSUInteger h, NSUInteger bw, NSUInteger bh)
      API_AVAILABLE(ios(26.0), macos(26.0)) {
    if (middle && middle.width == w && middle.height == h && clean.width == bw && clean.height == bh) return true;
    previousTime = 0;
    id<MTLDevice> dev = lib.device;
    failed = true;  // Fall back to ordinary Bicubic on unsupported devices.
    if (![MTLFXFrameInterpolatorDescriptor supportsDevice:dev]) {
      std::fprintf(stderr, "frames: MetalFX interpolation unsupported\n");
      return false;
    }
    NSError* error = nil;
    if (!motionPass)
      motionPass = [dev newComputePipelineStateWithFunction:[lib newFunctionWithName:@"pc_frame_motion"] error:&error];
    if (!motionPass) {
      std::fprintf(stderr, "frames: motion pipeline failed: %s\n", error.localizedDescription.UTF8String);
      return false;
    }
    MTLFXFrameInterpolatorDescriptor* d = [MTLFXFrameInterpolatorDescriptor new];
    d.colorTextureFormat = d.outputTextureFormat = MTLPixelFormatBGRA8Unorm;
    d.depthTextureFormat = MTLPixelFormatR32Float;
    d.motionTextureFormat = MTLPixelFormatRG16Float;
    d.inputWidth = d.outputWidth = w;
    d.inputHeight = d.outputHeight = h;
    id<MTLFXFrameInterpolator> fx = [d newFrameInterpolatorWithDevice:dev];
    if (!fx) {
      std::fprintf(stderr, "frames: MetalFX creation failed at %lux%lu\n", (unsigned long)w, (unsigned long)h);
      return false;
    }
    auto texture = [&](MTLPixelFormat format, NSUInteger width, NSUInteger height, MTLTextureUsage usage) {
      MTLTextureDescriptor* desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format
                                      width:width height:height mipmapped:NO];
      desc.storageMode = MTLStorageModePrivate;
      desc.usage = usage | MTLTextureUsageShaderRead;
      return [dev newTextureWithDescriptor:desc];
    };
    for (auto& color : colors) color = texture(d.colorTextureFormat, w, h, fx.colorTextureUsage);
    clean = texture(d.colorTextureFormat, bw, bh, MTLTextureUsageShaderRead);
    middle = texture(d.outputTextureFormat, w, h, fx.outputTextureUsage);
    depth = texture(d.depthTextureFormat, w, h, fx.depthTextureUsage | MTLTextureUsageShaderWrite);
    motion = texture(d.motionTextureFormat, w, h, fx.motionTextureUsage | MTLTextureUsageShaderWrite);
    if (!clean || !middle || !colors[0] || !colors[1] || !depth || !motion) {
      std::fprintf(stderr, "frames: texture allocation failed\n");
      return false;
    }
    interpolator = fx;
    failed = false;
    std::fprintf(stderr, "frames: MetalFX 2x at %lux%lu, HUD at %lux%lu\n",
                 (unsigned long)w, (unsigned long)h, (unsigned long)bw, (unsigned long)bh);
    return true;
  }
};
