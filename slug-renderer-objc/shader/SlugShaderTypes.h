#ifndef SlugShaderTypes_h
#define SlugShaderTypes_h

#include <simd/simd.h>

typedef struct SlugParams {
    simd::float4 slug_matrix[4];     // The four rows of the MVP matrix.
    simd::float4 slug_viewport;      // The viewport dimensions, in pixels.
} SlugParams;

enum SlugVertexAttribute {
    SlugVertexAttributePosition = 0,
    SlugVertexAttributeTex = 1,
    SlugVertexAttributeJac = 2,
    SlugVertexAttributeBand = 3,
    SlugVertexAttributeColor = 4,
};

enum SlugBufferIndex {
    SlugBufferIndexParams = 0,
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
