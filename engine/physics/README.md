# Movimiento y fisica

El ECS usa pixeles y pixeles por segundo. `love.physics` tambien recibe estas
unidades en su API: `PhysicsWorld` configura `love.physics.setMeter(64)` para
que LÖVE convierta internamente a las unidades de Box2D. La escala es global y
debe configurarse antes de crear cuerpos; no dividas las posiciones por 64.
El angulo de `Transform.rotation` se expresa en radianes.

Registra los sistemas en este orden:

```lua
world:addSystem(require("engine.ecs.systems.movementSystem"))
world:addSystem(require("engine.ecs.systems.physicsMovementSystem"))
world:addSystem(require("engine.ecs.systems.physicsSystem"))
world:addSystem(require("engine.ecs.systems.physicsSyncSystem"))
world:addSystem(require("engine.ecs.systems.collisionSystem"))
```

`world:update(dt)` actualiza los sistemas, entrega los eventos y finalmente
destruye las entidades pendientes. La fisica avanza en pasos de 1/60 s; no hay
interpolacion ni limite de pasos acumulados. Los listeners de eventos se ejecutan
al final de la actualizacion, despues de los sistemas registrados.

Para crear un cuerpo, agrega los componentes y llama a la fabrica:

```lua
local Components = require("engine.ecs.component")
local PhysicsFactory = require("engine.physics.PhysicsFactory")
local entity = world:createEntity()
world:addComponent(entity, Components.Transform, { x = 100, y = 100, rotation = 0 })
world:addComponent(entity, Components.Velocity, { x = 100, y = 0 })
world:addComponent(entity, Components.Movement, { maxSpeed = 200 })
world:addComponent(entity, Components.RigidBody, { type = "dynamic" })
world:addComponent(entity, Components.Collider, {
    shape = "rectangle", width = 32, height = 32,
    offsetX = 0, offsetY = 0, sensor = false,
    tag = "player", -- etiqueta opcional de contacto, no filtra colisiones
    layer = { 1 }, -- categoria propia; 1 por defecto
    -- mask = { 1 }, -- categorias aceptadas; si se omite, colisiona con todas
})
local body, fixture = PhysicsFactory.create(world, entity)
```

El cuerpo se centra en `Transform.x, y`; `offsetX, offsetY` desplazan el
rectangulo con respecto al cuerpo. Para centrar un sprite de 32x32 sobre el
cuerpo, usa `Sprite.origin = { x = 16, y = 16 }`. La fabrica admite cuerpos
`static`, `dynamic` y `kinematic`, un rectangulo por entidad y sensores.

Para una entidad sin `RigidBody`, `MovementSystem` integra `Velocity` sobre el
`Transform`. Para una entidad fisica, `PhysicsMovementSystem` trata `Velocity`
como una orden: establece ambas componentes de la velocidad al crearse o cuando
cambia la orden efectiva, pero no vuelve a imponerla cada fotograma. Asi la
gravedad y las colisiones pueden modificar la velocidad del cuerpo. Consulta
`body:getLinearVelocity()` para obtener la velocidad fisica actual. Cambiar una
componente de la orden vuelve a aplicar ambas. `Movement.maxSpeed` limita la
orden de movimiento, no la velocidad alcanzada por gravedad o impulsos.

`CollisionSystem` instala los callbacks del mundo fisico y encola los IDs de las
entidades durante los contactos. Suscribete antes de actualizar:

```lua
world.events:on("collision_started", function(contact)
    print(contact.entityA, contact.entityB)
end)
world.events:on("collision_ended", function(contact)
    print(contact.entityA, contact.entityB)
end)
```

Ambos eventos incluyen `tagA`, `tagB`, `sensorA` y `sensorB` en el orden de
las fixtures; las etiquetas pueden ser `nil`. En el inicio tambien se capturan
las velocidades de ambos cuerpos y la normal de A hacia B, salvo que haya un
sensor. `Collider.tag` se guarda al crear la fixture, no al modificar el
componente despues. `world:onCollisionStarted` y `world:onCollisionEnded` tambien
ofrecen `selfTag`/`otherTag` y `selfSensor`/`otherSensor` relativos a la entidad.
Al destruir una entidad se borran las etiquetas de sus fixtures antes de destruir
el cuerpo, por lo que un contacto final generado al destruirlo puede carecer de
etiquetas. No se conserva el objeto `Contact`, que solo es valido durante el callback.
Destruir una entidad con `world:destroyEntity(entity)` destruye su cuerpo al
final de la actualizacion. Los contactos que Box2D genere durante esa destruccion
se entregan en la siguiente actualizacion. `PhysicsDebugSystem.draw(world)`
puede llamarse manualmente desde `love.draw()` para ver los fixtures.

Los filtros de colision ya estan disponibles: `Collider.layer` define las
categorias propias (enteros del 1 al 16, `{ 1 }` por defecto) y `Collider.mask`
las categorias aceptadas; si se omite `mask`, se conserva el comportamiento de
Box2D de colisionar con todo. `PhysicsFactory.create` aplica ambos mediante
`CollisionFilter.apply`. `game/config/collisionLayer.lua` recoge los nombres del
juego de ejemplo (WORLD=1, PLAYER=2, ENEMY=3, PROJECTILE=4, COLLECTIBLE=5,
SENSOR=6). Quedan pendientes la integracion de colisiones de Tiled, multiples
fixtures por entidad y la interpolacion visual.