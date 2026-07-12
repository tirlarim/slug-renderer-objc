#import <XCTest/XCTest.h>
#import <Metal/Metal.h>
#import "SlugMetalRenderView.h"
#import "SlugPackedScene.h"
#import "SlugSceneBuilder.h"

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

- (void)testSceneBuilderUsesCompactTextureStorage {
    SlugPackedScene *scene = SlugBuildScene(@"SLUG", @"Helvetica-Bold");

    XCTAssertEqual(scene.curveTexelsData.length,
                   scene.curveTextureWidth * scene.curveTextureHeight * sizeof(simd_half4));
    XCTAssertEqual(scene.bandTexelsData.length,
                   scene.bandTextureWidth * scene.bandTextureHeight * sizeof(simd_ushort2));
}

- (void)testSharedGPUTypeLayouts {
    XCTAssertEqual(sizeof(SlugQuadVertex), 8U);
    XCTAssertEqual(sizeof(SlugGlyphInstance), 80U);
    XCTAssertEqual(sizeof(SlugParams), 80U);

    MTLVertexDescriptor *descriptor = SlugMakeVertexDescriptor();
    XCTAssertEqual(descriptor.attributes[SlugVertexAttributeObjectBounds].offset,
                   offsetof(SlugGlyphInstance, objectBounds));
    XCTAssertEqual(descriptor.attributes[SlugVertexAttributeColor].offset,
                   offsetof(SlugGlyphInstance, col));
    XCTAssertEqual(descriptor.layouts[SlugBufferIndexGlyphInstances].stride,
                   sizeof(SlugGlyphInstance));
}

- (void)testSceneBuilderIncludesAvailableGlyphs {
    SlugSceneSummary *summary = [SlugRendererValidation sceneSummaryForText:@"S?L"];

    XCTAssertEqual(summary.glyphCount, 3);
    XCTAssertEqual(summary.vertexCount, 12);
}

- (void)testSceneBuilderSupportsNewlines {
    SlugSceneSummary *singleLine = [SlugRendererValidation sceneSummaryForText:@"AA"];
    SlugSceneSummary *multiLine = [SlugRendererValidation sceneSummaryForText:@"A\nA"];

    XCTAssertEqual(singleLine.glyphCount, 2);
    XCTAssertEqual(multiLine.glyphCount, 2);

    float singleWidth = singleLine.boundsMax.x - singleLine.boundsMin.x;
    float singleHeight = singleLine.boundsMax.y - singleLine.boundsMin.y;
    float multiWidth = multiLine.boundsMax.x - multiLine.boundsMin.x;
    float multiHeight = multiLine.boundsMax.y - multiLine.boundsMin.y;

    XCTAssertGreaterThan(singleWidth, multiWidth);
    XCTAssertGreaterThan(multiHeight, singleHeight);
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
