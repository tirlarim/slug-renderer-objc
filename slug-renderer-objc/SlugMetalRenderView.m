#import "SlugMetalRenderView.h"
#import "SlugSceneBuilder.h"
#import "SlugTextRendererObjC.h"

@interface SlugMetalRenderView ()
@property (nonatomic, strong, nullable) SlugTextRendererObjC *renderer;
@property (nonatomic, readwrite) BOOL rendererReady;
@property (nonatomic, copy) NSString *defaultRenderText;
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

    _defaultRenderText = [[self slug_loadTextFromDataFile] copy];
    _renderText = [_defaultRenderText copy];
    _renderFontName = [SlugDefaultFontName copy];
    self.renderer = [[SlugTextRendererObjC alloc] initWithMTKView:self];
    self.rendererReady = (self.renderer != nil) && [self.renderer updateSceneWithText:self.renderText fontName:self.renderFontName];
    self.delegate = self.renderer;
}

- (void)setRenderText:(NSString *)renderText {
    NSString *resolvedText = (renderText.length > 0) ? renderText : self.defaultRenderText;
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

- (NSString *)slug_loadTextFromDataFile {
    NSArray<NSString *> *candidatePaths = @[
        [[NSBundle mainBundle] pathForResource:@"data" ofType:@"txt"] ?: @"",
        [[NSBundle mainBundle] pathForResource:@"data" ofType:@"txt" inDirectory:@"resource"] ?: @"",
    ];

    for (NSString *path in candidatePaths) {
        if (path.length == 0) {
            continue;
        }

        NSError *error = nil;
        NSString *text = [NSString stringWithContentsOfFile:path
                                                   encoding:NSUTF8StringEncoding
                                                      error:&error];
        if (text.length > 0) {
            return text;
        }
    }

    return SlugDefaultText;
}

@end
