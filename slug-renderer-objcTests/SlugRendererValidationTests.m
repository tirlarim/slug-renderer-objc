#import <XCTest/XCTest.h>
#import <Metal/Metal.h>
#import "SlugMetalRenderView.h"

@interface SlugRendererValidationTests : XCTestCase
@end

@implementation SlugRendererValidationTests

- (void)testSceneBuilderSummaryIsValid {
    SlugSceneSummary *summary = [SlugRendererValidation sceneSummaryForText:@"SLUG"];

    XCTAssertEqual(summary.glyphCount, 4);
    XCTAssertEqual(summary.vertexCount, 16);
    XCTAssertGreaterThan(summary.curveTextureWidth, 0);
    XCTAssertGreaterThan(summary.curveTextureHeight, 0);
    XCTAssertEqual(summary.bandTextureWidth, 4096);
    XCTAssertGreaterThan(summary.bandTextureHeight, 0);
    XCTAssertGreaterThan(summary.boundsMax.x, summary.boundsMin.x);
    XCTAssertGreaterThan(summary.boundsMax.y, summary.boundsMin.y);
}

- (void)testSceneBuilderIncludesAvailableGlyphs {
    SlugSceneSummary *summary = [SlugRendererValidation sceneSummaryForText:@"S?L"];

    XCTAssertEqual(summary.glyphCount, 3);
    XCTAssertEqual(summary.vertexCount, 12);
}

- (void)testSpecializedShadersValidate {
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    XCTAssertNotNil(device);
    XCTAssertTrue([SlugRendererValidation validateSpecializedShadersForDevice:device]);
}

- (void)testPipelineValidates {
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    XCTAssertNotNil(device);
    XCTAssertTrue([SlugRendererValidation validatePipelineForDevice:device colorPixelFormat:MTLPixelFormatBGRA8Unorm]);
}

- (void)testRendererInitializes {
    __block BOOL ready = NO;
    void (^buildView)(void) = ^{
        SlugMetalRenderView *view = [[SlugMetalRenderView alloc] initWithFrame:NSMakeRect(0.0, 0.0, 640.0, 320.0)];
        ready = view.rendererReady;
    };

    if ([NSThread isMainThread]) {
        buildView();
    } else {
        dispatch_sync(dispatch_get_main_queue(), buildView);
    }

    XCTAssertTrue(ready);
}

@end
