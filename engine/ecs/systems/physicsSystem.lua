local PhysicsSystem = {}

function PhysicsSystem.update(world, dt)
	if not world.physics then
		return
	end

	local profiler = world.profiler
	local step = 1 / 60
	world.physicsAccumulator = (world.physicsAccumulator or 0) + dt
	if profiler then
		local started, steps = profiler:start(), 0
		while world.physicsAccumulator >= step do
			world.physics:update(step)
			world.physicsAccumulator = world.physicsAccumulator - step
			steps = steps + 1
		end
		profiler:add("physics.steps", steps)
		profiler:finish("physics.update_ms", started)
		return
	end
	while world.physicsAccumulator >= step do
		world.physics:update(step)
		world.physicsAccumulator = world.physicsAccumulator - step
	end
end

return PhysicsSystem
