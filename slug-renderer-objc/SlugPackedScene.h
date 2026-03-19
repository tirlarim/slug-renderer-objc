#import <Foundation/Foundation.h>
#import <simd/simd.h>

NS_ASSUME_NONNULL_BEGIN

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

NS_ASSUME_NONNULL_END
