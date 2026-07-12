#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <simd/simd.h>
#import "shader/SlugShaderTypes.h"

NS_ASSUME_NONNULL_BEGIN

@class SlugPackedScene;

FOUNDATION_EXPORT NSString * const SlugRendererErrorDomain;
FOUNDATION_EXPORT NSString * const SlugDefaultText;
FOUNDATION_EXPORT NSString * const SlugDefaultFontName;

typedef struct {
    simd_float2 corner;
} SlugQuadVertex;

typedef struct {
    simd_float4 objectBounds;
    simd_float4 emBounds;
    simd_float4 texMeta;
    simd_float4 bnd;
    simd_float4 col;
} SlugGlyphInstance;

SlugPackedScene *SlugBuildScene(NSString *text, NSString *fontName);
MTLVertexDescriptor *SlugMakeVertexDescriptor(void);
MTLRenderPipelineDescriptor *SlugMakePipelineDescriptor(id<MTLFunction> vertexFunction,
                                                        id<MTLFunction> fragmentFunction,
                                                        MTLPixelFormat colorPixelFormat);

NS_ASSUME_NONNULL_END
