# Tilemaps

Los módulos de tilemap tienen responsabilidades distintas. `require("engine.tilemap.tilemap")` exporta `Map.new(data, width, height, cellSize)`, que guarda esos argumentos y devuelve un mapa; `map:render()` está vacío actualmente y no devuelve nada. Este mapa simple no es la entrada de estilo Tiled que requiere el renderizador siguiente.

## Renderizador de tilemaps

`require("engine.tilemap.tilemaprender")` exporta `TilemapRender.new(map, tilesets)`, que conserva ambas tablas y devuelve un renderizador. No las carga ni valida. Sus métodos no devuelven valores:

| Método | Parámetros y efecto |
| --- | --- |
| `renderLayer(layer, cull)` | Dibuja una capa inmediatamente, independientemente de su tipo o visibilidad. |
| `render(cull)` | Dibuja las entradas `tilelayer` visibles en el orden de `map.layers`. |
| `submit(pipeline, cull)` | Añade un callback por cada `tilelayer` visible, en `layer.properties.layer` o su posición desde 1 en `map.layers` (incluidas capas no tile). El pipeline valida la capa. |

El mapa finito de estilo Tiled necesita `width`, `height`, `tilewidth`, `tileheight`, `layers` y `tilesets = { { name, firstgid }, ... }` en orden ascendente. Una capa usa `data` plano por filas (array Lua desde 1); su `width`/`height` toma por defecto las dimensiones del mapa. `x`/`y` son desplazamientos en tiles, `offsetx`/`offsety` en píxeles y `opacity` vale 1 por defecto. `visible = false` oculta la capa en `render` y `submit`. Los recursos de tileset se indexan por nombre y contienen `image` y `quads`; `loadQuads` crea esta estructura.

Un GID cero o ausente es vacío. Un GID positivo selecciona el intervalo `firstgid` correspondiente y `quads[gid - firstgid + 1]`; se omiten los tilesets o quads individuales ausentes (un tileset existente debe tener una tabla `quads`). El renderizador guarda todo el estado gráfico, establece blanco con la opacidad de la capa, dibuja y restaura el estado. Pueden propagarse errores de datos mal formados o gráficos; la limpieza no está protegida ante errores. No decodifica flags de volteo de Tiled, no dibuja capas de objetos/grupos/imágenes ni maneja chunks infinitos.

### Culling opcional

`cull` es opcional: omítelo o pasa `false` para recorrer cada capa completa. Pasa `true` para limitar el recorrido a un rectángulo conservador de celdas potencialmente visibles, inspeccionando los tamaños de todos los quads al dibujar cada capa. También puedes pasar una tabla con `maxQuadWidth` y `maxQuadHeight` para usar una vía rápida que no inspecciona los quads. Ambos deben ser números positivos y finitos; de lo contrario se usa la vía dinámica de `true`.

El llamador debe asegurar que estos máximos cubren la anchura y altura de **todos los quads dibujables** de los tilesets del renderizador, incluidos los de mayor tamaño. Actualiza ambos límites antes del siguiente dibujo si se añaden, reemplazan o redimensionan quads o tilesets; un límite subestimado puede ocultar tiles visibles. Para invalidarlos, elimina cualquiera de los campos o usa `true` hasta actualizarlos. Las tablas se conservan por referencia: `submit` lee sus valores actuales cuando dibuja cada callback, no al encolarlo. Con `true` siempre se recalculan las dimensiones y se observan los cambios de quads.

El culling usa la transformación gráfica y el scissor actuales; sin scissor usa las dimensiones del canvas activo o de la ventana, no las de un viewport de cámara sin recorte. Tiene en cuenta desplazamientos de capa, rotación y zoom, y aún puede dibujar celdas fuera del área visible. Funciona con o sin cámara. Ambas vías leen el estado gráfico al dibujar. Si no se pueden determinar límites seguros —por ejemplo, con un shader activo, estado gráfico ausente o inválido, dimensiones de tile inválidas o quads que no se pueden inspeccionar en la vía dinámica— el renderizador vuelve a recorrer la capa completa. El culling es una optimización, no garantiza menos llamadas de dibujo ni menor tiempo de CPU. Mide su efecto con `tilemap.cells` y `tilemap.render_ms` en la [guía de rendimiento](../guides/performance.md).

```lua
renderer:render(true) -- inspecciona los quads dinámicamente al dibujar
local bounds = { maxQuadWidth = 16, maxQuadHeight = 16 } -- solo si caben todos los quads
renderer:submit(pipeline, bounds) -- reutiliza los límites y aplica culling al dibujar
-- Tras ampliar un quad, actualiza los límites antes de dibujar o invalídalos:
bounds.maxQuadWidth = nil -- usa inspección dinámica hasta restaurar los límites
```

Para comparar de forma reproducible la CPU con el mapa village del juego y gráficos simulados, ejecuta `luajit tests/tilemap_benchmark.lua --benchmark` desde la raíz del repositorio. No es una medición de GPU ni del renderizado real de LÖVE.

## Consultas de mapas de Tiled

`require("engine.tilemap.mapQuery")` exporta `MapQuery.new(mapData)`. Verifica que `mapData` sea una tabla y conserva la referencia; `query:getMap()` devuelve esa misma tabla. El módulo lee datos Lua de estilo Tiled, pero no los copia ni los hace inmutables: las capas y objetos devueltos son las tablas originales. Carga solo exportaciones Lua de confianza, pues `require` ejecuta su código.

| Método | Resultado |
| --- | --- |
| `layers(criteria)` | Array de capas coincidentes, incluidos grupos y descendientes, en orden de mapa y profundidad. Con `nil` coinciden todas. |
| `layer(nameOrId)` | Primera capa coincidente o `nil`; acepta nombre exacto, ID numérico o tabla de criterios. |
| `objects(criteria, layerFilter)` | Array de objetos coincidentes de capas `objectgroup`. `layerFilter` acepta nombre exacto, ID numérico o criterios de capa. Si existe `criteria.layer`, tiene prioridad. |
| `object(nameOrId, layerFilter)` | Primer objeto coincidente o `nil`; acepta nombre exacto, ID numérico o criterios de objeto. |
| `objectsInRect(x, y, width, height, criteria, layerFilter)` | Objetos coincidentes cuyos límites alineados con los ejes se solapan estrictamente con el rectángulo. Los cuatro argumentos del rectángulo deben ser números; no se comprueba que la anchura y la altura sean positivas. |
| `objectAt(x, y, criteria, layerFilter)` | Primer objeto coincidente cuyos límites incluyen el punto numérico, bordes incluidos, o `nil`. |
| `property(target, key, default)` | Valor de propiedad del mapa, capa u objeto, o `default` si falta; conserva `false`. `target` debe ser una tabla. |

Los criterios se combinan con AND: `name` e `id` coinciden exactamente; `nameContains` busca una subcadena literal sin distinguir mayúsculas; `visible` solo considera oculto `visible = false`. Tanto `type` como `class` comparan la clase Tiled: en capas es `layer.class` y en objetos es `object.class` si no está vacío o, en su defecto, `object.type`. Usa `layerType` para el `type` real de una capa (por ejemplo, `"objectgroup"`) y `shape` para la forma de un objeto. `properties` compara cada clave indicada, recursivamente para valores de tabla; `match(target, layer)` es un predicado opcional que recibe la capa para objetos y `nil` para consultas de capas. Los criterios, si se proporcionan, deben ser tablas.

Las consultas incluyen capas y objetos ocultos salvo que se filtren; no se hereda la visibilidad de los grupos. Los límites usan `x`, `y`, `width` y `height` del objeto (los valores ausentes valen cero; los puntos tienen tamaño cero). No aplican desplazamientos de capas/grupos ni rotación del objeto, ni calculan geometría poligonal. El solapamiento rectangular usa desigualdades estrictas y excluye bordes que solo se tocan; un punto estrictamente dentro de un rectángulo positivo puede coincidir. La búsqueda por punto incluye los bordes. Las consultas no crean física ni alteran el renderizado.

```lua
local MapQuery = require("engine.tilemap.mapQuery")
local query = MapQuery.new(map) -- map es una exportación Lua de Tiled de confianza
local spawn = query:object({ name = "playerSpawn", shape = "point", layer = "objects" })
local walls = query:objects({ shape = "rectangle" }, "walls")
if spawn then print(spawn.x, spawn.y) end
```

## Ejemplo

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
renderer:render() -- llamar durante el dibujo
```

Para intercalar sprites, consulta [renderizado](rendering.md); consulta también [utilidades gráficas](graphics-utils.md), la [arquitectura de renderizado](../architecture/modules/rendering.md) y la [guía de Tiled](../guides/tiled.md).
