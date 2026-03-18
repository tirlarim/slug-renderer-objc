#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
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

@interface SlugRendererValidation : NSObject

+ (nullable id<MTLLibrary>)makeDefaultLibraryForDevice:(id<MTLDevice>)device
                                                 error:(NSError * _Nullable * _Nullable)error;

+ (BOOL)makeSpecializedFunctionsInLibrary:(id<MTLLibrary>)library
                                  evenOdd:(BOOL)evenOdd
                                   weight:(BOOL)weight
                           vertexFunction:(id<MTLFunction> _Nullable * _Nullable)vertexFunction
                         fragmentFunction:(id<MTLFunction> _Nullable * _Nullable)fragmentFunction
                                    error:(NSError * _Nullable * _Nullable)error;

+ (nullable id<MTLRenderPipelineState>)makePipelineStateWithDevice:(id<MTLDevice>)device
                                                            library:(id<MTLLibrary>)library
                                                   colorPixelFormat:(MTLPixelFormat)colorPixelFormat
                                                              error:(NSError * _Nullable * _Nullable)error;

+ (SlugSceneSummary *)sceneSummaryForText:(NSString *)text;
+ (SlugSceneSummary *)sceneSummaryForText:(NSString *)text fontName:(NSString *)fontName;
+ (BOOL)validateSpecializedShadersForDevice:(id<MTLDevice>)device;
+ (BOOL)validatePipelineForDevice:(id<MTLDevice>)device colorPixelFormat:(MTLPixelFormat)colorPixelFormat;

@end

@interface SlugMetalRenderView : MTKView

@property (nonatomic, readonly) BOOL rendererReady;
@property (nonatomic, copy) NSString *renderText;
@property (nonatomic, copy) NSString *renderFontName;

@end

NS_ASSUME_NONNULL_END
