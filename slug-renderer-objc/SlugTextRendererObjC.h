#import <Foundation/Foundation.h>
#import <MetalKit/MetalKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SlugTextRendererObjC : NSObject <MTKViewDelegate>

- (nullable instancetype)initWithMTKView:(MTKView *)mtkView;
- (BOOL)updateSceneWithText:(NSString *)text fontName:(NSString *)fontName;

@end

NS_ASSUME_NONNULL_END
