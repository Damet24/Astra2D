# API de temporizadores

Módulo: `require("engine.core.timer")`. Un temporizador programa eventos con nombre en un [EventManager](events.md); no llama directamente a un callback. Engine expone un gestor compartido como `context.timers`, asociado a `context.events`. Cada escena construida con `Scene.new()` tiene sus propios `scene.timers` y `scene.events`. Consulta [contadores](counters.md) para disparadores basados en valores.

## Construcción y métodos del gestor

`TimerManager.new(events)` devuelve un gestor; `events` debe proporcionar un método `emit`. Los nombres de temporizador deben ser cadenas no vacías y únicas **dentro de su gestor**; los nombres de evento también deben ser cadenas no vacías. Los argumentos inválidos y nombres duplicados provocan aserciones. Los segundos y `dt` deben ser números finitos (no NaN ni infinitos).

| Método | Efecto / retorno |
| --- | --- |
| `timers:after(name, seconds, eventName)` | Crea y devuelve un temporizador de una sola ejecución; `seconds >= 0`. La duración cero se dispara en el siguiente `update`, incluso con `dt = 0`, no al crearlo. |
| `timers:every(name, seconds, eventName)` | Crea y devuelve un temporizador repetitivo; `seconds > 0`. |
| `timers:get(name)` | Devuelve el temporizador activo o `nil`; valida `name`. |
| `timers:update(dt)` | Avanza los temporizadores no pausados `dt >= 0` segundos finitos y encola los eventos vencidos. No devuelve valores. |
| `timers:clear()` | Cancela todos los temporizadores y desvincula sus referencias. No devuelve valores; los eventos ya encolados permanecen. |

## Referencia del temporizador

`timer:pause()` y `timer:resume()` detienen y reanudan la acumulación sin reiniciar el tiempo transcurrido; `timer:cancel()` elimina el temporizador y libera su nombre. No devuelven valores y no hacen nada tras su eliminación. `timer:remaining()` devuelve los segundos hasta el próximo vencimiento, o `0` si está vencido, cancelado, limpiado o ya se disparó. Un temporizador de una ejecución se elimina antes de encolar su evento. Cancelar o pausar no retira eventos ya encolados.

Cada disparo encola `eventName` con los datos `{ name = timerName }`. Suscríbete al **mismo** gestor de eventos: la entrega ocurre en su siguiente `dispatch()`, no en `update`. Los eventos emitidos por listeners esperan a otro despacho.

## Tiempo, límites y ciclo de vida

- Los temporizadores se recorren por orden de creación usando una instantánea; los creados durante `update` esperan al siguiente update y se omiten los eliminados de la instantánea.
- Los repetitivos conservan el tiempo sobrante y pueden encolar varios eventos en un update. Se encolan como máximo **100 eventos por temporizador y update**; el tiempo vencido permanece pendiente para updates posteriores, incluido `update(0)`. `remaining()` vale `0` mientras esté vencido. Los temporizadores pausados conservan el tiempo acumulado y pendiente.
- Los vencimientos usan una tolerancia relativa de `duration * 1e-9` para el redondeo de coma flotante; un disparo dentro de esa tolerancia puede ocurrir ligeramente antes. El tiempo acumulado no finito, o un periodo repetitivo demasiado pequeño para reducir el tiempo pendiente con la precisión actual, provoca una aserción.
- Engine actualiza los temporizadores globales antes de despachar `context.events`, y después actualiza entrada y escenas. Los temporizadores globales continúan mientras una escena esté cubierta. Los eventos enviados a `context.events` después de su despacho, incluso desde updates de escena, esperan al siguiente update del motor.
- Para cada escena seleccionada creada con `Scene.new()`, SceneManager actualiza sus temporizadores, llama a `scene:update(dt)` y después despacha sus eventos, antes de procesar las transiciones encoladas. Una escena no seleccionada para update (p. ej. cubierta por una superposición con `updateBelow = false`) no avanza sus temporizadores ni despacha sus eventos; sus contadores aún pueden modificarse explícitamente. `onExit` por sí solo no los limpia. Tras retornar `onDestroy`, SceneManager limpia temporizadores, contadores y eventos de la escena. Engine limpia temporizadores, contadores y eventos globales al completar `quit`.
- Estos servicios son automáticos solo para escenas que usan `Scene.new()`; las tablas de escena personalizadas no los reciben ni gestionan automáticamente. `world.events` es independiente y se despacha durante `World:update`, no mediante estos gestores.

## Ejemplo

```lua
-- Dentro de una escena creada con Scene.new():
function MyScene:onLoad()
    self.events:on("wave", function(data)
        print("temporizador disparado:", data.name)
    end)
    self.timers:every("waves", 2, "wave")
end

function MyScene:update(dt)
    local timer = self.timers:get("waves")
    if timer then print(timer:remaining()) end
end
```

Un temporizador creado en `scene:update` avanza por primera vez en el siguiente update seleccionado. Uno creado en `onLoad` avanza por primera vez cuando la escena se selecciona para update.
