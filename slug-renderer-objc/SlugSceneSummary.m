#import "SlugSceneSummary.h"

@implementation SlugSceneSummary

- (instancetype)initWithGlyphCount:(NSUInteger)glyphCount
                       vertexCount:(NSUInteger)vertexCount
                 curveTextureWidth:(NSUInteger)curveTextureWidth
                curveTextureHeight:(NSUInteger)curveTextureHeight
                  bandTextureWidth:(NSUInteger)bandTextureWidth
                 bandTextureHeight:(NSUInteger)bandTextureHeight
                         boundsMin:(simd_float2)boundsMin
                         boundsMax:(simd_float2)boundsMax {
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
