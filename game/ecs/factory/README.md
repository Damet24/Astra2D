# Fábricas de entidades del juego

Estas fábricas crean entidades en un `World`, añaden sus componentes y crean su
cuerpo y fixture mediante `PhysicsFactory`. Son específicas del juego; los
recursos (imágenes y animaciones) los carga y administra quien las llama.

```lua
local PlayerFactory = require("game.ecs.factory.playerFactory")
local ItemFactory = require("game.ecs.factory.itemFactory")
local EnemyFactory = require("game.ecs.factory.enemyFactory")
local WallFactory = require("game.ecs.factory.wallFactory")

local player, transform = PlayerFactory.create(world, { x = 80, y = 32 }, playerImage, playerAnimations)
local apple = ItemFactory.createCollectible(world, 130, 80, appleImage, appleAnimation)
local enemy = EnemyFactory.create(world, { x = 200, y = 80 }, enemyImage, enemyAnimations)
local wall = WallFactory.create(world, object, offsetX, offsetY)
```

Cada llamada devuelve el ID de la entidad creada; la fábrica del jugador devuelve
además su componente `Transform`. Las fábricas no registran sistemas: la escena
registra `PlayerSystem` y `EnemySpawnSystem` utiliza `EnemyFactory` cuando un
marcador está dentro del rango de aparición.

`WallFactory.create(world, object, offsetX, offsetY)` crea una sola pared estática
para un objeto rectangular de Tiled y devuelve su entidad. `object` debe tener
`shape = "rectangle"`, `x`, `y`, `width` y `height`; `rotation` es opcional y
se expresa en grados. La rotación se aplica alrededor de la esquina superior
izquierda del objeto y el `Transform` resultante usa el centro rotado y la
rotación en radianes. Para cualquier otra forma se produce el error
`walls must contain only rectangles`.

La escena debe calcular y pasar ambos offsets de la capa, en píxeles: por
cada eje, la coordenada de la capa en tiles multiplicada por el tamaño del tile,
más el offset de la capa en píxeles. La factoría no recorre la capa ni trata
especialmente paredes con nombre como `leftWall`; eso corresponde a la escena.
