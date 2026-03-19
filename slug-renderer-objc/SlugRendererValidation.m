#import "SlugRendererValidation.h"
#import "SlugPackedScene.h"
#import "SlugSceneBuilder.h"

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
