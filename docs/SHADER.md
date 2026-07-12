# Shader Guide

This document explains GPU-side code in:

- `slug-renderer-objc/shader/SlugShaderTypes.h`
- `slug-renderer-objc/shader/Slug.metal`

## Goal

Render filled glyphs from packed quadratic curve data with antialiasing, without raster glyph atlases.

## Shared CPU/GPU Contract (`SlugShaderTypes.h`)

### `SlugParams`

- `slug_matrix[4]`: transform matrix rows.
- `slug_viewport`: viewport size in pixels.

### Vertex attributes

- `Position` (`pos`): object position + edge normal.
- `Tex` (`tex`): em-space coordinate + packed glyph data.
- `Jac` (`jac`): inverse Jacobian.
- `Band` (`bnd`): band transform parameters.
- `Color` (`col`): RGBA color.

### Resource indices

- uniform buffer index: `SlugBufferIndexParams = 0`
- texture indices:
  - curve texture = 0
  - band texture = 1

### Function constants

- `SlugFunctionConstantEvenOdd`
- `SlugFunctionConstantWeight`

These allow runtime specialization of fill rule/weight behavior.

## Shader Inputs and Packing (`Slug.metal`)

Each vertex carries packed integer metadata in `tex.zw`:

- glyph data location in band texture
- band max indexes + flags (including even-odd bit)

`SlugUnpack` restores those integer fields inside the shader.

## Main Algorithm

### 1) Vertex stage (`slugVertexMain`)

- Calls `SlugDilate` for dynamic edge dilation (improves antialias quality under transforms).
- Applies matrix to produce clip-space position.
- Passes through:
  - sample coordinate (`texcoord`)
  - color
  - band transform
  - glyph metadata

### 2) Fragment stage (`slugFragmentMain`)

- Calls `SlugRender` to compute coverage from curve intersections.
- Outputs `in.color * coverage`.

## Correct GPU Process (Per Frame / Per Pixel)

1. CPU provides:
   - one quad per glyph
   - packed glyph metadata in `tex.zw`
   - curve texture + band texture
2. Vertex stage:
   - unpacks glyph metadata (`SlugUnpack`)
   - computes dilated sample-space coordinate (`SlugDilate`)
   - transforms to clip space
3. Fragment stage (`SlugRender`):
   - computes derivative-based `pixelsPerEm`
   - computes clamped band indices
   - reads horizontal curve list and accumulates x coverage
   - reads vertical curve list and accumulates y coverage
   - merges x/y coverage (`CalcCoverage`)
4. Fragment output multiplies glyph color by final coverage.

## Coverage Computation (`SlugRender`)

For the current sample point:

1. Compute `pixelsPerEm` from derivatives (`fwidth`).
2. Determine band indices from band transform.
3. Traverse horizontal curve list:
   - fetch quadratic curve points
   - early out when sorted max-x is fully left
   - solve intersections via `SolveHorizPoly`
   - accumulate signed x coverage + weights
4. Traverse vertical curve list similarly with `SolveVertPoly`.
5. Combine horizontal and vertical estimates in `CalcCoverage`.

## Math Helpers

- `CalcRootCode`: determines valid roots for contribution.
- `SolveHorizPoly` / `SolveVertPoly`: quadratic root solve for x/y ray tests.
- `CalcBandLoc`: wraps band texture addressing with fixed width (`4096`, `kLogBandTextureWidth=12`).
- `CalcCoverage`: applies fill rule and optional weight boost.

## Fill Rule and Weight

`CalcCoverage` behavior:

- Nonzero fill rule by default.
- Even-odd mode when function constant is enabled and glyph flag bit is set.
- Optional optical weight boost (`sqrt(coverage)`) when enabled.

## Important Assumptions

- Band texture width is fixed at 4096.
- Curve texture stores two texels per quadratic curve.
- Curve and band texels use `RGBA16Float` and `RG16Uint`, respectively; Metal widens reads to the shader's `float` and `uint` types.
- Curve lists are sorted by max coordinate to support early exits.
- Current renderer packs `band max = 0` and `bandTransform = 0`, so each glyph effectively uses a single horizontal and vertical list (no multi-band subdivision yet).
