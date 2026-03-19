#import <MetalKit/MetalKit.h>
#import "SlugRendererValidation.h"
#import "SlugSceneSummary.h"

NS_ASSUME_NONNULL_BEGIN

@interface SlugMetalRenderView : MTKView

@property (nonatomic, readonly) BOOL rendererReady;
@property (nonatomic, copy) NSString *renderText;
@property (nonatomic, copy) NSString *renderFontName;

@end

NS_ASSUME_NONNULL_END
