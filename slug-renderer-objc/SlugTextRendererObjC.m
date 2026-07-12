#import "SlugTextRendererObjC.h"
#import "SlugPackedScene.h"
#import "SlugRendererValidation.h"
#import "SlugSceneBuilder.h"

@interface SlugTextRendererObjC ()
@property (nonatomic, strong) id<MTLDevice> device;
@property (nonatomic, strong) id<MTLCommandQueue> queue;
@property (nonatomic, strong) id<MTLRenderPipelineState> pipelineState;
@property (nonatomic, strong) id<MTLBuffer> quadVertexBuffer;
@property (nonatomic, strong) id<MTLBuffer> vertexBuffer;
@property (nonatomic, strong) id<MTLBuffer> paramsBuffer;
@property (nonatomic, strong) id<MTLTexture> curveTexture;
@property (nonatomic, strong) id<MTLTexture> bandTexture;
@property (nonatomic) NSUInteger glyphCount;
@property (nonatomic) simd_float2 sceneBoundsMin;
@property (nonatomic) simd_float2 sceneBoundsMax;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *fontName;
@end

@implementation SlugTextRendererObjC

- (nullable instancetype)initWithMTKView:(MTKView *)mtkView {
    self = [super init];
    if (!self) {
        return nil;
    }

    id<MTLDevice> device = mtkView.device;
    if (device == nil) {
        return nil;
    }
    self.device = device;

    _queue = [device newCommandQueue];
    if (_queue == nil) {
        return nil;
    }

    NSError *libraryError = nil;
    id<MTLLibrary> library = [SlugRendererValidation makeDefaultLibraryForDevice:device error:&libraryError];
    if (library == nil) {
        return nil;
    }

    NSError *pipelineError = nil;
    _pipelineState = [SlugRendererValidation makePipelineStateWithDevice:device
                                                                 library:library
                                                        colorPixelFormat:mtkView.colorPixelFormat
                                                                   error:&pipelineError];
    if (_pipelineState == nil) {
        return nil;
    }

    _paramsBuffer = [device newBufferWithLength:sizeof(SlugParams)
                                        options:MTLResourceStorageModeShared];
    if (_paramsBuffer == nil) {
        return nil;
    }

    SlugQuadVertex quadVertices[4] = {
        {.corner = (simd_float2){-1.0f, -1.0f}},
        {.corner = (simd_float2){1.0f, -1.0f}},
        {.corner = (simd_float2){-1.0f, 1.0f}},
        {.corner = (simd_float2){1.0f, 1.0f}},
    };
    _quadVertexBuffer = [device newBufferWithBytes:quadVertices
                                            length:sizeof(quadVertices)
                                           options:MTLResourceStorageModeShared];
    if (_quadVertexBuffer == nil) {
        return nil;
    }

    _text = [SlugDefaultText copy];
    _fontName = [SlugDefaultFontName copy];
    if (![self updateSceneWithText:_text fontName:_fontName]) {
        return nil;
    }

    [self updateParamsWithViewport:mtkView.drawableSize];
    return self;
}

- (BOOL)updateSceneWithText:(NSString *)text fontName:(NSString *)fontName {
    if (self.device == nil) {
        return NO;
    }

    NSString *resolvedText = (text.length > 0) ? text : SlugDefaultText;
    NSString *resolvedFontName = (fontName.length > 0) ? fontName : SlugDefaultFontName;
    SlugPackedScene *scene = SlugBuildScene(resolvedText, resolvedFontName);

    id<MTLBuffer> vertexBuffer = nil;
    if (scene.verticesData.length > 0) {
        vertexBuffer = [self.device newBufferWithBytes:scene.verticesData.bytes
                                                length:scene.verticesData.length
                                               options:MTLResourceStorageModeShared];
    } else {
        vertexBuffer = [self.device newBufferWithLength:sizeof(SlugGlyphInstance)
                                                 options:MTLResourceStorageModeShared];
    }
    if (vertexBuffer == nil) {
        return NO;
    }

    id<MTLTexture> curveTexture = [self makeCurveTextureWithDevice:self.device scene:scene];
    id<MTLTexture> bandTexture = [self makeBandTextureWithDevice:self.device scene:scene];
    if (curveTexture == nil || bandTexture == nil) {
        return NO;
    }

    self.vertexBuffer = vertexBuffer;
    self.curveTexture = curveTexture;
    self.bandTexture = bandTexture;
    self.glyphCount = scene.glyphCount;
    self.sceneBoundsMin = scene.boundsMin;
    self.sceneBoundsMax = scene.boundsMax;
    self.text = resolvedText;
    self.fontName = resolvedFontName;
    return YES;
}

- (id<MTLTexture>)makeCurveTextureWithDevice:(id<MTLDevice>)device scene:(SlugPackedScene *)scene {
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float
                                                                                          width:scene.curveTextureWidth
                                                                                         height:scene.curveTextureHeight
                                                                                      mipmapped:NO];
    descriptor.usage = MTLTextureUsageShaderRead;
    descriptor.storageMode = MTLStorageModeShared;

    id<MTLTexture> texture = [device newTextureWithDescriptor:descriptor];
    if (texture == nil) {
        return nil;
    }

    MTLRegion region = MTLRegionMake2D(0, 0, scene.curveTextureWidth, scene.curveTextureHeight);
    [texture replaceRegion:region
               mipmapLevel:0
                 withBytes:scene.curveTexelsData.bytes
               bytesPerRow:scene.curveTextureWidth * sizeof(simd_half4)];
    return texture;
}

- (id<MTLTexture>)makeBandTextureWithDevice:(id<MTLDevice>)device scene:(SlugPackedScene *)scene {
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRG16Uint
                                                                                          width:scene.bandTextureWidth
                                                                                         height:scene.bandTextureHeight
                                                                                      mipmapped:NO];
    descriptor.usage = MTLTextureUsageShaderRead;
    descriptor.storageMode = MTLStorageModeShared;

    id<MTLTexture> texture = [device newTextureWithDescriptor:descriptor];
    if (texture == nil) {
        return nil;
    }

    MTLRegion region = MTLRegionMake2D(0, 0, scene.bandTextureWidth, scene.bandTextureHeight);
    [texture replaceRegion:region
               mipmapLevel:0
                 withBytes:scene.bandTexelsData.bytes
               bytesPerRow:scene.bandTextureWidth * sizeof(simd_ushort2)];
    return texture;
}

- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {
    [self updateParamsWithViewport:size];
}

- (void)drawInMTKView:(MTKView *)view {
    if (self.glyphCount == 0) {
        return;
    }

    MTLRenderPassDescriptor *pass = view.currentRenderPassDescriptor;
    id<CAMetalDrawable> drawable = view.currentDrawable;
    id<MTLCommandBuffer> commandBuffer = [self.queue commandBuffer];
    if (pass == nil || drawable == nil || commandBuffer == nil) {
        return;
    }

    id<MTLRenderCommandEncoder> encoder = [commandBuffer renderCommandEncoderWithDescriptor:pass];
    if (encoder == nil) {
        return;
    }

    [self updateParamsWithViewport:view.drawableSize];

    [encoder setRenderPipelineState:self.pipelineState];
    [encoder setVertexBuffer:self.paramsBuffer offset:0 atIndex:SlugBufferIndexParams];
    [encoder setVertexBuffer:self.quadVertexBuffer offset:0 atIndex:SlugBufferIndexQuadVertices];
    [encoder setVertexBuffer:self.vertexBuffer offset:0 atIndex:SlugBufferIndexGlyphInstances];
    [encoder setFragmentTexture:self.curveTexture atIndex:SlugTextureIndexCurve];
    [encoder setFragmentTexture:self.bandTexture atIndex:SlugTextureIndexBand];

    [encoder drawPrimitives:MTLPrimitiveTypeTriangleStrip
                vertexStart:0
                vertexCount:4
              instanceCount:self.glyphCount];

    [encoder endEncoding];
    [commandBuffer presentDrawable:drawable];
    [commandBuffer commit];
}

- (void)updateParamsWithViewport:(CGSize)viewport {
    float width = fmaxf((float)viewport.width, 1.0f);
    float height = fmaxf((float)viewport.height, 1.0f);

    simd_float2 content = self.sceneBoundsMax - self.sceneBoundsMin;
    float safeWidth = fmaxf(content.x, 0.001f);
    float safeHeight = fmaxf(content.y, 0.001f);

    float margin = 48.0f;
    float usablePixelWidth = fmaxf(width - margin * 2.0f, 1.0f);
    float usablePixelHeight = fmaxf(height - margin * 2.0f, 1.0f);

    float pixelsPerEm = fminf(usablePixelWidth / safeWidth, usablePixelHeight / safeHeight);
    float sx = (2.0f * pixelsPerEm) / width;
    float sy = (2.0f * pixelsPerEm) / height;

    simd_float2 center = (self.sceneBoundsMin + self.sceneBoundsMax) * 0.5f;

    SlugParams params;
    params.slug_matrix[0] = (simd_float4){sx, 0.0f, 0.0f, -center.x * sx};
    params.slug_matrix[1] = (simd_float4){0.0f, sy, 0.0f, -center.y * sy};
    params.slug_matrix[2] = (simd_float4){0.0f, 0.0f, 1.0f, 0.0f};
    params.slug_matrix[3] = (simd_float4){0.0f, 0.0f, 0.0f, 1.0f};
    params.slug_viewport = (simd_float4){width, height, 0.0f, 0.0f};

    memcpy(self.paramsBuffer.contents, &params, sizeof(params));
}

@end
