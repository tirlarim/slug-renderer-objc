#import <Foundation/Foundation.h>
#import <simd/simd.h>

NS_ASSUME_NONNULL_BEGIN

@interface SlugSceneSummary : NSObject

@property (nonatomic, readonly) NSInteger glyphCount;
@property (nonatomic, readonly) NSInteger vertexCount;
@property (nonatomic, readonly) NSInteger curveTextureWidth;
@property (nonatomic, readonly) NSInteger curveTextureHeight;
@property (nonatomic, readonly) NSInteger bandTextureWidth;
@property (nonatomic, readonly) NSInteger bandTextureHeight;
@property (nonatomic, readonly) vector_float2 boundsMin;
@property (nonatomic, readonly) vector_float2 boundsMax;

- (instancetype)initWithGlyphCount:(NSInteger)glyphCount
                       vertexCount:(NSInteger)vertexCount
                 curveTextureWidth:(NSInteger)curveTextureWidth
                curveTextureHeight:(NSInteger)curveTextureHeight
                  bandTextureWidth:(NSInteger)bandTextureWidth
                 bandTextureHeight:(NSInteger)bandTextureHeight
                         boundsMin:(vector_float2)boundsMin
                         boundsMax:(vector_float2)boundsMax;

@end

NS_ASSUME_NONNULL_END
