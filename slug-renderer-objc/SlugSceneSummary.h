#import <Foundation/Foundation.h>
#import <simd/simd.h>

NS_ASSUME_NONNULL_BEGIN

@interface SlugSceneSummary : NSObject

@property (nonatomic, readonly) NSUInteger glyphCount;
@property (nonatomic, readonly) NSUInteger vertexCount;
@property (nonatomic, readonly) NSUInteger curveTextureWidth;
@property (nonatomic, readonly) NSUInteger curveTextureHeight;
@property (nonatomic, readonly) NSUInteger bandTextureWidth;
@property (nonatomic, readonly) NSUInteger bandTextureHeight;
@property (nonatomic, readonly) simd_float2 boundsMin;
@property (nonatomic, readonly) simd_float2 boundsMax;

- (instancetype)initWithGlyphCount:(NSUInteger)glyphCount
                       vertexCount:(NSUInteger)vertexCount
                 curveTextureWidth:(NSUInteger)curveTextureWidth
                curveTextureHeight:(NSUInteger)curveTextureHeight
                  bandTextureWidth:(NSUInteger)bandTextureWidth
                 bandTextureHeight:(NSUInteger)bandTextureHeight
                         boundsMin:(simd_float2)boundsMin
                         boundsMax:(simd_float2)boundsMax;

@end

NS_ASSUME_NONNULL_END
