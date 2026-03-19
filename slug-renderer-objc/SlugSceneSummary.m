#import "SlugSceneSummary.h"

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
