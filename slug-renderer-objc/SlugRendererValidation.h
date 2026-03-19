#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import "SlugSceneSummary.h"

NS_ASSUME_NONNULL_BEGIN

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

NS_ASSUME_NONNULL_END
