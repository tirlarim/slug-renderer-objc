# Renderer Guide

This document explains CPU-side rendering code in:

- `slug-renderer-objc/SlugMetalRenderView.h`
- `slug-renderer-objc/SlugMetalRenderView.m`
- `slug-renderer-objc/ViewController.m`

## High-Level Pipeline

1. `ViewController` creates `SlugMetalRenderView`.
2. `SlugMetalRenderView` creates `SlugTextRendererObjC`.
3. Renderer shapes text using CoreText with `renderFontName`.
4. Glyph outlines are converted to quadratic curves.
5. Curves are packed into:
   - curve texture (`RGBA16Float`)
   - band/index texture (`RG16Uint`)
6. Per-glyph quads are generated in a vertex buffer.
7. On each frame, the Metal shader samples those textures and computes coverage.

## Correct Process (Step-by-Step)

1. `SlugMetalRenderView.slug_commonInit` sets defaults:
   - `renderText = "SLUG"`
   - `renderFontName = "Helvetica-Bold"`
2. `SlugTextRendererObjC.initWithMTKView:` creates:
   - command queue
   - pipeline state
   - params buffer
3. Initialization calls `updateSceneWithText:fontName:`.
4. `updateSceneWithText:fontName:` calls `SlugBuildScene(text, fontName)`.
5. `SlugBuildScene`:
   - creates a `CTFont` (`SlugCreateSceneFont`)
   - shapes text (`SlugShapeGlyphRuns`) into glyph IDs + advances
   - extracts each unique glyph path (`SlugCurvesForGlyph`)
   - converts path elements to quadratic curves (`SlugPathElementApplier`)
   - approximates cubic segments as multiple quadratics (`SlugAppendCubicAsQuadratics`)
   - computes glyph bounds
   - writes curve texture data (2 texels per quadratic)
   - writes band/index texture data (headers + horizontal + vertical lists)
   - writes one quad (4 vertices) per shaped glyph
6. `updateSceneWithText:fontName:` uploads:
   - vertex buffer
   - `curveTexture` (`RGBA16Float`)
   - `bandTexture` (`RG16Uint`)
7. `drawInMTKView:` runs every frame:
   - updates uniform params (`updateParamsWithViewport`)
   - binds buffers/textures
   - draws `glyphCount` quads with triangle strips
8. Changing `renderText` or `renderFontName` re-runs step 3 onward.

## Public API (`SlugMetalRenderView.h`)

### `SlugSceneSummary`

Small immutable summary object used by tests/validation:

- glyph count
- vertex count
- curve/band texture dimensions
- scene bounds

### `SlugRendererValidation`

Utility API that can be called without running the full view:

- load default Metal library
- specialize shaders with function constants
- build a render pipeline
- build scene summaries (`sceneSummaryForText:` and `sceneSummaryForText:fontName:`)

### `SlugMetalRenderView`

`MTKView` subclass with:

- `rendererReady`: renderer creation state
- `renderText`: current text string (default: `"SLUG"`)
- `renderFontName`: current PostScript font name (default: `"Helvetica-Bold"`)

Changing `renderText` or `renderFontName` rebuilds scene data immediately.

## Core Structures (`SlugMetalRenderView.m`)

### Geometry/Data structs

- `SlugCurve`: one quadratic curve (`p1`, `p2`, `p3`).
- `SlugVertex`: one vertex payload consumed by shaders (`pos`, `tex`, `jac`, `bnd`, `col`).
- `SlugParams`: shared CPU/Metal matrix + viewport uniform block.
- `SlugPackedScene`: CPU container for fully packed scene resources.

## Scene Building Details

### 1) Text shaping and glyph extraction

- `SlugCreateSceneFont`: builds `CTFontRef` from `renderFontName` (falls back to default).
- `SlugShapeGlyphRuns`: uses `CTLine`/`CTRun` to collect glyph IDs and advances.

### 2) Outline conversion

- `SlugCurvesForGlyph`: gets `CGPath` from `CTFontCreatePathForGlyph`.
- `SlugPathElementApplier`: converts each path segment into quadratic curves.
  - line -> degenerate quadratic via `SlugLineCurve`
  - quad -> direct
  - cubic -> approximated by `SlugAppendCubicAsQuadratics`

### 3) Texture packing

- `SlugBuildScene` creates:
  - curve texture texels: two texels per quadratic (`p1,p2` then `p3`)
  - band/index texture entries: horizontal and vertical curve lists
- Curves are sorted by max-x and max-y to allow shader early-outs.
- Current implementation sets:
  - `bandTransform = {0, 0, 0, 0}`
  - packed `band max = {0, 0}`
  so the shader always reads the first horizontal and vertical lists for a glyph.

### 4) Quad generation

For each shaped glyph:

- build glyph local bounds from curves
- offset by running pen position (advance accumulation)
- append 4 vertices (triangle strip quad)
- encode glyph texture location/band info into `tex.zw` bits-as-float

## Renderer Runtime (`SlugTextRendererObjC`)

### Initialization

- Builds command queue and pipeline state.
- Allocates params buffer.
- Calls `updateSceneWithText:fontName:` for initial scene.

### `updateSceneWithText:fontName:`

- Rebuilds packed scene from current text/font.
- Recreates vertex buffer + textures.
- Updates glyph count and scene bounds.

### Drawing

- `drawInMTKView:`:
  - updates uniforms (`updateParamsWithViewport`)
  - binds pipeline, params, vertex buffer, textures
  - draws one triangle strip per glyph (`vertexStart = i * 4`)

### Viewport transform

`updateParamsWithViewport:` computes a centered uniform scale matrix with margins so text fits the view.

## UI Wiring (`ViewController.m`)

- Creates `SlugMetalRenderView` pinned to view edges.
- Creates top `NSPopUpButton` with all `NSFontManager` available fonts.
- On selection change:
  - sets `self.renderView.renderFontName`
  - renderer rebuilds scene and redraws with the new font.

## Validation Helpers

`SlugRendererValidation` includes methods used by tests to verify:

- shader library discovery
- function specialization
- pipeline creation
- scene build output shape
