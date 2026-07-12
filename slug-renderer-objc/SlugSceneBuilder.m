#import "SlugSceneBuilder.h"
#import "SlugPackedScene.h"
#import <CoreText/CoreText.h>
#import <float.h>
#import <math.h>
#import <stddef.h>
#import <stdint.h>
#import <string.h>

NSString * const SlugRendererErrorDomain = @"com.tirlarim.slug-renderer";
NSString * const SlugDefaultText = @"hello world !";
NSString * const SlugDefaultFontName = @"Helvetica-Bold";

typedef struct {
    simd_float2 p1;
    simd_float2 p2;
    simd_float2 p3;
} SlugCurve;

static inline float SlugPackUIntAsFloat(uint32_t value) {
    float result;
    memcpy(&result, &value, sizeof(result));
    return result;
}

static inline simd_uint2 SlugLinearToTexelCoord(NSUInteger index, NSUInteger width) {
    return (simd_uint2){(uint32_t)(index % width), (uint32_t)(index / width)};
}

static inline uint32_t SlugPackGlyphLocation(uint32_t x, uint32_t y) {
    NSCAssert(x <= UINT16_MAX && y <= UINT16_MAX,
              @"Glyph texture location exceeds packed 16-bit coordinates");
    return (x & 0xFFFFU) | ((y & 0xFFFFU) << 16U);
}

static inline uint32_t SlugPackBandInfo(uint32_t maxX, uint32_t maxY, BOOL evenOddFlag) {
    NSCAssert(maxX <= UINT8_MAX && maxY <= UINT8_MAX,
              @"Band maximum exceeds packed 8-bit indexes");
    uint32_t evenOddBits = evenOddFlag ? 0x1000U : 0U;
    return (maxX & 0xFFU) | evenOddBits | ((maxY & 0xFFU) << 16U);
}

static inline BOOL SlugIsFiniteFloat2(simd_float2 value) {
    return isfinite(value.x) && isfinite(value.y);
}

static inline NSValue *SlugCurveValue(SlugCurve curve) {
    float components[6] = {
        curve.p1.x, curve.p1.y,
        curve.p2.x, curve.p2.y,
        curve.p3.x, curve.p3.y,
    };
    return [NSValue valueWithBytes:components objCType:@encode(float[6])];
}

static inline SlugCurve SlugCurveFromValue(NSValue *value) {
    float components[6];
    [value getValue:components size:sizeof(components)];
    return (SlugCurve){
        .p1 = {components[0], components[1]},
        .p2 = {components[2], components[3]},
        .p3 = {components[4], components[5]},
    };
}

static inline NSValue *SlugFloat2Value(simd_float2 value) {
    float components[2] = {value.x, value.y};
    return [NSValue valueWithBytes:components objCType:@encode(float[2])];
}

static inline simd_float2 SlugFloat2FromValue(NSValue *value) {
    float components[2];
    [value getValue:components size:sizeof(components)];
    return (simd_float2){components[0], components[1]};
}

static inline NSValue *SlugFloat4Value(simd_float4 value) {
    float components[4] = {value.x, value.y, value.z, value.w};
    return [NSValue valueWithBytes:components objCType:@encode(float[4])];
}

static inline simd_float4 SlugFloat4FromValue(NSValue *value) {
    float components[4];
    [value getValue:components size:sizeof(components)];
    return (simd_float4){components[0], components[1], components[2], components[3]};
}

static inline NSValue *SlugUInt2Value(simd_uint2 value) {
    uint32_t components[2] = {value.x, value.y};
    return [NSValue valueWithBytes:components objCType:@encode(uint32_t[2])];
}

static inline simd_uint2 SlugUInt2FromValue(NSValue *value) {
    uint32_t components[2];
    [value getValue:components size:sizeof(components)];
    return (simd_uint2){components[0], components[1]};
}

static SlugCurve SlugLineCurve(simd_float2 a, simd_float2 b) {
    SlugCurve curve;
    curve.p1 = a;
    curve.p2 = (a + b) * 0.5f;
    curve.p3 = b;
    return curve;
}

typedef struct {
    __unsafe_unretained NSMutableArray<NSValue *> *curves;
    simd_float2 currentPoint;
    simd_float2 contourStart;
    BOOL hasCurrentPoint;
    BOOL hasContourStart;
} SlugPathBuilderState;

static inline simd_float2 SlugPointToFloat2(CGPoint point) {
    return (simd_float2){(float)point.x, (float)point.y};
}

static inline simd_float2 SlugEvaluateCubic(simd_float2 p0, simd_float2 p1, simd_float2 p2, simd_float2 p3, float t) {
    float u = 1.0f - t;
    float uu = u * u;
    float tt = t * t;
    float uuu = uu * u;
    float ttt = tt * t;
    return uuu * p0 + 3.0f * uu * t * p1 + 3.0f * u * tt * p2 + ttt * p3;
}

static inline float SlugDistance(simd_float2 a, simd_float2 b) {
    return simd_distance(a, b);
}

static void SlugAppendCubicAsQuadratics(NSMutableArray<NSValue *> *curves,
                                        simd_float2 p0,
                                        simd_float2 p1,
                                        simd_float2 p2,
                                        simd_float2 p3) {
    float roughLength = SlugDistance(p0, p1) + SlugDistance(p1, p2) + SlugDistance(p2, p3);
    NSUInteger segments = (NSUInteger)ceilf(fmaxf(4.0f, fminf(18.0f, roughLength * 6.0f)));

    for (NSUInteger i = 0; i < segments; ++i) {
        float t0 = (float)i / (float)segments;
        float t1 = (float)(i + 1) / (float)segments;
        float tm = (t0 + t1) * 0.5f;

        simd_float2 a = SlugEvaluateCubic(p0, p1, p2, p3, t0);
        simd_float2 b = SlugEvaluateCubic(p0, p1, p2, p3, t1);
        simd_float2 m = SlugEvaluateCubic(p0, p1, p2, p3, tm);
        simd_float2 q = 2.0f * m - 0.5f * (a + b);

        SlugCurve curve;
        curve.p1 = a;
        curve.p2 = q;
        curve.p3 = b;
        [curves addObject:SlugCurveValue(curve)];
    }
}

static void SlugPathElementApplier(void *info, const CGPathElement *element) {
    SlugPathBuilderState *state = (SlugPathBuilderState *)info;
    if (state == NULL || element == NULL) {
        return;
    }

    switch (element->type) {
        case kCGPathElementMoveToPoint: {
            simd_float2 point = SlugPointToFloat2(element->points[0]);
            state->currentPoint = point;
            state->contourStart = point;
            state->hasCurrentPoint = YES;
            state->hasContourStart = YES;
            break;
        }
        case kCGPathElementAddLineToPoint: {
            if (!state->hasCurrentPoint) {
                break;
            }
            simd_float2 endPoint = SlugPointToFloat2(element->points[0]);
            [state->curves addObject:SlugCurveValue(SlugLineCurve(state->currentPoint, endPoint))];
            state->currentPoint = endPoint;
            break;
        }
        case kCGPathElementAddQuadCurveToPoint: {
            if (!state->hasCurrentPoint) {
                break;
            }
            SlugCurve curve;
            curve.p1 = state->currentPoint;
            curve.p2 = SlugPointToFloat2(element->points[0]);
            curve.p3 = SlugPointToFloat2(element->points[1]);
            [state->curves addObject:SlugCurveValue(curve)];
            state->currentPoint = curve.p3;
            break;
        }
        case kCGPathElementAddCurveToPoint: {
            if (!state->hasCurrentPoint) {
                break;
            }
            simd_float2 c1 = SlugPointToFloat2(element->points[0]);
            simd_float2 c2 = SlugPointToFloat2(element->points[1]);
            simd_float2 endPoint = SlugPointToFloat2(element->points[2]);
            SlugAppendCubicAsQuadratics(state->curves, state->currentPoint, c1, c2, endPoint);
            state->currentPoint = endPoint;
            break;
        }
        case kCGPathElementCloseSubpath: {
            if (state->hasCurrentPoint && state->hasContourStart) {
                simd_float2 endPoint = state->contourStart;
                if (SlugDistance(state->currentPoint, endPoint) > FLT_EPSILON) {
                    [state->curves addObject:SlugCurveValue(SlugLineCurve(state->currentPoint, endPoint))];
                }
                state->currentPoint = endPoint;
            }
            break;
        }
    }
}

static NSArray<NSValue *> *SlugCurvesForGlyph(CTFontRef font, CGGlyph glyph) {
    if (font == NULL) {
        return @[];
    }

    CGPathRef glyphPath = CTFontCreatePathForGlyph(font, glyph, NULL);
    if (glyphPath == NULL) {
        return @[];
    }

    NSMutableArray<NSValue *> *curves = [NSMutableArray array];
    SlugPathBuilderState state = {
        .curves = curves,
        .currentPoint = (simd_float2){0.0f, 0.0f},
        .contourStart = (simd_float2){0.0f, 0.0f},
        .hasCurrentPoint = NO,
        .hasContourStart = NO,
    };
    CGPathApply(glyphPath, &state, SlugPathElementApplier);
    CGPathRelease(glyphPath);
    return curves;
}

static CTFontRef SlugCreateSceneFont(NSString *fontName) {
    NSString *resolvedName = (fontName.length > 0) ? fontName : SlugDefaultFontName;
    CTFontRef font = CTFontCreateWithName((__bridge CFStringRef)resolvedName, 1.0, NULL);
    if (font != NULL) {
        return font;
    }
    return CTFontCreateWithName((__bridge CFStringRef)SlugDefaultFontName, 1.0, NULL);
}

static NSArray<NSDictionary<NSString *, NSNumber *> *> *SlugShapeGlyphRunsForLine(NSString *lineText, CTFontRef font) {
    if (lineText.length == 0 || font == NULL) {
        return @[];
    }

    NSDictionary<NSAttributedStringKey, id> *attributes = @{
        (__bridge NSAttributedStringKey)kCTFontAttributeName: (__bridge id)font,
    };
    NSAttributedString *attributedText = [[NSAttributedString alloc] initWithString:lineText attributes:attributes];
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)attributedText);
    if (line == NULL) {
        return @[];
    }

    NSMutableArray<NSDictionary<NSString *, NSNumber *> *> *layout = [NSMutableArray array];
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    CFIndex runCount = CFArrayGetCount(runs);
    for (CFIndex runIndex = 0; runIndex < runCount; ++runIndex) {
        CTRunRef run = (CTRunRef)CFArrayGetValueAtIndex(runs, runIndex);
        CFIndex glyphCount = CTRunGetGlyphCount(run);
        if (glyphCount <= 0) {
            continue;
        }

        CGGlyph *glyphs = calloc((size_t)glyphCount, sizeof(CGGlyph));
        CGSize *advances = calloc((size_t)glyphCount, sizeof(CGSize));
        if (glyphs == NULL || advances == NULL) {
            free(glyphs);
            free(advances);
            continue;
        }

        CTRunGetGlyphs(run, CFRangeMake(0, glyphCount), glyphs);
        CTRunGetAdvances(run, CFRangeMake(0, glyphCount), advances);

        for (CFIndex glyphIndex = 0; glyphIndex < glyphCount; ++glyphIndex) {
            [layout addObject:@{
                @"glyph": @((uint32_t)glyphs[glyphIndex]),
                @"advance": @((float)advances[glyphIndex].width),
            }];
        }

        free(glyphs);
        free(advances);
    }

    CFRelease(line);
    return layout;
}

static NSArray<NSString *> *SlugSplitLines(NSString *text) {
    if (text.length == 0) {
        return @[];
    }

    NSString *normalized = [text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    normalized = [normalized stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    return [normalized componentsSeparatedByString:@"\n"];
}

static SlugPackedScene *SlugMakeEmptyScene(void) {
    SlugPackedScene *scene = [SlugPackedScene new];
    scene.verticesData = [NSMutableData data];
    scene.curveTextureWidth = 1;
    scene.curveTextureHeight = 1;
    scene.curveTexelsData = [NSMutableData dataWithLength:sizeof(simd_half4)];
    scene.bandTextureWidth = 4096;
    scene.bandTextureHeight = 1;
    scene.bandTexelsData = [NSMutableData dataWithLength:sizeof(simd_ushort2)];
    scene.boundsMin = (simd_float2){0.0f, 0.0f};
    scene.boundsMax = (simd_float2){1.0f, 1.0f};
    scene.glyphCount = 0;
    return scene;
}

static void SlugGlyphBounds(NSArray<NSValue *> *curves, simd_float2 *outMin, simd_float2 *outMax) {
    simd_float2 minPoint = {FLT_MAX, FLT_MAX};
    simd_float2 maxPoint = {-FLT_MAX, -FLT_MAX};

    for (NSValue *curveValue in curves) {
        SlugCurve curve = SlugCurveFromValue(curveValue);
        simd_float2 points[3] = {curve.p1, curve.p2, curve.p3};
        for (NSUInteger i = 0; i < 3; ++i) {
            minPoint.x = fminf(minPoint.x, points[i].x);
            minPoint.y = fminf(minPoint.y, points[i].y);
            maxPoint.x = fmaxf(maxPoint.x, points[i].x);
            maxPoint.y = fmaxf(maxPoint.y, points[i].y);
        }
    }

    if (!SlugIsFiniteFloat2(minPoint) || !SlugIsFiniteFloat2(maxPoint)) {
        minPoint = (simd_float2){0.0f, 0.0f};
        maxPoint = (simd_float2){1.0f, 1.0f};
    }

    *outMin = minPoint;
    *outMax = maxPoint;
}

SlugPackedScene *SlugBuildScene(NSString *text, NSString *fontName) {
    CTFontRef font = SlugCreateSceneFont(fontName);
    NSArray<NSString *> *lines = SlugSplitLines(text);
    NSMutableArray<NSDictionary<NSString *, NSNumber *> *> *layout = [NSMutableArray array];
    for (NSUInteger lineIndex = 0; lineIndex < lines.count; ++lineIndex) {
        NSArray<NSDictionary<NSString *, NSNumber *> *> *lineLayout = SlugShapeGlyphRunsForLine(lines[lineIndex], font);
        for (NSDictionary<NSString *, NSNumber *> *entry in lineLayout) {
            [layout addObject:@{
                @"glyph": entry[@"glyph"],
                @"advance": entry[@"advance"],
                @"line": @((NSInteger)lineIndex),
            }];
        }
    }

    if (layout.count == 0) {
        if (font != NULL) {
            CFRelease(font);
        }
        return SlugMakeEmptyScene();
    }

    float ascent = (font != NULL) ? (float)CTFontGetAscent(font) : 0.8f;
    float descent = (font != NULL) ? (float)CTFontGetDescent(font) : 0.2f;
    float leading = (font != NULL) ? (float)CTFontGetLeading(font) : 0.0f;
    float baseLineHeight = fmaxf(ascent + descent, 1.0f);
    float lineAdvance = baseLineHeight + ((leading > 0.0f) ? leading : baseLineHeight * 0.2f);

    simd_float4 textColor = {0.97f, 0.98f, 1.0f, 1.0f};
    NSMutableOrderedSet<NSNumber *> *uniqueGlyphs = [[NSMutableOrderedSet alloc] init];
    for (NSDictionary<NSString *, NSNumber *> *entry in layout) {
        [uniqueGlyphs addObject:entry[@"glyph"]];
    }

    NSMutableDictionary<NSNumber *, NSDictionary *> *glyphDefinitions = [NSMutableDictionary dictionary];
    NSUInteger totalCurveTexels = 0;
    for (NSNumber *glyphNumber in uniqueGlyphs) {
        CGGlyph glyph = (CGGlyph)glyphNumber.unsignedIntValue;
        NSArray<NSValue *> *curves = SlugCurvesForGlyph(font, glyph);
        if (curves.count == 0) {
            continue;
        }
        totalCurveTexels += curves.count * 2;
        glyphDefinitions[glyphNumber] = @{
            @"curves": curves,
            @"color": SlugFloat4Value(textColor),
        };
    }

    if (font != NULL) {
        CFRelease(font);
    }

    if (glyphDefinitions.count == 0) {
        return SlugMakeEmptyScene();
    }

    SlugPackedScene *scene = [SlugPackedScene new];

    scene.curveTextureWidth = MIN(4096, MAX(64, totalCurveTexels));
    scene.curveTextureHeight = MAX(1, (totalCurveTexels + scene.curveTextureWidth - 1) / scene.curveTextureWidth);
    scene.curveTexelsData = [NSMutableData dataWithLength:scene.curveTextureWidth * scene.curveTextureHeight * sizeof(simd_half4)];
    simd_half4 *curveTexels = (simd_half4 *)scene.curveTexelsData.mutableBytes;

    scene.bandTextureWidth = 4096;
    NSMutableArray<NSValue *> *bandEntries = [NSMutableArray array];

    NSMutableDictionary<NSNumber *, NSDictionary *> *glyphMap = [NSMutableDictionary dictionary];
    NSUInteger curveWriteIndex = 0;

    for (NSNumber *glyphNumber in uniqueGlyphs) {
        NSDictionary *definition = glyphDefinitions[glyphNumber];
        if (definition == nil) {
            continue;
        }
        NSArray<NSValue *> *curves = definition[@"curves"];

        simd_float2 boundsMin;
        simd_float2 boundsMax;
        SlugGlyphBounds(curves, &boundsMin, &boundsMax);

        NSMutableArray<NSValue *> *curveLocations = [NSMutableArray arrayWithCapacity:curves.count];
        for (NSValue *curveValue in curves) {
            SlugCurve curve = SlugCurveFromValue(curveValue);

            simd_uint2 curveLoc = SlugLinearToTexelCoord(curveWriteIndex, scene.curveTextureWidth);
            [curveLocations addObject:SlugUInt2Value(curveLoc)];

            curveTexels[curveWriteIndex] = (simd_half4){curve.p1.x, curve.p1.y, curve.p2.x, curve.p2.y};
            curveTexels[curveWriteIndex + 1] = (simd_half4){curve.p3.x, curve.p3.y, 0.0f, 0.0f};
            curveWriteIndex += 2;
        }

        NSUInteger glyphStartIndex = bandEntries.count;
        simd_uint2 glyphStartCoord = SlugLinearToTexelCoord(glyphStartIndex, scene.bandTextureWidth);

        uint32_t curveCount = (uint32_t)curveLocations.count;
        uint32_t horizontalListOffset = 2;
        uint32_t verticalListOffset = horizontalListOffset + curveCount;

        [bandEntries addObject:SlugUInt2Value((simd_uint2){curveCount, horizontalListOffset})];
        [bandEntries addObject:SlugUInt2Value((simd_uint2){curveCount, verticalListOffset})];

        NSMutableArray<NSNumber *> *horizontalOrder = [NSMutableArray arrayWithCapacity:curves.count];
        for (NSUInteger i = 0; i < curves.count; ++i) {
            [horizontalOrder addObject:@(i)];
        }
        [horizontalOrder sortUsingComparator:^NSComparisonResult(NSNumber *lhs, NSNumber *rhs) {
            SlugCurve l = SlugCurveFromValue(curves[(NSUInteger)lhs.unsignedIntegerValue]);
            SlugCurve r = SlugCurveFromValue(curves[(NSUInteger)rhs.unsignedIntegerValue]);
            float lmax = fmaxf(fmaxf(l.p1.x, l.p2.x), l.p3.x);
            float rmax = fmaxf(fmaxf(r.p1.x, r.p2.x), r.p3.x);
            if (lmax > rmax) return NSOrderedAscending;
            if (lmax < rmax) return NSOrderedDescending;
            return NSOrderedSame;
        }];
        for (NSNumber *indexNumber in horizontalOrder) {
            NSUInteger index = indexNumber.unsignedIntegerValue;
            [bandEntries addObject:curveLocations[index]];
        }

        NSMutableArray<NSNumber *> *verticalOrder = [NSMutableArray arrayWithCapacity:curves.count];
        for (NSUInteger i = 0; i < curves.count; ++i) {
            [verticalOrder addObject:@(i)];
        }
        [verticalOrder sortUsingComparator:^NSComparisonResult(NSNumber *lhs, NSNumber *rhs) {
            SlugCurve l = SlugCurveFromValue(curves[(NSUInteger)lhs.unsignedIntegerValue]);
            SlugCurve r = SlugCurveFromValue(curves[(NSUInteger)rhs.unsignedIntegerValue]);
            float lmax = fmaxf(fmaxf(l.p1.y, l.p2.y), l.p3.y);
            float rmax = fmaxf(fmaxf(r.p1.y, r.p2.y), r.p3.y);
            if (lmax > rmax) return NSOrderedAscending;
            if (lmax < rmax) return NSOrderedDescending;
            return NSOrderedSame;
        }];
        for (NSNumber *indexNumber in verticalOrder) {
            NSUInteger index = indexNumber.unsignedIntegerValue;
            [bandEntries addObject:curveLocations[index]];
        }

        glyphMap[glyphNumber] = @{
            @"texLocationBits": @(SlugPackGlyphLocation(glyphStartCoord.x, glyphStartCoord.y)),
            @"texBandBits": @(SlugPackBandInfo(0, 0, NO)),
            @"bandTransform": SlugFloat4Value((simd_float4){0.0f, 0.0f, 0.0f, 0.0f}),
            @"boundsMin": SlugFloat2Value(boundsMin),
            @"boundsMax": SlugFloat2Value(boundsMax),
            @"color": definition[@"color"],
        };
    }

    scene.bandTextureHeight = MAX(1, (bandEntries.count + scene.bandTextureWidth - 1) / scene.bandTextureWidth);
    scene.bandTexelsData = [NSMutableData dataWithLength:scene.bandTextureWidth * scene.bandTextureHeight * sizeof(simd_ushort2)];
    simd_ushort2 *bandTexels = (simd_ushort2 *)scene.bandTexelsData.mutableBytes;
    for (NSUInteger i = 0; i < bandEntries.count; ++i) {
        simd_uint2 value = SlugUInt2FromValue(bandEntries[i]);
        NSCAssert(value.x <= UINT16_MAX && value.y <= UINT16_MAX,
                  @"Band texture value exceeds RG16Uint capacity");
        bandTexels[i] = (simd_ushort2){(uint16_t)value.x, (uint16_t)value.y};
    }

    scene.verticesData = [NSMutableData data];
    float penX = 0.0f;
    NSInteger currentLine = NSIntegerMin;
    float lineBaseY = 0.0f;
    simd_float2 boundsMin = {FLT_MAX, FLT_MAX};
    simd_float2 boundsMax = {-FLT_MAX, -FLT_MAX};

    for (NSDictionary<NSString *, NSNumber *> *entry in layout) {
        NSNumber *glyphNumber = entry[@"glyph"];
        NSDictionary *glyph = glyphMap[glyphNumber];
        float advance = entry[@"advance"].floatValue;
        NSInteger lineIndex = entry[@"line"].integerValue;

        if (lineIndex != currentLine) {
            currentLine = lineIndex;
            penX = 0.0f;
            lineBaseY = -(float)lineIndex * lineAdvance;
        }

        if (glyph == nil) {
            penX += advance;
            continue;
        }

        simd_float2 localMin = SlugFloat2FromValue(glyph[@"boundsMin"]);
        simd_float2 localMax = SlugFloat2FromValue(glyph[@"boundsMax"]);

        simd_float2 glyphMin = {penX + localMin.x, lineBaseY + localMin.y};
        simd_float2 glyphMax = {penX + localMax.x, lineBaseY + localMax.y};

        boundsMin.x = fminf(boundsMin.x, glyphMin.x);
        boundsMin.y = fminf(boundsMin.y, glyphMin.y);
        boundsMax.x = fmaxf(boundsMax.x, glyphMax.x);
        boundsMax.y = fmaxf(boundsMax.y, glyphMax.y);

        uint32_t texLocationBits = (uint32_t)[glyph[@"texLocationBits"] unsignedIntValue];
        uint32_t texBandBits = (uint32_t)[glyph[@"texBandBits"] unsignedIntValue];
        simd_float4 bandTransform = SlugFloat4FromValue(glyph[@"bandTransform"]);
        simd_float4 color = SlugFloat4FromValue(glyph[@"color"]);

        float texZ = SlugPackUIntAsFloat(texLocationBits);
        float texW = SlugPackUIntAsFloat(texBandBits);
        SlugGlyphInstance instance = (SlugGlyphInstance){
            .objectBounds = (simd_float4){glyphMin.x, glyphMin.y, glyphMax.x, glyphMax.y},
            .emBounds = (simd_float4){localMin.x, localMin.y, localMax.x, localMax.y},
            .texMeta = (simd_float4){texZ, texW, 0.0f, 0.0f},
            .bnd = bandTransform,
            .col = color,
        };
        [scene.verticesData appendBytes:&instance length:sizeof(instance)];
        penX += advance;
    }

    if (!SlugIsFiniteFloat2(boundsMin) || !SlugIsFiniteFloat2(boundsMax)) {
        boundsMin = (simd_float2){0.0f, 0.0f};
        boundsMax = (simd_float2){1.0f, 1.0f};
    }

    scene.glyphCount = scene.verticesData.length / sizeof(SlugGlyphInstance);
    scene.boundsMin = boundsMin;
    scene.boundsMax = boundsMax;

    return scene;
}

MTLVertexDescriptor *SlugMakeVertexDescriptor(void) {
    MTLVertexDescriptor *vertexDescriptor = [[MTLVertexDescriptor alloc] init];
    vertexDescriptor.attributes[SlugVertexAttributeCorner].format = MTLVertexFormatFloat2;
    vertexDescriptor.attributes[SlugVertexAttributeCorner].offset = offsetof(SlugQuadVertex, corner);
    vertexDescriptor.attributes[SlugVertexAttributeCorner].bufferIndex = SlugBufferIndexQuadVertices;

    vertexDescriptor.attributes[SlugVertexAttributeObjectBounds].format = MTLVertexFormatFloat4;
    vertexDescriptor.attributes[SlugVertexAttributeObjectBounds].offset = offsetof(SlugGlyphInstance, objectBounds);
    vertexDescriptor.attributes[SlugVertexAttributeObjectBounds].bufferIndex = SlugBufferIndexGlyphInstances;

    vertexDescriptor.attributes[SlugVertexAttributeEmBounds].format = MTLVertexFormatFloat4;
    vertexDescriptor.attributes[SlugVertexAttributeEmBounds].offset = offsetof(SlugGlyphInstance, emBounds);
    vertexDescriptor.attributes[SlugVertexAttributeEmBounds].bufferIndex = SlugBufferIndexGlyphInstances;

    vertexDescriptor.attributes[SlugVertexAttributeTexMeta].format = MTLVertexFormatFloat4;
    vertexDescriptor.attributes[SlugVertexAttributeTexMeta].offset = offsetof(SlugGlyphInstance, texMeta);
    vertexDescriptor.attributes[SlugVertexAttributeTexMeta].bufferIndex = SlugBufferIndexGlyphInstances;

    vertexDescriptor.attributes[SlugVertexAttributeBand].format = MTLVertexFormatFloat4;
    vertexDescriptor.attributes[SlugVertexAttributeBand].offset = offsetof(SlugGlyphInstance, bnd);
    vertexDescriptor.attributes[SlugVertexAttributeBand].bufferIndex = SlugBufferIndexGlyphInstances;

    vertexDescriptor.attributes[SlugVertexAttributeColor].format = MTLVertexFormatFloat4;
    vertexDescriptor.attributes[SlugVertexAttributeColor].offset = offsetof(SlugGlyphInstance, col);
    vertexDescriptor.attributes[SlugVertexAttributeColor].bufferIndex = SlugBufferIndexGlyphInstances;

    vertexDescriptor.layouts[SlugBufferIndexQuadVertices].stride = sizeof(SlugQuadVertex);
    vertexDescriptor.layouts[SlugBufferIndexQuadVertices].stepFunction = MTLVertexStepFunctionPerVertex;
    vertexDescriptor.layouts[SlugBufferIndexQuadVertices].stepRate = 1;

    vertexDescriptor.layouts[SlugBufferIndexGlyphInstances].stride = sizeof(SlugGlyphInstance);
    vertexDescriptor.layouts[SlugBufferIndexGlyphInstances].stepFunction = MTLVertexStepFunctionPerInstance;
    vertexDescriptor.layouts[SlugBufferIndexGlyphInstances].stepRate = 1;
    return vertexDescriptor;
}

MTLRenderPipelineDescriptor *SlugMakePipelineDescriptor(id<MTLFunction> vertexFunction,
                                                        id<MTLFunction> fragmentFunction,
                                                        MTLPixelFormat colorPixelFormat) {
    MTLRenderPipelineDescriptor *descriptor = [[MTLRenderPipelineDescriptor alloc] init];
    descriptor.label = @"SlugTextPipeline";
    descriptor.vertexFunction = vertexFunction;
    descriptor.fragmentFunction = fragmentFunction;
    descriptor.vertexDescriptor = SlugMakeVertexDescriptor();
    descriptor.colorAttachments[0].pixelFormat = colorPixelFormat;

    MTLRenderPipelineColorAttachmentDescriptor *colorAttachment = descriptor.colorAttachments[0];
    colorAttachment.blendingEnabled = YES;
    colorAttachment.rgbBlendOperation = MTLBlendOperationAdd;
    colorAttachment.alphaBlendOperation = MTLBlendOperationAdd;
    colorAttachment.sourceRGBBlendFactor = MTLBlendFactorOne;
    colorAttachment.destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    colorAttachment.sourceAlphaBlendFactor = MTLBlendFactorOne;
    colorAttachment.destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;

    return descriptor;
}
