# slug-renderer-objc

macOS Objective-C demo that renders vector text with Metal using the Slug algorithm.

## Docs

- [Renderer guide](docs/RENDERER.md)
- [Shader guide](docs/SHADER.md)

## What This Project Does

- Shapes text with CoreText using a selected macOS font.
- Converts glyph outlines into quadratic curve data.
- Packs that data into textures for the Slug shader pipeline.
- Renders antialiased text in `MTKView`.

## Correct Runtime Process (Current Implementation)

1. App starts in `main.m` and loads the storyboard view controller.
2. `ViewController` creates `SlugMetalRenderView` and a font dropdown.
3. `SlugMetalRenderView` initializes Metal state and creates `SlugTextRendererObjC`.
4. Renderer loads shaders and builds a pipeline state.
5. Renderer calls scene build with `renderText` + `renderFontName`.
6. Scene build:
   - shapes text into glyph IDs/advances (CoreText)
   - converts glyph outlines to quadratic curves
   - packs curve texels and band/index texels
   - builds one quad (4 vertices) per visible glyph
7. Renderer uploads vertex data + two textures to GPU.
8. `updateParamsWithViewport:` computes matrix and viewport uniforms.
9. On each frame, renderer binds pipeline/buffers/textures and draws all glyph quads.
10. Vertex shader dilates edges and outputs sampling coordinates.
11. Fragment shader computes coverage from curve intersections.
12. Final text color is `vertexColor * coverage`.

## Code Map (All Files)

### App and UI

- `slug-renderer-objc/main.m`: Cocoa app entry point (`NSApplicationMain`).
- `slug-renderer-objc/AppDelegate.h/.m`: default app lifecycle hooks.
- `slug-renderer-objc/ViewController.h/.m`: creates the render view and font selector (`NSPopUpButton`).
- `slug-renderer-objc/Base.lproj/Main.storyboard`: app/window/view-controller wiring.

### Rendering Core

- `slug-renderer-objc/SlugMetalRenderView.h/.m`: scene building, font shaping, Metal resources, draw loop, and validation helpers.
- `slug-renderer-objc/shader/SlugShaderTypes.h`: shared buffer/attribute/texture indices for CPU+GPU.
- `slug-renderer-objc/shader/Slug.metal`: Slug vertex/fragment shaders and coverage math.

### Tests

- `slug-renderer-objcTests/SlugRendererValidationTests.m`: scene build checks, shader specialization checks, pipeline checks, renderer initialization.

### Project/Assets

- `slug-renderer-objc.xcodeproj/*`: Xcode project configuration.
- `slug-renderer-objc/Assets.xcassets/*`: app icon and color assets.

## Build and Run

1. Open `slug-renderer-objc.xcodeproj` in Xcode.
2. Run the `slug-renderer-objc` scheme.
3. Use the font dropdown at the top to switch fonts.

## Run Tests

```bash
xcodebuild test -project slug-renderer-objc.xcodeproj -scheme slug-renderer-objc -destination 'platform=macOS'
```

## Reading Order

1. Start with this file.
2. Read [Renderer guide](docs/RENDERER.md) for CPU-side logic.
3. Read [Shader guide](docs/SHADER.md) for GPU-side logic.
