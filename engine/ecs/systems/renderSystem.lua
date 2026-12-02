local Components = require("engine.ecs.component")
local RenderPipeline = require("engine.graphics.RenderPipeline")

local RenderSystem = {}

function RenderSystem.drawEntity(world, renderable)
	local transform = renderable.transform
	local sprite = renderable.sprite
	local animation = world:getComponent(renderable.entity, Components.Animation)
	local currentAnimation = animation and sprite.animations and sprite.animations[animation.current]
	local frame = currentAnimation and currentAnimation.frames[animation.frame]
	local origin = sprite.origin or {}
	local scaleX = sprite.flipH and -1 or 1
	local scaleY = sprite.flipV and -1 or 1

	love.graphics.push("all")
	love.graphics.setColor(1, 1, 1, 1)
	if frame then
		love.graphics.draw(
			currentAnimation.image,
			frame,
			transform.x,
			transform.y,
			transform.rotation or 0,
			scaleX,
			scaleY,
			origin.x or 0,
			origin.y or 0
		)
	else
		love.graphics.draw(sprite.image, transform.x, transform.y, transform.rotation or 0, scaleX, scaleY, origin.x or 0, origin.y or 0)
	end
	love.graphics.pop()
end

function RenderSystem.submit(world, pipeline)
	local renderables = {}

	world:query2(
        Components.Transform,
        Components.Sprite,
        function(entity, t, s)
            table.insert(renderables, {
                entity = entity,
                transform = t,
                sprite = s,
            })
        end)

	table.sort(renderables, function(a, b)
		return a.entity < b.entity
	end)

	for _, renderable in ipairs(renderables) do
		pipeline:add(renderable.sprite.layer, function()
			RenderSystem.drawEntity(world, renderable)
		end)
	end
end

function RenderSystem.draw(world)
	local pipeline = RenderPipeline.new()
	RenderSystem.submit(world, pipeline)
	pipeline:draw()
end

return RenderSystem
