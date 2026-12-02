---@diagnostic disable: duplicate-set-field
local Engine = require("engine.engine")

local resourcesDefinitions = require("game.config.resourceDefinitions")
local inputMaps = require("game.config.inputMaps")

local GAME_RESOLUTION = {
    width = 256,
    height = 240,
}

local profileEnabled = os.getenv("ASTRA_PROFILE") == "1"
local profileElapsed = 0
local engine = Engine.new({
    profiler = profileEnabled,
    initialScene = "mainMenu",
    resourceDefinitions = resourcesDefinitions,
    inputMaps = inputMaps,
    window = {
        width = GAME_RESOLUTION.width * 3,
        height = GAME_RESOLUTION.height * 3,
        fullscreen = false,
        resizable = false,
        vsync = true,
    },

    rendering = {
        width = GAME_RESOLUTION.width,
        height = GAME_RESOLUTION.height,
        pixelPerfect = true,
        backgroundColor = { 0.18, 0.25, 0.34 },
    },

    audio = {
        masterVolume = 0.1,
    },
})

function love.load()
    engine:load()
end

function love.update(dt)
    engine:update(dt)
    if profileEnabled then profileElapsed = profileElapsed + dt end
end

function love.draw()
    engine:draw()
    if profileEnabled and profileElapsed >= 10 then
        profileElapsed = profileElapsed % 10
        print(engine.profiler:report())
    end
end

function love.quit()
    engine:quit()
    if profileEnabled then print(engine.profiler:report()) end
end
