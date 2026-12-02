# Medición de rendimiento

El profiler de Astra2D es opcional, está desactivado por defecto y no necesita dependencias. En el juego de este repositorio se activa desde la terminal, sin editar fuentes:

```sh
ASTRA_PROFILE=1 love .
# Para guardar los informes:
ASTRA_PROFILE=1 love . > perfil.txt 2>&1
```

Juega el nivel normalmente. Se imprime un informe en stdout aproximadamente cada 10 segundos de `dt` acumulado y otro al salir normalmente. El informe periódico contiene fotogramas ya finalizados: el actual se cierra al comenzar el siguiente `update`; al salir se incluye el último. Si el proceso termina de forma abrupta no habrá informe final. Sin la variable, o con cualquier valor distinto de `1`, no se activa.

## Interpretación

Cada fila da número de muestras, media, p95, p99 y máximo. Los percentiles usan el método de rango más cercano (`ceil(n * percentil)`), sin interpolación. Hay hasta 600 muestras recientes **por métrica** por defecto; se sobrescribe la más antigua. Las métricas sin actividad pueden conservar muestras antiguas, mientras que los cuatro contadores se registran con cero en cada fotograma. Con pocas muestras los percentiles altos son poco representativos.

- `frame.dt_ms`: `dt` entregado a `Engine:update`, en milisegundos. Incluye la espera entre fotogramas (por ejemplo, VSync), no solo trabajo de CPU.
- `engine.update_ms`, `engine.draw_ms`: tiempo transcurrido dentro de esas llamadas. En LÖVE se usa `love.timer.getTime` (reloj transcurrido, no tiempo de CPU de proceso); sin LÖVE se usa `os.clock`. Pueden incluir planificación, esperas y pausas del GC. `draw` mide preparación/envío del lado CPU, **no** tiempo de ejecución en GPU ni la presentación posterior.
- `engine.timers_ms`, `engine.events_ms`, `engine.input_ms` (update + reset), `engine.scenes_ms` y `engine.audio_ms`: costes medidos en update. `world.update_ms`, `world.systems_ms`, `world.events_ms`, `world.flush_ms`, `physics.update_ms`, `collision.update_ms` y `tilemap.render_ms` detallan los mundos y renderizadores conectados. Los tiempos se anidan: no deben sumarse como si fueran independientes. Múltiples llamadas en un fotograma se suman; si no se llama a un subsistema no se crea una muestra de tiempo para él.
- `world.entities`: suma de entidades vivas después de `flushDestroy` por cada llamada a `World:update`; varias actualizaciones del mismo mundo se cuentan varias veces. `physics.steps`: pasos fijos ejecutados; `collision.contacts`: eventos de inicio y fin extraídos de la cola (no contactos activos ni parejas únicas). `tilemap.cells`: celdas recorridas, incluso vacías, sumadas por capa y por llamada, después del culling o su fallback. El contador se calcula por rectángulo, sin instrumentación por celda.
- `lua.memory_kb`: memoria gestionada por Lua según `collectgarbage("count")` al empezar el update; `lua.memory_delta_kb` es la diferencia frente a la muestra anterior. Una caída puede coincidir con una recolección, pero el delta también incluye asignaciones y no identifica ciclos ni mide tiempo de GC. No se fuerza ninguna recolección; no incluye toda la memoria nativa o de GPU.
- `graphics.*`: campos numéricos disponibles de `love.graphics.getStats` al finalizar el draw del motor: `drawcalls`, `drawcallsbatched`, `canvasswitches`, `texturememory` (bytes), `images`, `canvases`, `fonts` y `shaders`. Su disponibilidad y significado dependen de la versión de LÖVE y de su estado/reset por fotograma; los campos ausentes o una llamada fallida se omiten, no son ceros. No son mediciones de tiempo de GPU.

La instrumentación añade llamadas al reloj, contabilidad, lectura de memoria, `getStats` y, al informar, ordenación y salida por consola; puede alterar los resultados y causar pausas. El recorrido de entidades se hace solo cuando está activada. Si hay varios `draw` antes del próximo `update`, se suman tiempos y celdas y se conserva la última lectura de estadísticas gráficas; sin `draw` no hay muestra de draw. Si se hacen varios updates sin dibujar se registran fotogramas sin draw.

## Otros juegos, mundos y renderizadores

Para habilitarlo en otra configuración del motor:

```lua
local engine = Engine.new({
    initialScene = "mainMenu",
    profiler = { capacity = 600, maxMetrics = 64 }, -- o profiler = true
})
-- En una escena, después de crear cada objeto:
world.profiler = context.profiler
renderer.profiler = context.profiler -- TilemapRender
-- En cualquier momento, por ejemplo desde una consola de depuración:
if context.profiler then print(context.profiler:report()) end
```

La escena `game/scenes/levels/level.lua` ya conecta ambos objetos. El informe programático solo incluye fotogramas completados; `Engine:quit()` finaliza el pendiente. Si se usa el profiler sin `Engine`, crear `require("engine.core.profiler").new()` y llamar a `beginFrame(dt)` antes de update/draw y a `endFrame()` al acabar. `beginFrame` también finaliza automáticamente el fotograma anterior. `stats(nombre)` devuelve `{ count, mean, p95, p99, max }` o `nil` sin muestras, y `report()` devuelve texto. Para instrumentación propia, entre esos límites se pueden usar `start()`/`finish(nombre, inicio)` para sumar milisegundos, `add(nombre, valor)` para acumular y `set(nombre, valor)` para sustituir un valor. Use nombres estables y únicos: `maxMetrics` limita también la cantidad de nombres registrados (64 por defecto; los cuatro contadores reservan sus nombres); al llegar al límite se ignoran nombres nuevos. No reutilice los nombres integrados con otras unidades. Se puede inyectar `clock = function() ... end` que devuelva segundos para pruebas.

## Comparar antes y después

1. En la misma máquina, versión de LÖVE, resolución, VSync y configuración, captura un informe del código anterior. Mantén un escenario reproducible: mismo nivel, posición, acciones y duración; deja pasar la carga inicial y el calentamiento.
2. Guarda el informe, aplica el cambio y repite en las mismas condiciones con el profiler activado en ambos casos. Compara `n`, media, p95/p99 y máximo de `frame.dt_ms`, `engine.update_ms` y `engine.draw_ms`, junto con subsistemas y contadores relevantes (por ejemplo `tilemap.cells` al comparar culling). Una ventana de 600 muestras corresponde a unos 10 s solo a 60 FPS; para sesiones más largas configura una capacidad mayor o recoge varios informes.
3. Repite varias veces y verifica también con el profiler desactivado. No atribuyas a la GPU un `draw_ms` alto ni confundas el límite de VSync con coste de CPU; usa herramientas externas para GPU, memoria nativa y medición precisa del GC. Compara únicamente informes con cargas y tamaños de muestra similares.

En el juego de este repositorio puedes comparar el culling en la misma versión ejecutando `ASTRA_PROFILE=1 ASTRA_TILEMAP_CULL=0 love .` para desactivarlo y `ASTRA_PROFILE=1 love .` para activarlo. Repite el mismo recorrido y compara `tilemap.cells` y `tilemap.render_ms`.

Para comparar las variantes del culling sin LÖVE, ejecuta desde la raíz `luajit examples/tilemap_benchmark.lua --benchmark`. Usa el mapa de demostración y gráficos simulados: no mide el rendimiento real de renderizado ni de GPU. La vía dinámica inspecciona todos los quads de cada capa y puede costar más que recorrer el mapa completo; cuando los tamaños máximos sean conocidos y estables, prueba la [vía rápida](../api/tilemap.md#culling-opcional).
