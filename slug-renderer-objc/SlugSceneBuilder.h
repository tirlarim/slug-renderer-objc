#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <simd/simd.h>

NS_ASSUME_NONNULL_BEGIN

@class SlugPackedScene;

FOUNDATION_EXPORT NSString * const SlugRendererErrorDomain;
FOUNDATION_EXPORT NSString * const SlugDefaultText;
FOUNDATION_EXPORT NSString * const SlugDefaultFontName;

enum {
    SlugBufferIndexParams = 0,
    SlugTextureIndexCurve = 0,
    SlugTextureIndexBand = 1,
    SlugFunctionConstantEvenOdd = 0,
    SlugFunctionConstantWeight = 1,
};

typedef struct {
    vector_float2 corner;
} SlugQuadVertex;

typedef struct {
    vector_float4 objectBounds;
    vector_float4 emBounds;
    vector_float4 texMeta;
    vector_float4 bnd;
    vector_float4 col;
} SlugGlyphInstance;

typedef struct {
    vector_float4 slug_matrix[4];
    vector_float4 slug_viewport;
} SlugParamsGPU;

SlugPackedScene *SlugBuildScene(NSString *text, NSString *fontName);
MTLVertexDescriptor *SlugMakeVertexDescriptor(void);
MTLRenderPipelineDescriptor *SlugMakePipelineDescriptor(id<MTLFunction> vertexFunction,
                                                        id<MTLFunction> fragmentFunction,
                                                        MTLPixelFormat colorPixelFormat);

NS_ASSUME_NONNULL_END
