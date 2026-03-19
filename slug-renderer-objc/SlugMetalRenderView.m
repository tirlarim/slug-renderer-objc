#import "SlugMetalRenderView.h"
#import "SlugSceneBuilder.h"
#import "SlugTextRendererObjC.h"

@interface SlugMetalRenderView ()
@property (nonatomic, strong, nullable) SlugTextRendererObjC *renderer;
@property (nonatomic, readwrite) BOOL rendererReady;
@end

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
