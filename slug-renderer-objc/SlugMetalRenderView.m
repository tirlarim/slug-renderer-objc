#import "SlugMetalRenderView.h"
#import <CoreText/CoreText.h>
#import <float.h>
#import <math.h>

static NSString * const SlugRendererErrorDomain = @"com.tirlarim.slug-renderer";
static NSString * const SlugDefaultText = @"\n\
Lorem ipsum dolor sit amet, consectetur adipiscing elit. In non urna sapien.\nEtiam semper vehicula purus, quis blandit lorem vehicula nec. In gravida sem sem. \nNullam luctus iaculis ex, at efficitur nunc venenatis quis.\nProin vehicula dui ipsum, in convallis turpis tincidunt vestibulum. Aenean a laoreet leo. \nCras eget ante vitae enim facilisis porttitor at ut nisi. Morbi at maximus ante, a rutrum ex.\nQuisque hendrerit enim quis urna accumsan varius. Aenean dui libero, mollis ac dignissim et, tempor a tortor. \nDonec ut congue nulla, in bibendum dui.\nQuisque est lectus, cursus quis interdum at, condimentum at velit. \nSed nisi nisl, scelerisque non nunc at, venenatis rutrum ante.\n\
\n\
Nunc eu dapibus ex. Sed ornare ut nulla non hendrerit. Quisque sagittis at arcu nec viverra.\nVivamus eget porttitor elit. Phasellus commodo tellus erat, sed tempor neque fermentum feugiat.\nSuspendisse pellentesque eros sit amet mauris congue, sed posuere lacus efficitur.\nUt quam augue, accumsan in lacus vitae, sollicitudin ornare lectus. \nPhasellus posuere ligula a arcu lobortis rutrum. Vestibulum vel accumsan massa.\n\
\n\
Quisque id mi quis leo mollis facilisis sit amet ac felis. Ut gravida imperdiet nunc non sodales.\nDuis sed sollicitudin mauris, ac ultricies nunc. Nunc tellus dolor, lobortis ac nisi a, imperdiet pretium elit.\nMorbi venenatis velit ac vehicula eleifend. Cras molestie nisl ac odio posuere, vitae ornare quam posuere.\nVestibulum augue massa, consequat eget ante ac, sodales auctor nulla. \nAliquam vehicula eget eros et vestibulum.\n\
\n\
Class aptent taciti sociosqu ad litora torquent per conubia nostra, per inceptos himenaeos. \nMorbi mollis mi eget euismod laoreet. Suspendisse ornare fermentum risus eget cursus. Integer id hendrerit massa.\nQuisque in volutpat diam, vel sollicitudin orci. Suspendisse potenti. Aliquam molestie risus vel elit fringilla, eget sagittis ex pulvinar.\n\
\n\
Donec mollis est urna, in sollicitudin nunc bibendum eu. Sed ultrices imperdiet urna dapibus imperdiet. \nDuis consectetur eros at tincidunt rutrum. Integer et magna justo. \nSed condimentum congue ligula, id euismod velit placerat ac. \nPellentesque quis turpis eget arcu ultricies elementum quis a leo. Morbi mattis congue lacinia.";
static NSString * const SlugDefaultFontName = @"Helvetica-Bold";

enum {
    SlugBufferIndexParams = 0,
    SlugTextureIndexCurve = 0,
    SlugTextureIndexBand = 1,
    SlugFunctionConstantEvenOdd = 0,
    SlugFunctionConstantWeight = 1,
};

typedef struct {
    float x;
    float y;
} SlugFloat2;

typedef struct {
    float x;
    float y;
    float z;
    float w;
} SlugFloat4;

typedef struct {
    uint32_t x;
    uint32_t y;
} SlugUInt2;

typedef struct {
    SlugFloat2 p1;
    SlugFloat2 p2;
    SlugFloat2 p3;
} SlugCurve;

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

@interface SlugPackedScene : NSObject
@property (nonatomic, strong) NSMutableData *verticesData;
@property (nonatomic, strong) NSMutableData *curveTexelsData;
@property (nonatomic, strong) NSMutableData *bandTexelsData;
@property (nonatomic) NSUInteger glyphCount;
@property (nonatomic) NSUInteger curveTextureWidth;
@property (nonatomic) NSUInteger curveTextureHeight;
@property (nonatomic) NSUInteger bandTextureWidth;
@property (nonatomic) NSUInteger bandTextureHeight;
@property (nonatomic) vector_float2 boundsMin;
@property (nonatomic) vector_float2 boundsMax;
@end

@implementation SlugPackedScene
@end

@interface SlugTextRendererObjC : NSObject <MTKViewDelegate>
- (nullable instancetype)initWithMTKView:(MTKView *)mtkView;
- (BOOL)updateSceneWithText:(NSString *)text fontName:(NSString *)fontName;
@end

@interface SlugMetalRenderView ()
@property (nonatomic, strong, nullable) SlugTextRendererObjC *renderer;
@property (nonatomic, readwrite) BOOL rendererReady;
@end

@implementation SlugSceneSummary

- (instancetype)initWithGlyphCount:(NSInteger)glyphCount
                       vertexCount:(NSInteger)vertexCount
                 curveTextureWidth:(NSInteger)curveTextureWidth
                curveTextureHeight:(NSInteger)curveTextureHeight
                  bandTextureWidth:(NSInteger)bandTextureWidth
                 bandTextureHeight:(NSInteger)bandTextureHeight
                         boundsMin:(vector_float2)boundsMin
                         boundsMax:(vector_float2)boundsMax {
    self = [super init];
    if (self) {
        _glyphCount = glyphCount;
        _vertexCount = vertexCount;
        _curveTextureWidth = curveTextureWidth;
        _curveTextureHeight = curveTextureHeight;
        _bandTextureWidth = bandTextureWidth;
        _bandTextureHeight = bandTextureHeight;
        _boundsMin = boundsMin;
        _boundsMax = boundsMax;
    }
    return self;
}

@end

#pragma mark - Helpers

static inline float SlugPackUIntAsFloat(uint32_t value) {
    union {
        uint32_t u;
        float f;
    } bits;
    bits.u = value;
    return bits.f;
}

static inline SlugUInt2 SlugLinearToTexelCoord(NSUInteger index, NSUInteger width) {
    SlugUInt2 result;
    result.x = (uint32_t)(index % width);
    result.y = (uint32_t)(index / width);
    return result;
}

static inline uint32_t SlugPackGlyphLocation(uint32_t x, uint32_t y) {
    return (x & 0xFFFFU) | ((y & 0xFFFFU) << 16U);
}

static inline uint32_t SlugPackBandInfo(uint32_t maxX, uint32_t maxY, BOOL evenOddFlag) {
    uint32_t evenOddBits = evenOddFlag ? 0x1000U : 0U;
    return (maxX & 0xFFU) | evenOddBits | ((maxY & 0xFFU) << 16U);
}

static inline BOOL SlugIsFiniteFloat2(SlugFloat2 value) {
    return isfinite(value.x) && isfinite(value.y);
}

static inline vector_float2 SlugFloat2ToVector(SlugFloat2 value) {
    return (vector_float2){value.x, value.y};
}

static inline vector_float4 SlugFloat4ToVector(SlugFloat4 value) {
    return (vector_float4){value.x, value.y, value.z, value.w};
}

static inline NSValue *SlugCurveValue(SlugCurve curve) {
    return [NSValue valueWithBytes:&curve objCType:@encode(SlugCurve)];
}

static inline SlugCurve SlugCurveFromValue(NSValue *value) {
    SlugCurve curve;
    [value getValue:&curve];
    return curve;
}

static inline NSValue *SlugFloat2Value(SlugFloat2 value) {
    return [NSValue valueWithBytes:&value objCType:@encode(SlugFloat2)];
}

static inline SlugFloat2 SlugFloat2FromValue(NSValue *value) {
    SlugFloat2 result;
    [value getValue:&result];
    return result;
}

static inline NSValue *SlugFloat4Value(SlugFloat4 value) {
    return [NSValue valueWithBytes:&value objCType:@encode(SlugFloat4)];
}

static inline SlugFloat4 SlugFloat4FromValue(NSValue *value) {
    SlugFloat4 result;
    [value getValue:&result];
    return result;
}

static inline NSValue *SlugUInt2Value(SlugUInt2 value) {
    return [NSValue valueWithBytes:&value objCType:@encode(SlugUInt2)];
}

static inline SlugUInt2 SlugUInt2FromValue(NSValue *value) {
    SlugUInt2 result;
    [value getValue:&result];
    return result;
}

static SlugCurve SlugLineCurve(SlugFloat2 a, SlugFloat2 b) {
    SlugCurve curve;
    curve.p1 = a;
    curve.p2 = (SlugFloat2){(a.x + b.x) * 0.5f, (a.y + b.y) * 0.5f};
    curve.p3 = b;
    return curve;
}

typedef struct {
    __unsafe_unretained NSMutableArray<NSValue *> *curves;
    SlugFloat2 currentPoint;
    SlugFloat2 contourStart;
    BOOL hasCurrentPoint;
    BOOL hasContourStart;
} SlugPathBuilderState;

static inline SlugFloat2 SlugPointToFloat2(CGPoint point) {
    return (SlugFloat2){(float)point.x, (float)point.y};
}

static inline SlugFloat2 SlugEvaluateCubic(SlugFloat2 p0, SlugFloat2 p1, SlugFloat2 p2, SlugFloat2 p3, float t) {
    float u = 1.0f - t;
    float uu = u * u;
    float tt = t * t;
    float uuu = uu * u;
    float ttt = tt * t;
    return (SlugFloat2){
        uuu * p0.x + 3.0f * uu * t * p1.x + 3.0f * u * tt * p2.x + ttt * p3.x,
        uuu * p0.y + 3.0f * uu * t * p1.y + 3.0f * u * tt * p2.y + ttt * p3.y,
    };
}

static inline float SlugDistance(SlugFloat2 a, SlugFloat2 b) {
    float dx = b.x - a.x;
    float dy = b.y - a.y;
    return sqrtf(dx * dx + dy * dy);
}

static void SlugAppendCubicAsQuadratics(NSMutableArray<NSValue *> *curves,
                                        SlugFloat2 p0,
                                        SlugFloat2 p1,
                                        SlugFloat2 p2,
                                        SlugFloat2 p3) {
    float roughLength = SlugDistance(p0, p1) + SlugDistance(p1, p2) + SlugDistance(p2, p3);
    NSUInteger segments = (NSUInteger)ceilf(fmaxf(4.0f, fminf(18.0f, roughLength * 6.0f)));

    for (NSUInteger i = 0; i < segments; ++i) {
        float t0 = (float)i / (float)segments;
        float t1 = (float)(i + 1) / (float)segments;
        float tm = (t0 + t1) * 0.5f;

        SlugFloat2 a = SlugEvaluateCubic(p0, p1, p2, p3, t0);
        SlugFloat2 b = SlugEvaluateCubic(p0, p1, p2, p3, t1);
        SlugFloat2 m = SlugEvaluateCubic(p0, p1, p2, p3, tm);
        SlugFloat2 q = (SlugFloat2){
            2.0f * m.x - 0.5f * (a.x + b.x),
            2.0f * m.y - 0.5f * (a.y + b.y),
        };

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
            SlugFloat2 point = SlugPointToFloat2(element->points[0]);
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
            SlugFloat2 endPoint = SlugPointToFloat2(element->points[0]);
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
            SlugFloat2 c1 = SlugPointToFloat2(element->points[0]);
            SlugFloat2 c2 = SlugPointToFloat2(element->points[1]);
            SlugFloat2 endPoint = SlugPointToFloat2(element->points[2]);
            SlugAppendCubicAsQuadratics(state->curves, state->currentPoint, c1, c2, endPoint);
            state->currentPoint = endPoint;
            break;
        }
        case kCGPathElementCloseSubpath: {
            if (state->hasCurrentPoint && state->hasContourStart) {
                SlugFloat2 endPoint = state->contourStart;
                if (SlugDistance(state->currentPoint, endPoint) > 0.00001f) {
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
        .currentPoint = (SlugFloat2){0.0f, 0.0f},
        .contourStart = (SlugFloat2){0.0f, 0.0f},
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
    scene.curveTexelsData = [NSMutableData dataWithLength:sizeof(vector_float4)];
    scene.bandTextureWidth = 4096;
    scene.bandTextureHeight = 1;
    scene.bandTexelsData = [NSMutableData dataWithLength:sizeof(vector_uint2)];
    scene.boundsMin = (vector_float2){0.0f, 0.0f};
    scene.boundsMax = (vector_float2){1.0f, 1.0f};
    scene.glyphCount = 0;
    return scene;
}

static void SlugGlyphBounds(NSArray<NSValue *> *curves, SlugFloat2 *outMin, SlugFloat2 *outMax) {
    SlugFloat2 minPoint = {FLT_MAX, FLT_MAX};
    SlugFloat2 maxPoint = {-FLT_MAX, -FLT_MAX};

    for (NSValue *curveValue in curves) {
        SlugCurve curve = SlugCurveFromValue(curveValue);
        SlugFloat2 points[3] = {curve.p1, curve.p2, curve.p3};
        for (NSUInteger i = 0; i < 3; ++i) {
            minPoint.x = fminf(minPoint.x, points[i].x);
            minPoint.y = fminf(minPoint.y, points[i].y);
            maxPoint.x = fmaxf(maxPoint.x, points[i].x);
            maxPoint.y = fmaxf(maxPoint.y, points[i].y);
        }
    }

    if (!SlugIsFiniteFloat2(minPoint) || !SlugIsFiniteFloat2(maxPoint)) {
        minPoint = (SlugFloat2){0.0f, 0.0f};
        maxPoint = (SlugFloat2){1.0f, 1.0f};
    }

    *outMin = minPoint;
    *outMax = maxPoint;
}

static SlugPackedScene *SlugBuildScene(NSString *text, NSString *fontName) {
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

    SlugFloat4 textColor = {0.97f, 0.98f, 1.0f, 1.0f};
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
    scene.curveTexelsData = [NSMutableData dataWithLength:scene.curveTextureWidth * scene.curveTextureHeight * sizeof(vector_float4)];
    vector_float4 *curveTexels = (vector_float4 *)scene.curveTexelsData.mutableBytes;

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

        SlugFloat2 boundsMin;
        SlugFloat2 boundsMax;
        SlugGlyphBounds(curves, &boundsMin, &boundsMax);

        NSMutableArray<NSValue *> *curveLocations = [NSMutableArray arrayWithCapacity:curves.count];
        for (NSValue *curveValue in curves) {
            SlugCurve curve = SlugCurveFromValue(curveValue);

            SlugUInt2 curveLoc = SlugLinearToTexelCoord(curveWriteIndex, scene.curveTextureWidth);
            [curveLocations addObject:SlugUInt2Value(curveLoc)];

            curveTexels[curveWriteIndex] = (vector_float4){curve.p1.x, curve.p1.y, curve.p2.x, curve.p2.y};
            curveTexels[curveWriteIndex + 1] = (vector_float4){curve.p3.x, curve.p3.y, 0.0f, 0.0f};
            curveWriteIndex += 2;
        }

        NSUInteger glyphStartIndex = bandEntries.count;
        SlugUInt2 glyphStartCoord = SlugLinearToTexelCoord(glyphStartIndex, scene.bandTextureWidth);

        uint32_t curveCount = (uint32_t)curveLocations.count;
        uint32_t horizontalListOffset = 2;
        uint32_t verticalListOffset = horizontalListOffset + curveCount;

        [bandEntries addObject:SlugUInt2Value((SlugUInt2){curveCount, horizontalListOffset})];
        [bandEntries addObject:SlugUInt2Value((SlugUInt2){curveCount, verticalListOffset})];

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
            @"bandTransform": SlugFloat4Value((SlugFloat4){0.0f, 0.0f, 0.0f, 0.0f}),
            @"boundsMin": SlugFloat2Value(boundsMin),
            @"boundsMax": SlugFloat2Value(boundsMax),
            @"color": definition[@"color"],
        };
    }

    scene.bandTextureHeight = MAX(1, (bandEntries.count + scene.bandTextureWidth - 1) / scene.bandTextureWidth);
    scene.bandTexelsData = [NSMutableData dataWithLength:scene.bandTextureWidth * scene.bandTextureHeight * sizeof(vector_uint2)];
    vector_uint2 *bandTexels = (vector_uint2 *)scene.bandTexelsData.mutableBytes;
    for (NSUInteger i = 0; i < bandEntries.count; ++i) {
        SlugUInt2 value = SlugUInt2FromValue(bandEntries[i]);
        bandTexels[i] = (vector_uint2){value.x, value.y};
    }

    scene.verticesData = [NSMutableData data];
    float penX = 0.0f;
    NSInteger currentLine = NSIntegerMin;
    float lineBaseY = 0.0f;
    SlugFloat2 boundsMin = {FLT_MAX, FLT_MAX};
    SlugFloat2 boundsMax = {-FLT_MAX, -FLT_MAX};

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

        SlugFloat2 localMin = SlugFloat2FromValue(glyph[@"boundsMin"]);
        SlugFloat2 localMax = SlugFloat2FromValue(glyph[@"boundsMax"]);

        SlugFloat2 glyphMin = {penX + localMin.x, lineBaseY + localMin.y};
        SlugFloat2 glyphMax = {penX + localMax.x, lineBaseY + localMax.y};

        boundsMin.x = fminf(boundsMin.x, glyphMin.x);
        boundsMin.y = fminf(boundsMin.y, glyphMin.y);
        boundsMax.x = fmaxf(boundsMax.x, glyphMax.x);
        boundsMax.y = fmaxf(boundsMax.y, glyphMax.y);

        uint32_t texLocationBits = (uint32_t)[glyph[@"texLocationBits"] unsignedIntValue];
        uint32_t texBandBits = (uint32_t)[glyph[@"texBandBits"] unsignedIntValue];
        SlugFloat4 bandTransform = SlugFloat4FromValue(glyph[@"bandTransform"]);
        SlugFloat4 color = SlugFloat4FromValue(glyph[@"color"]);

        float texZ = SlugPackUIntAsFloat(texLocationBits);
        float texW = SlugPackUIntAsFloat(texBandBits);
        SlugGlyphInstance instance = (SlugGlyphInstance){
            .objectBounds = (vector_float4){glyphMin.x, glyphMin.y, glyphMax.x, glyphMax.y},
            .emBounds = (vector_float4){localMin.x, localMin.y, localMax.x, localMax.y},
            .texMeta = (vector_float4){texZ, texW, 0.0f, 0.0f},
            .bnd = SlugFloat4ToVector(bandTransform),
            .col = SlugFloat4ToVector(color),
        };
        [scene.verticesData appendBytes:&instance length:sizeof(instance)];
        penX += advance;
    }

    if (!SlugIsFiniteFloat2(boundsMin) || !SlugIsFiniteFloat2(boundsMax)) {
        boundsMin = (SlugFloat2){0.0f, 0.0f};
        boundsMax = (SlugFloat2){1.0f, 1.0f};
    }

    scene.glyphCount = scene.verticesData.length / sizeof(SlugGlyphInstance);
    scene.boundsMin = SlugFloat2ToVector(boundsMin);
    scene.boundsMax = SlugFloat2ToVector(boundsMax);

    return scene;
}

static MTLVertexDescriptor *SlugMakeVertexDescriptor(void) {
    MTLVertexDescriptor *vertexDescriptor = [[MTLVertexDescriptor alloc] init];
    vertexDescriptor.attributes[0].format = MTLVertexFormatFloat2;
    vertexDescriptor.attributes[0].offset = 0;
    vertexDescriptor.attributes[0].bufferIndex = 1;

    vertexDescriptor.attributes[1].format = MTLVertexFormatFloat4;
    vertexDescriptor.attributes[1].offset = 0;
    vertexDescriptor.attributes[1].bufferIndex = 2;

    vertexDescriptor.attributes[2].format = MTLVertexFormatFloat4;
    vertexDescriptor.attributes[2].offset = sizeof(vector_float4);
    vertexDescriptor.attributes[2].bufferIndex = 2;

    vertexDescriptor.attributes[3].format = MTLVertexFormatFloat4;
    vertexDescriptor.attributes[3].offset = sizeof(vector_float4) * 2;
    vertexDescriptor.attributes[3].bufferIndex = 2;

    vertexDescriptor.attributes[4].format = MTLVertexFormatFloat4;
    vertexDescriptor.attributes[4].offset = sizeof(vector_float4) * 3;
    vertexDescriptor.attributes[4].bufferIndex = 2;

    vertexDescriptor.attributes[5].format = MTLVertexFormatFloat4;
    vertexDescriptor.attributes[5].offset = sizeof(vector_float4) * 4;
    vertexDescriptor.attributes[5].bufferIndex = 2;

    vertexDescriptor.layouts[1].stride = sizeof(SlugQuadVertex);
    vertexDescriptor.layouts[1].stepFunction = MTLVertexStepFunctionPerVertex;
    vertexDescriptor.layouts[1].stepRate = 1;

    vertexDescriptor.layouts[2].stride = sizeof(SlugGlyphInstance);
    vertexDescriptor.layouts[2].stepFunction = MTLVertexStepFunctionPerInstance;
    vertexDescriptor.layouts[2].stepRate = 1;
    return vertexDescriptor;
}

static MTLRenderPipelineDescriptor *SlugMakePipelineDescriptor(id<MTLFunction> vertexFunction,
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

#pragma mark - Validation

@implementation SlugRendererValidation

+ (id<MTLLibrary>)makeDefaultLibraryForDevice:(id<MTLDevice>)device
                                        error:(NSError * _Nullable __autoreleasing *)error {
    id<MTLLibrary> library = [device newDefaultLibrary];
    if (library != nil) {
        return library;
    }

    NSArray<NSBundle *> *bundles = [NSBundle.allBundles arrayByAddingObjectsFromArray:NSBundle.allFrameworks];
    for (NSBundle *bundle in bundles) {
        NSError *bundleError = nil;
        id<MTLLibrary> bundleLibrary = [device newDefaultLibraryWithBundle:bundle error:&bundleError];
        if (bundleLibrary != nil) {
            return bundleLibrary;
        }

        NSURL *metallibURL = [bundle URLForResource:@"default" withExtension:@"metallib"];
        if (metallibURL != nil) {
            NSError *libraryError = nil;
            id<MTLLibrary> fileLibrary = [device newLibraryWithURL:metallibURL error:&libraryError];
            if (fileLibrary != nil) {
                return fileLibrary;
            }
        }
    }

    if (error != nil) {
        *error = [NSError errorWithDomain:SlugRendererErrorDomain
                                     code:1
                                 userInfo:@{NSLocalizedDescriptionKey: @"Failed to find the compiled Metal shader library."}];
    }
    return nil;
}

+ (BOOL)makeSpecializedFunctionsInLibrary:(id<MTLLibrary>)library
                                  evenOdd:(BOOL)evenOdd
                                   weight:(BOOL)weight
                           vertexFunction:(id<MTLFunction> _Nullable __autoreleasing *)vertexFunction
                         fragmentFunction:(id<MTLFunction> _Nullable __autoreleasing *)fragmentFunction
                                    error:(NSError * _Nullable __autoreleasing *)error {
    MTLFunctionConstantValues *constants = [[MTLFunctionConstantValues alloc] init];
    BOOL evenOddValue = evenOdd;
    BOOL weightValue = weight;
    [constants setConstantValue:&evenOddValue type:MTLDataTypeBool atIndex:SlugFunctionConstantEvenOdd];
    [constants setConstantValue:&weightValue type:MTLDataTypeBool atIndex:SlugFunctionConstantWeight];

    NSError *vertexError = nil;
    id<MTLFunction> vertex = [library newFunctionWithName:@"slugVertexMain"
                                           constantValues:constants
                                                    error:&vertexError];
    if (vertex == nil) {
        if (error != nil) {
            *error = vertexError;
        }
        return NO;
    }

    NSError *fragmentError = nil;
    id<MTLFunction> fragment = [library newFunctionWithName:@"slugFragmentMain"
                                             constantValues:constants
                                                      error:&fragmentError];
    if (fragment == nil) {
        if (error != nil) {
            *error = fragmentError;
        }
        return NO;
    }

    if (vertexFunction != nil) {
        *vertexFunction = vertex;
    }
    if (fragmentFunction != nil) {
        *fragmentFunction = fragment;
    }

    return YES;
}

+ (id<MTLRenderPipelineState>)makePipelineStateWithDevice:(id<MTLDevice>)device
                                                  library:(id<MTLLibrary>)library
                                         colorPixelFormat:(MTLPixelFormat)colorPixelFormat
                                                    error:(NSError * _Nullable __autoreleasing *)error {
    id<MTLFunction> vertexFunction = nil;
    id<MTLFunction> fragmentFunction = nil;
    BOOL ok = [self makeSpecializedFunctionsInLibrary:library
                                              evenOdd:NO
                                               weight:NO
                                       vertexFunction:&vertexFunction
                                     fragmentFunction:&fragmentFunction
                                                error:error];
    if (!ok) {
        return nil;
    }

    MTLRenderPipelineDescriptor *descriptor = SlugMakePipelineDescriptor(vertexFunction, fragmentFunction, colorPixelFormat);
    return [device newRenderPipelineStateWithDescriptor:descriptor error:error];
}

+ (SlugSceneSummary *)sceneSummaryForText:(NSString *)text {
    return [self sceneSummaryForText:text fontName:SlugDefaultFontName];
}

+ (SlugSceneSummary *)sceneSummaryForText:(NSString *)text fontName:(NSString *)fontName {
    SlugPackedScene *scene = SlugBuildScene(text, fontName);
    return [[SlugSceneSummary alloc] initWithGlyphCount:(NSInteger)scene.glyphCount
                                            vertexCount:(NSInteger)(scene.glyphCount * 4)
                                      curveTextureWidth:(NSInteger)scene.curveTextureWidth
                                     curveTextureHeight:(NSInteger)scene.curveTextureHeight
                                       bandTextureWidth:(NSInteger)scene.bandTextureWidth
                                      bandTextureHeight:(NSInteger)scene.bandTextureHeight
                                              boundsMin:scene.boundsMin
                                              boundsMax:scene.boundsMax];
}

+ (BOOL)validateSpecializedShadersForDevice:(id<MTLDevice>)device {
    NSError *libraryError = nil;
    id<MTLLibrary> library = [self makeDefaultLibraryForDevice:device error:&libraryError];
    if (library == nil) {
        return NO;
    }

    NSError *functionError = nil;
    return [self makeSpecializedFunctionsInLibrary:library
                                           evenOdd:NO
                                            weight:NO
                                    vertexFunction:nil
                                  fragmentFunction:nil
                                             error:&functionError];
}

+ (BOOL)validatePipelineForDevice:(id<MTLDevice>)device colorPixelFormat:(MTLPixelFormat)colorPixelFormat {
    NSError *libraryError = nil;
    id<MTLLibrary> library = [self makeDefaultLibraryForDevice:device error:&libraryError];
    if (library == nil) {
        return NO;
    }

    NSError *pipelineError = nil;
    id<MTLRenderPipelineState> pipeline = [self makePipelineStateWithDevice:device
                                                                    library:library
                                                           colorPixelFormat:colorPixelFormat
                                                                      error:&pipelineError];
    return (pipeline != nil);
}

@end

#pragma mark - Renderer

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
@property (nonatomic) vector_float2 sceneBoundsMin;
@property (nonatomic) vector_float2 sceneBoundsMax;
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

    _paramsBuffer = [device newBufferWithLength:sizeof(SlugParamsGPU)
                                        options:MTLResourceStorageModeShared];
    if (_paramsBuffer == nil) {
        return nil;
    }

    SlugQuadVertex quadVertices[4] = {
        {.corner = (vector_float2){-1.0f, -1.0f}},
        {.corner = (vector_float2){1.0f, -1.0f}},
        {.corner = (vector_float2){-1.0f, 1.0f}},
        {.corner = (vector_float2){1.0f, 1.0f}},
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
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA32Float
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
               bytesPerRow:scene.curveTextureWidth * sizeof(vector_float4)];
    return texture;
}

- (id<MTLTexture>)makeBandTextureWithDevice:(id<MTLDevice>)device scene:(SlugPackedScene *)scene {
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRG32Uint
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
               bytesPerRow:scene.bandTextureWidth * sizeof(vector_uint2)];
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
    [encoder setVertexBuffer:self.quadVertexBuffer offset:0 atIndex:1];
    [encoder setVertexBuffer:self.vertexBuffer offset:0 atIndex:2];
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

    vector_float2 content = self.sceneBoundsMax - self.sceneBoundsMin;
    float safeWidth = fmaxf(content.x, 0.001f);
    float safeHeight = fmaxf(content.y, 0.001f);

    float margin = 48.0f;
    float usablePixelWidth = fmaxf(width - margin * 2.0f, 1.0f);
    float usablePixelHeight = fmaxf(height - margin * 2.0f, 1.0f);

    float pixelsPerEm = fminf(usablePixelWidth / safeWidth, usablePixelHeight / safeHeight);
    float sx = (2.0f * pixelsPerEm) / width;
    float sy = (2.0f * pixelsPerEm) / height;

    vector_float2 center = (self.sceneBoundsMin + self.sceneBoundsMax) * 0.5f;

    SlugParamsGPU params;
    params.slug_matrix[0] = (vector_float4){sx, 0.0f, 0.0f, -center.x * sx};
    params.slug_matrix[1] = (vector_float4){0.0f, sy, 0.0f, -center.y * sy};
    params.slug_matrix[2] = (vector_float4){0.0f, 0.0f, 1.0f, 0.0f};
    params.slug_matrix[3] = (vector_float4){0.0f, 0.0f, 0.0f, 1.0f};
    params.slug_viewport = (vector_float4){width, height, 0.0f, 0.0f};

    memcpy(self.paramsBuffer.contents, &params, sizeof(params));
}

@end

#pragma mark - View

@implementation SlugMetalRenderView

- (instancetype)initWithFrame:(CGRect)frameRect {
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    self = [super initWithFrame:frameRect device:device];
    if (self) {
        [self slug_commonInit];
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [super initWithCoder:coder];
    if (self) {
        self.device = MTLCreateSystemDefaultDevice();
        [self slug_commonInit];
    }
    return self;
}

- (void)slug_commonInit {
    self.clearColor = MTLClearColorMake(0.08, 0.09, 0.11, 1.0);
    self.colorPixelFormat = MTLPixelFormatBGRA8Unorm;
    self.framebufferOnly = NO;
    self.preferredFramesPerSecond = 60;
    self.enableSetNeedsDisplay = NO;
    self.paused = NO;

    _renderText = [SlugDefaultText copy];
    _renderFontName = [SlugDefaultFontName copy];
    self.renderer = [[SlugTextRendererObjC alloc] initWithMTKView:self];
    self.rendererReady = (self.renderer != nil) && [self.renderer updateSceneWithText:self.renderText fontName:self.renderFontName];
    self.delegate = self.renderer;
}

- (void)setRenderText:(NSString *)renderText {
    NSString *resolvedText = (renderText.length > 0) ? renderText : SlugDefaultText;
    if ([_renderText isEqualToString:resolvedText]) {
        return;
    }

    _renderText = [resolvedText copy];
    if (self.renderer != nil) {
        [self.renderer updateSceneWithText:_renderText fontName:self.renderFontName];
    }
}

- (void)setRenderFontName:(NSString *)renderFontName {
    NSString *resolvedFontName = (renderFontName.length > 0) ? renderFontName : SlugDefaultFontName;
    if ([_renderFontName isEqualToString:resolvedFontName]) {
        return;
    }

    _renderFontName = [resolvedFontName copy];
    if (self.renderer != nil) {
        [self.renderer updateSceneWithText:self.renderText fontName:_renderFontName];
    }
}

@end
