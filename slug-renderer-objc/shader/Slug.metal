#include <metal_stdlib>
#include "SlugShaderTypes.h"

using namespace metal;

// ===================================================
// Reference vertex and pixel shader for the Slug algorithm.
// This code is made available under the MIT License.
// Copyright 2017, by Eric Lengyel.
// ===================================================

// The curve and band textures use a fixed width of 4096 texels.
constant int kLogBandTextureWidth = 12;
constant bool kSlugUseEvenOdd [[function_constant(SlugFunctionConstantEvenOdd)]]; // deffault = false
constant bool kSlugUseWeight [[function_constant(SlugFunctionConstantWeight)]];   // deffault = false

// Vertex input combines:
// - one per-vertex corner sign (4 shared quad vertices)
// - per-instance glyph bounds and packed metadata.
//
// tex.z = location of glyph data in band texture (interpreted as integer):
// | 31                         24 | 23                         16 | 15                          8 | 7                           0 |
// +---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+
// |           y coordinate of glyph data in band texture          |           x coordinate of glyph data in band texture          |
// +---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+
//
// tex.w = max band indexes and flags (interpreted as integer):
// | 31                         24 | 23                         16 | 15                          8 | 7                           0 |
// +---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+
// | 0   0   0 | E | 0   0   0   0 |           band max y          | 0   0   0   0   0   0   0   0 |           band max x          |
// +---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+---+
//
// bnd = (band scale x, band scale y, band offset x, band offset y).
// col = vertex color (red, green, blue, alpha).

struct SlugVertexInput {
    float2 corner [[attribute(SlugVertexAttributeCorner)]];
    float4 objectBounds [[attribute(SlugVertexAttributeObjectBounds)]];
    float4 emBounds [[attribute(SlugVertexAttributeEmBounds)]];
    float4 texMeta [[attribute(SlugVertexAttributeTexMeta)]];
    float4 bnd [[attribute(SlugVertexAttributeBand)]];
    float4 col [[attribute(SlugVertexAttributeColor)]];
};

struct SlugVaryings {
    float4 position [[position]];      // Clip-space vertex position.
    float4 color;                      // Vertex color.
    float2 texcoord;                   // Em-space sample coordinates.
    float4 banding [[flat]];           // Band scale and offset, constant over glyph.
    int4 glyph [[flat]];               // (glyph data x/y, band max x, band max y and flags), constant over glyph.
};

inline static void SlugUnpack(float4 tex, float4 bnd, thread float4 &vbnd, thread int4 &vgly)
{
    uint2 g = as_type<uint2>(tex.zw);
    vgly = int4(g.x & 0xFFFFU, g.x >> 16U, g.y & 0xFFFFU, g.y >> 16U);
    vbnd = bnd;
}

inline static float2 SlugDilate(float4 pos,
                         float4 tex,
                         float4 jac,
                         float4 m0,
                         float4 m1,
                         float4 m3,
                         float2 dim,
                         thread float2 &vpos)
{
    float2 n = normalize(pos.zw);
    float s = dot(m3.xy, pos.xy) + m3.w;
    float t = dot(m3.xy, n);

    float u = (s * dot(m0.xy, n) - t * (dot(m0.xy, pos.xy) + m0.w)) * dim.x;
    float v = (s * dot(m1.xy, n) - t * (dot(m1.xy, pos.xy) + m1.w)) * dim.y;

    float s2 = s * s;
    float st = s * t;
    float uv = u * u + v * v;
    float2 d = pos.zw * (s2 * (st + sqrt(uv)) / (uv - st * st));

    vpos = pos.xy + d;
    return float2(tex.x + dot(d, jac.xy), tex.y + dot(d, jac.zw));
}

inline static uint CalcRootCode(float y1, float y2, float y3)
{
    // Calculate the root eligibility code for a sample-relative quadratic Bezier curve.
    // Extract the signs of the y coordinates of the three control points.
    uint i1 = as_type<uint>(y1) >> 31U;
    uint i2 = as_type<uint>(y2) >> 30U;
    uint i3 = as_type<uint>(y3) >> 29U;

    uint shift = (i2 & 2U) | (i1 & ~2U);
    shift = (i3 & 4U) | (shift & ~4U);

    // Eligibility is returned in bits 0 and 8.
    return (0x2E74U >> shift) & 0x0101U;
}

inline static float2 SolveHorizPoly(float4 p12, float2 p3)
{
    // Solve for the values of t where the curve crosses y = 0.
    // The quadratic polynomial in t is given by
    //
    //     a t^2 - 2b t + c,
    //
    // where a = p1.y - 2 p2.y + p3.y, b = p1.y - p2.y, and c = p1.y.
    // The discriminant b^2 - ac is clamped to zero, and imaginary
    // roots are treated as a double root at the global minimum
    // where t = b / a.
    float2 a = p12.xy - p12.zw * 2.0 + p3;
    float2 b = p12.xy - p12.zw;
    float ra = 1.0 / a.y;
    float rb = 0.5 / b.y;

    float d = sqrt(max(b.y * b.y - a.y * p12.y, 0.0));
    float t1 = (b.y - d) * ra;
    float t2 = (b.y + d) * ra;

    // If the polynomial is nearly linear, then solve -2b t + c = 0.
    if (abs(a.y) < 1.0 / 65536.0) {
        t1 = p12.y * rb;
        t2 = t1;
    }

    // Return the x coordinates where C(t) = 0.
    return float2((a.x * t1 - b.x * 2.0) * t1 + p12.x,
                  (a.x * t2 - b.x * 2.0) * t2 + p12.x);
}

inline static float2 SolveVertPoly(float4 p12, float2 p3)
{
    // Solve for the values of t where the curve crosses x = 0.
    float2 a = p12.xy - p12.zw * 2.0 + p3;
    float2 b = p12.xy - p12.zw;
    float ra = 1.0 / a.x;
    float rb = 0.5 / b.x;

    float d = sqrt(max(b.x * b.x - a.x * p12.x, 0.0));
    float t1 = (b.x - d) * ra;
    float t2 = (b.x + d) * ra;

    if (abs(a.x) < 1.0 / 65536.0) {
        t1 = p12.x * rb;
        t2 = t1;
    }

    return float2((a.y * t1 - b.y * 2.0) * t1 + p12.y,
                  (a.y * t2 - b.y * 2.0) * t2 + p12.y);
}

inline static int2 CalcBandLoc(int2 glyphLoc, uint offset)
{
    // If the offset causes the x coordinate to exceed the texture width, then wrap to the next line.
    int2 bandLoc = int2(glyphLoc.x + int(offset), glyphLoc.y);
    bandLoc.y += bandLoc.x >> kLogBandTextureWidth;
    bandLoc.x &= (1 << kLogBandTextureWidth) - 1;
    return bandLoc;
}

static float CalcCoverage(float xcov, float ycov, float xwgt, float ywgt, int flags)
{
    bool useEvenOdd = is_function_constant_defined(kSlugUseEvenOdd) ? kSlugUseEvenOdd : false;
    bool useWeight = is_function_constant_defined(kSlugUseWeight) ? kSlugUseWeight : false;

    // Combine coverages from horizontal/vertical rays using their weights.
    // Absolute values ensure that either winding direction convention works.
    float coverage = max(abs(xcov * xwgt + ycov * ywgt) / max(xwgt + ywgt, 1.0 / 65536.0), min(abs(xcov), abs(ycov)));

    if (!useEvenOdd || (flags & 0x1000) == 0) {
        // Using nonzero fill rule here.
        coverage = saturate(coverage);
    } else {
        // Using even-odd fill rule here.
        coverage = 1.0 - abs(1.0 - fract(coverage * 0.5) * 2.0);
    }

    if (useWeight) {
        // Boost optical weight.
        coverage = sqrt(coverage);
    }

    return coverage;
}

static float SlugRender(texture2d<float, access::read> curveData,
                        texture2d<uint, access::read> bandData,
                        float2 renderCoord,
                        float4 bandTransform,
                        int4 glyphData)
{
    int curveIndex;

    // The effective pixel dimensions of the em square are computed
    // independently for x and y directions with texcoord derivatives.
    float2 emsPerPixel = fwidth(renderCoord);
    float2 pixelsPerEm = 1.0 / emsPerPixel;

    int2 bandMax = glyphData.zw;
    bandMax.y &= 0x00FF;

    // Determine what bands the current pixel lies in by applying a scale and offset
    // to the render coordinates. The scales are given by bandTransform.xy, and the
    // offsets are given by bandTransform.zw. Band indexes are clamped to [0, bandMax.xy].
    int2 bandIndex = clamp(int2(renderCoord * bandTransform.xy + bandTransform.zw),
                           int2(0, 0),
                           bandMax);
    int2 glyphLoc = glyphData.xy;

    float xcov = 0.0;
    float xwgt = 0.0;

    // Fetch data for the horizontal band from the index texture. The number
    // of curves intersecting the band is in the x component, and the offset
    // to the list of locations for those curves is in the y component.
    uint2 hbandData = bandData.read(uint2(glyphLoc.x + bandIndex.y, glyphLoc.y)).xy;
    int2 hbandLoc = CalcBandLoc(glyphLoc, hbandData.y);

    for (curveIndex = 0; curveIndex < int(hbandData.x); curveIndex++) {
        int2 curveLoc = int2(bandData.read(uint2(hbandLoc.x + curveIndex, hbandLoc.y)).xy);

        // Fetch the three 2D control points for the current curve from the curve texture.
        // The first texel contains both p1 and p2 in the (x,y) and (z,w) components, respectively,
        // and the second texel contains p3 in the (x,y) components. Subtracting the render
        // coordinates makes the curve relative to the sample position. The quadratic Bezier curve
        // C(t) is given by
        //
        //     C(t) = (1 - t)^2 p1 + 2t(1 - t) p2 + t^2 p3
        float4 p12 = curveData.read(uint2(curveLoc)).xyzw - float4(renderCoord, renderCoord);
        float2 p3 = curveData.read(uint2(curveLoc.x + 1, curveLoc.y)).xy - renderCoord;

        // If the largest x coordinate among all three control points falls
        // left of the current pixel, then there are no more curves in the
        // horizontal band that can influence the result, so exit the loop.
        // (The curves are sorted in descending order by max x coordinate.)
        if (max(max(p12.x, p12.z), p3.x) * pixelsPerEm.x < -0.5) {
            break;
        }

        uint code = CalcRootCode(p12.y, p12.w, p3.y);
        if (code != 0U) {
            // At least one root makes a contribution. Calculate them and scale so
            // that the current pixel corresponds to the range [0,1].
            float2 r = SolveHorizPoly(p12, p3) * pixelsPerEm.x;

            // Bits in code tell which roots make a contribution.
            if ((code & 1U) != 0U) {
                xcov += saturate(r.x + 0.5);
                xwgt = max(xwgt, saturate(1.0 - abs(r.x) * 2.0));
            }

            if (code > 1U) {
                xcov -= saturate(r.y + 0.5);
                xwgt = max(xwgt, saturate(1.0 - abs(r.y) * 2.0));
            }
        }
    }

    float ycov = 0.0;
    float ywgt = 0.0;

    // Fetch data for the vertical band from the index texture. This follows
    // the data for all horizontal bands, so we have to add bandMax.y + 1.
    uint2 vbandData = bandData.read(uint2(glyphLoc.x + bandMax.y + 1 + bandIndex.x, glyphLoc.y)).xy;
    int2 vbandLoc = CalcBandLoc(glyphLoc, vbandData.y);

    for (curveIndex = 0; curveIndex < int(vbandData.x); curveIndex++) {
        int2 curveLoc = int2(bandData.read(uint2(vbandLoc.x + curveIndex, vbandLoc.y)).xy);

        float4 p12 = curveData.read(uint2(curveLoc)).xyzw - float4(renderCoord, renderCoord);
        float2 p3 = curveData.read(uint2(curveLoc.x + 1, curveLoc.y)).xy - renderCoord;

        if (max(max(p12.y, p12.w), p3.y) * pixelsPerEm.y < -0.5) {
            break;
        }

        uint code = CalcRootCode(p12.x, p12.z, p3.x);
        if (code != 0U) {
            float2 r = SolveVertPoly(p12, p3) * pixelsPerEm.y;

            if ((code & 1U) != 0U) {
                ycov -= saturate(r.x + 0.5);
                ywgt = max(ywgt, saturate(1.0 - abs(r.x) * 2.0));
            }

            if (code > 1U) {
                ycov += saturate(r.y + 0.5);
                ywgt = max(ywgt, saturate(1.0 - abs(r.y) * 2.0));
            }
        }
    }

    return CalcCoverage(xcov, ycov, xwgt, ywgt, glyphData.w);
}

vertex SlugVaryings slugVertexMain(SlugVertexInput in [[stage_in]],
                                   constant SlugParams &params [[buffer(SlugBufferIndexParams)]])
{
    float2 p;
    SlugVaryings out;
    float2 cornerMix = in.corner * 0.5 + 0.5;
    float2 objectPos = mix(in.objectBounds.xy, in.objectBounds.zw, cornerMix);
    float2 emPos = mix(in.emBounds.xy, in.emBounds.zw, cornerMix);
    float4 pos = float4(objectPos, in.corner);
    float4 tex = float4(emPos, in.texMeta.xy);
    float4 jac = float4(1.0, 0.0, 0.0, 1.0);

    // Apply dynamic dilation to vertex position. Returns new em-space sample position.
    out.texcoord = SlugDilate(pos,
                              tex,
                              jac,
                              params.slug_matrix[0],
                              params.slug_matrix[1],
                              params.slug_matrix[3],
                              params.slug_viewport.xy,
                              p);

    // Apply MVP matrix to dilated vertex position.
    out.position.x = p.x * params.slug_matrix[0].x + p.y * params.slug_matrix[0].y + params.slug_matrix[0].w;
    out.position.y = p.x * params.slug_matrix[1].x + p.y * params.slug_matrix[1].y + params.slug_matrix[1].w;
    out.position.z = p.x * params.slug_matrix[2].x + p.y * params.slug_matrix[2].y + params.slug_matrix[2].w;
    out.position.w = p.x * params.slug_matrix[3].x + p.y * params.slug_matrix[3].y + params.slug_matrix[3].w;

    // Unpack or pass through remaining vertex data.
    SlugUnpack(tex, in.bnd, out.banding, out.glyph);
    out.color = in.col;
    return out;
}

fragment float4 slugFragmentMain(SlugVaryings in [[stage_in]],
                                 texture2d<float, access::read> curveTexture [[texture(SlugTextureIndexCurve)]],
                                 texture2d<uint, access::read> bandTexture [[texture(SlugTextureIndexBand)]])
{
    float coverage = SlugRender(curveTexture, bandTexture, in.texcoord, in.banding, in.glyph);
    return in.color * coverage;
}
