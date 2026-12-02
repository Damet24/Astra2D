# Tilemaps

The tilemap modules have separate responsibilities. `require("engine.tilemap.tilemap")` exports `Map.new(data, width, height, cellSize)`, which stores those arguments and returns a map; `map:render()` is currently empty and returns nothing. This simple map is not the Tiled-style input required by the renderer below.

## Tilemap renderer

`require("engine.tilemap.tilemaprender")` exports `TilemapRender.new(map, tilesets)`, which retains both tables and returns a renderer. It does not load or validate them. Its methods return no values:

| Method | Parameters and effect |
| --- | --- |
| `renderLayer(layer, cull)` | Draws one layer immediately, regardless of type or visibility. |
| `render(cull)` | Draws visible `tilelayer` entries in `map.layers` order. |
| `submit(pipeline, cull)` | Adds a callback for each visible `tilelayer`, at `layer.properties.layer` or its 1-based position in `map.layers` (including non-tile layers). The pipeline validates the layer. |

The finite Tiled-style map needs `width`, `height`, `tilewidth`, `tileheight`, `layers`, and ascending `tilesets = { { name, firstgid }, ... }`. A layer uses flat row-major `data` (1-based Lua array); its `width`/`height` default to the map dimensions. `x`/`y` are tile offsets, `offsetx`/`offsety` pixel offsets, and `opacity` defaults to 1. `visible = false` hides a layer in `render` and `submit`. Tileset resources are keyed by name and contain `image` and `quads`; `loadQuads` creates this structure.

A zero or missing GID is empty. A positive GID selects the corresponding `firstgid` range and `quads[gid - firstgid + 1]`; missing tilesets or individual quads are skipped (an existing tileset must have a `quads` table). The renderer pushes all graphics state, sets white with layer opacity, draws, and pops. Malformed data or graphics errors may propagate; cleanup is not protected on error. It does not decode Tiled flip flags, render object/group/image layers or handle infinite chunks.

### Optional culling

`cull` is optional: omit it or pass `false` to traverse each entire layer. Pass `true` to restrict traversal to a conservative rectangle of potentially visible cells, inspecting all quad sizes on each layer draw. Alternatively, pass a table with `maxQuadWidth` and `maxQuadHeight` for a faster path that does not inspect quads. Both must be positive finite numbers; otherwise the renderer uses the dynamic `true` path.

The caller must ensure these maxima cover the width and height of **every drawable quad** in the renderer's tilesets, including oversized quads. Update both bounds before the next draw when quads or tilesets are added, replaced, or resized; an underestimated bound can hide visible tiles. To invalidate the bounds, remove either field or use `true` until updated. Tables are held by reference: `submit` reads their current values when each callback draws, not when it is submitted. `true` always recomputes dimensions and observes quad changes.

Culling uses the current graphics transform and scissor; without a scissor it uses the active canvas or window dimensions, not an unclipped camera viewport. It accounts for layer offsets, rotation and zoom, and may still draw cells outside the visible area. It works with or without a camera. Graphics state is read at draw time in both paths. If safe bounds cannot be determined—for example, with an active shader, unavailable or invalid graphics state, invalid tile dimensions, or uninspectable quads in the dynamic path—the renderer falls back to traversing the entire layer. Culling is an optimization, not a guarantee of fewer draws or lower CPU time. Measure its effect with `tilemap.cells` and `tilemap.render_ms` in the [performance guide](../guides/performance.md).

```lua
renderer:render(true) -- dynamically inspect quads at draw time
local bounds = { maxQuadWidth = 16, maxQuadHeight = 16 } -- only if all quads fit
renderer:submit(pipeline, bounds) -- reuse bounds; cull when the pipeline draws
-- After enlarging a quad, update bounds before drawing, or invalidate them:
bounds.maxQuadWidth = nil -- use dynamic inspection until bounds are restored
```

For a reproducible CPU-only comparison using the game’s village map and mocked graphics, run `luajit tests/tilemap_benchmark.lua --benchmark` from the repository root. This is not a GPU or real LÖVE rendering benchmark.

## Tiled map queries

`require("engine.tilemap.mapQuery")` exports `MapQuery.new(mapData)`. It asserts that `mapData` is a table and retains it; `query:getMap()` returns that same table. The module reads Tiled-style Lua data, but neither copies nor freezes it: returned layers and objects are the original tables. Load only trusted Lua exports, since `require` executes them.

| Method | Result |
| --- | --- |
| `layers(criteria)` | Array of matching layers, including groups and their descendants, in depth-first map order. `nil` criteria matches all. |
| `layer(nameOrId)` | First matching layer or `nil`; accepts an exact name, numeric ID, or criteria table. |
| `objects(criteria, layerFilter)` | Array of matching objects from `objectgroup` layers. `layerFilter` is an exact layer name, numeric ID, or layer criteria table. `criteria.layer`, if present, overrides it. |
| `object(nameOrId, layerFilter)` | First matching object or `nil`; accepts an exact name, numeric ID, or object criteria table. |
| `objectsInRect(x, y, width, height, criteria, layerFilter)` | Matching objects whose axis-aligned bounds strictly overlap the rectangle. All four rectangle arguments must be numbers; width and height are not checked for positivity. |
| `objectAt(x, y, criteria, layerFilter)` | First matching object whose bounds include the numeric point, edges included, or `nil`. |
| `property(target, key, default)` | A map, layer, or object's property value, or `default` when absent; `false` is preserved. `target` must be a table. |

Criteria are combined with AND: `name` and `id` match exactly; `nameContains` is a case-insensitive plain substring; `visible` treats only `visible = false` as hidden. `type` and `class` both match the Tiled class: for layers this is `layer.class`, and for objects it is the nonempty `object.class` or, as a fallback, `object.type`. Use `layerType` for a layer's actual `type` (such as `"objectgroup"`) and `shape` for an object's `shape`. `properties` matches each supplied key, recursively comparing table values; `match(target, layer)` is an optional predicate, with `layer` provided for objects and `nil` for layer queries. Criteria must be tables when supplied.

Queries include hidden layers and objects unless filtered explicitly; group visibility is not inherited. Bounds use object `x`, `y`, `width`, and `height` (missing values default to zero; points have zero size). They do not apply layer/group offsets or object rotation and do not compute polygon geometry. Rectangle overlap uses strict inequalities, so touching edges are excluded; a point strictly inside a positive-size rectangle can match. Point lookup uses inclusive bounds. Queries do not create physics or change rendering.

```lua
local MapQuery = require("engine.tilemap.mapQuery")
local query = MapQuery.new(map) -- map is a trusted Tiled Lua export
local spawn = query:object({ name = "playerSpawn", shape = "point", layer = "objects" })
local walls = query:objects({ shape = "rectangle" }, "walls")
if spawn then print(spawn.x, spawn.y) end
```

## Example

```lua
local Utils = require("engine.graphics.utils")
local TilemapRender = require("engine.tilemap.tilemaprender")
local image = love.graphics.newImage("terrain.png")
local map = {
    width = 2, height = 1, tilewidth = 16, tileheight = 16,
    tilesets = { { name = "terrain", firstgid = 1 } },
    layers = { { type = "tilelayer", data = { 1, 0 }, properties = { layer = 10 } } },
}
local renderer = TilemapRender.new(map, { terrain = Utils.loadQuads(image, 16, 16) })
renderer:render() -- call during drawing
```

For interleaving with sprites, use [rendering](rendering.md); see [graphics utilities](graphics-utils.md), [rendering architecture](../architecture/modules/rendering.md), and the [Tiled guide](../guides/tiled.md).
