#ifndef SlugShaderTypes_h
#define SlugShaderTypes_h

#include <simd/simd.h>

#if defined(__METAL_VERSION__)
#define SLUG_FLOAT4 simd::float4
#else
#define SLUG_FLOAT4 simd_float4
#endif

typedef struct SlugParams {
    SLUG_FLOAT4 slug_matrix[4];     // The four rows of the MVP matrix.
    SLUG_FLOAT4 slug_viewport;      // The viewport dimensions, in pixels.
} SlugParams;

#undef SLUG_FLOAT4

enum SlugVertexAttribute {
    SlugVertexAttributeCorner = 0,
    SlugVertexAttributeObjectBounds = 1,
    SlugVertexAttributeEmBounds = 2,
    SlugVertexAttributeTexMeta = 3,
    SlugVertexAttributeBand = 4,
    SlugVertexAttributeColor = 5,
};

enum SlugBufferIndex {
    SlugBufferIndexParams = 0,
    SlugBufferIndexQuadVertices = 1,
    SlugBufferIndexGlyphInstances = 2,
};

enum SlugTextureIndex {
    SlugTextureIndexCurve = 0,
    SlugTextureIndexBand = 1,
};

enum SlugFunctionConstant {
    SlugFunctionConstantEvenOdd = 0,
    SlugFunctionConstantWeight = 1,
};

#endif // !SlugShaderTypes_h
