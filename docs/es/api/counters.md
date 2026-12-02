# API de contadores

Módulo: `require("engine.core.counter")`. Un contador almacena un valor numérico finito y puede encolar un evento al cruzar un objetivo hacia arriba. Engine expone un gestor compartido como `context.counters` que utiliza `context.events`; cada escena construida con `Scene.new()` tiene su propio `scene.counters`, asociado a `scene.events`. Consulta [temporizadores](timers.md) para disparadores basados en tiempo.

## Construcción y métodos del gestor

`CounterManager.new(events)` devuelve un gestor. `events` puede ser `nil` o una tabla con método `emit`; un contador con evento requiere un gestor de eventos. Los nombres de contador deben ser cadenas no vacías y únicas dentro del gestor. Los valores numéricos de entrada y los resultados deben ser finitos (no NaN ni infinitos); los datos inválidos y nombres duplicados provocan aserciones.

| Método | Efecto / retorno |
| --- | --- |
| `counters:create(name, options)` | Crea y devuelve un contador. `options` puede ser `nil` (por defecto `{}`) o una tabla. `initial` vale `0` por defecto; `target` es opcional; `event` es una cadena no vacía opcional que requiere `target` y un gestor de eventos. |
| `counters:get(name)` | Devuelve el contador o `nil`; valida `name`. |
| `counters:remove(name)` | Elimina el contador si existe y desactiva su referencia; valida `name`. |
| `counters:clear()` | Elimina todos los contadores y desactiva sus referencias. |

`remove` y `clear` no devuelven valores ni eliminan eventos ya encolados.

## Referencia del contador

| Método | Efecto / retorno |
| --- | --- |
| `counter:value()` | Devuelve el valor actual. |
| `counter:set(value)` | Establece y devuelve un valor finito; puede encolar un evento de objetivo. |
| `counter:add(amount)` | Suma una cantidad finita (también negativa o fraccionaria), valida el resultado finito y devuelve el nuevo valor; puede encolar un evento. Si se admite, un desbordamiento entero se promueve a coma flotante. |
| `counter:reset(value)` | Establece y devuelve `value`, o el `initial` original si se omite o es `nil`, y rearma el disparador sin emitir. |

Mientras esté armado y activo, `set` o `add` encola el evento configurado **solo** cuando el valor anterior es estrictamente menor que `target` y el nuevo valor es mayor o igual que `target`. Sus datos son `{ name = counterName, value = newValue, target = target }`. El disparador se desarma al activarse; bajar del objetivo no lo rearma. Llama a `reset` para rearmarlo y después realiza un nuevo cruce ascendente. Iniciar o reiniciar en el objetivo o por encima no emite. Un objetivo sin evento es válido pero no emite nada.

Una referencia eliminada o limpiada aún permite leer, establecer, sumar y reiniciar su valor, pero nunca vuelve a emitir; un contador nuevo con el mismo nombre es una referencia distinta. La entrega del evento se difiere hasta el `dispatch()` del gestor asociado, y eliminar un contador no retira eventos ya encolados.

## Ámbito y ejemplo

Los contadores no tienen actualización por frame ni pausa automática: sus valores solo cambian mediante llamadas explícitas. Los contadores de una escena cubierta siguen disponibles aunque sus temporizadores y el despacho de eventos se detengan si no se selecciona para update. SceneManager limpia los servicios de escena después de `onDestroy`; Engine limpia los servicios globales al completar `quit`. Solo las escenas construidas con `Scene.new()` reciben servicios de escena automáticos. `world.events` es una cola independiente; no recibe eventos de contadores salvo que el juego los conecte explícitamente.

```lua
-- Dentro de una escena creada con Scene.new():
function MyScene:onLoad()
    self.events:on("goal", function(data)
        print(data.name, data.value, data.target)
    end)
    self.score = self.counters:create("score", { initial = 0, target = 10, event = "goal" })
    self.events:on("coin_collected", function()
        self.score:add(1)
    end)
end

-- Llama desde la lógica del juego al recoger una moneda:
function MyScene:collectCoin()
    self.events:emit("coin_collected")
end
```

Si `coin_collected` hace que el contador cruce su objetivo, `goal` se encola durante el despacho y se entrega en el siguiente despacho de la escena. Para compartir un contador entre escenas, utiliza `context.counters:create(...)` y suscríbete con `context.events:on(...)`.
