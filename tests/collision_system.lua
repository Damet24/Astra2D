local CollisionSystem = require("engine.ecs.systems.collisionSystem")
local EventManager = require("engine.core.events")

local physics = {}
function physics:setCallbacks(beginContact, endContact)
	self.beginContact = beginContact
	self.endContact = endContact
end

local world = { physics = physics, events = EventManager.new(), fixtureTags = {} }
CollisionSystem.init(world)

local function fixture(id, velocityY, sensor)
	local body = { velocityY = velocityY }
	function body:getLinearVelocity() return 0, self.velocityY end
	return {
		getUserData = function() return id end,
		getBody = function() return body end,
		isSensor = function() return sensor end,
	}, body
end

local first, firstBody = fixture(1, 150, false)
local second, secondBody = fixture(2, 20, false)
world.fixtureTags[first] = "player"
world.fixtureTags[second] = "ground"
local normalY = 1
local contact = { getNormal = function() return 0, normalY end }
local started, ended = {}, {}
world.events:on("collision_started", function(event) started[#started + 1] = event end)
world.events:on("collision_ended", function(event) ended[#ended + 1] = event end)

physics.beginContact(first, second, contact)
firstBody.velocityY, secondBody.velocityY, normalY = 0, 0, -1
world.fixtureTags[second] = "updated ground"
CollisionSystem.update(world)
world.events:dispatch()
assert(#started == 1 and started[1].entityA == 1 and started[1].entityB == 2)
assert(started[1].normalY == 1 and started[1].velocityAY == 150 and started[1].velocityBY == 20,
	"collision data must be captured at the start of contact")
assert(started[1].tagA == "player" and started[1].tagB == "ground",
	"fixture tags must be captured at the start of contact")
assert(started[1].sensorA == false and started[1].sensorB == false)

local sensor = fixture(3, 0, true)
local untagged = fixture(4, 0, false)
world.fixtureTags[sensor] = "trigger"
local sensorContact = { getNormal = function() error("sensor has no contact normal") end }
physics.beginContact(sensor, first, sensorContact)
physics.beginContact(untagged, sensor, sensorContact)
physics.endContact(first, second)
physics.endContact(sensor, first)
physics.endContact(untagged, sensor)
world.fixtureTags[sensor] = "updated trigger"
CollisionSystem.update(world)
world.events:dispatch()
assert(#started == 3 and started[2].entityA == 3 and started[2].entityB == 1)
assert(started[2].normalX == nil and started[2].normalY == nil)
assert(started[2].velocityAY == 0 and started[2].velocityBY == 0)
assert(started[2].tagA == "trigger" and started[2].tagB == "player")
assert(started[2].sensorA == true and started[2].sensorB == false)
assert(started[3].entityA == 4 and started[3].entityB == 3)
assert(started[3].normalX == nil and started[3].normalY == nil)
assert(started[3].tagA == nil and started[3].tagB == "trigger")
assert(started[3].sensorA == false and started[3].sensorB == true)
assert(#ended == 3 and ended[1].entityA == 1 and ended[1].entityB == 2)
assert(ended[1].normalY == nil and ended[1].velocityAY == nil)
assert(ended[1].tagA == "player" and ended[1].tagB == "updated ground")
assert(ended[1].sensorA == false and ended[1].sensorB == false)
assert(ended[2].entityA == 3 and ended[2].entityB == 1)
assert(ended[2].tagA == "trigger" and ended[2].tagB == "player")
assert(ended[2].sensorA == true and ended[2].sensorB == false)
assert(ended[3].entityA == 4 and ended[3].entityB == 3)
assert(ended[3].tagA == nil and ended[3].tagB == "trigger")
assert(ended[3].sensorA == false and ended[3].sensorB == true)
print("collision system tests passed")
