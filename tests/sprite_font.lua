local SpriteFont = require("engine.graphics.spriteFont")

local image = {}
local quads = { {}, {}, {}, {} }
local glyphs = { A = 1, a = 2, B = 3, ["?"] = 4, X = 99 }

local function invalid(config, expected)
	local ok, message = pcall(SpriteFont.new, config)
	assert(not ok and tostring(message):find(expected, 1, true), tostring(message))
end
invalid({}, "image is required")
invalid({ image = image }, "quads are required")
invalid({ image = image, quads = quads }, "glyphs is required")

local default = SpriteFont.new({ image = image, quads = quads, glyphs = glyphs })
assert(default.image == image and default.quads == quads and default.glyphs == glyphs)
assert(default.glyphWidth == 8 and default.glyphHeight == 8)
assert(default.spacing == 0 and default.lineHeight == 8)
assert(default.fallback == nil and default.uppercase == false)
assert(default:_getGlyph("A") == quads[1] and default:_getGlyph("a") == quads[2])
assert(default:_getGlyph("z") == nil and default:_getGlyph("X") == nil)
assert(default:getWidth("") == 0 and default:getWidth("aA") == 16)
assert(default:getHeight("") == 8 and default:getHeight("a\n") == 16)

local font = SpriteFont.new({
	image = image,
	quads = quads,
	glyphs = glyphs,
	glyphWidth = 6,
	glyphHeight = 10,
	spacing = 2,
	lineHeight = 13,
	fallback = "?",
	uppercase = true,
})
assert(font.image == image and font.quads == quads and font.glyphs == glyphs)
assert(font.glyphWidth == 6 and font.glyphHeight == 10 and font.spacing == 2 and font.lineHeight == 13)
assert(font.fallback == "?" and font.uppercase == true)
assert(font:_getGlyph("a") == quads[1] and font:_getGlyph("b") == quads[3])
assert(font:_getGlyph("z") == quads[4] and font:_getGlyph("?") == quads[4])
assert(font:_getGlyph("x") == nil) -- A mapped index without a quad does not trigger fallback.

local lowercaseFallback = SpriteFont.new({
	image = image, quads = quads, glyphs = glyphs, fallback = "a", uppercase = true,
	glyphHeight = 11,
})
assert(lowercaseFallback.lineHeight == 11)
assert(lowercaseFallback:_getGlyph("z") == quads[2]) -- The fallback key is not uppercased.
local missingFallback = SpriteFont.new({ image = image, quads = quads, glyphs = glyphs, fallback = "missing" })
assert(missingFallback:_getGlyph("z") == nil)

assert(font:getWidth("") == 0 and font:getWidth("\n\n") == 0)
assert(font:getWidth("a") == 6 and font:getWidth("aZ?") == 22)
assert(font:getWidth("a\nBBB\n\n?") == 22 and font:getWidth("BBB\na") == 22)
assert(font:getWidth("\nBB\n") == 14 and font:getWidth(" ") == 6)
assert(font:getHeight("") == 13 and font:getHeight("\n") == 26)
assert(font:getHeight("a\nBBB\n\n?") == 52 and font:getHeight("\nBB\n") == 39)

local previousLove = love
local calls = {}
love = { graphics = { draw = function(...)
	assert(select("#", ...) == 7)
	table.insert(calls, { ... })
end } }

local function checkDraw(index, quad, x, y, scale)
	local call = assert(calls[index], "missing draw call " .. index)
	assert(call[1] == image and call[2] == quad)
	assert(call[3] == x and call[4] == y and call[5] == 0)
	assert(call[6] == scale and call[7] == scale)
end

font:draw("aZ\n\nB!", 10, 20, 2)
assert(#calls == 4)
checkDraw(1, quads[1], 10, 20, 2)
checkDraw(2, quads[4], 26, 20, 2)
checkDraw(3, quads[3], 10, 72, 2)
checkDraw(4, quads[4], 26, 72, 2)

calls = {}
font:draw("bax", -3, 5)
assert(#calls == 2)
checkDraw(1, quads[3], -3, 5, 1)
checkDraw(2, quads[1], 5, 5, 1)

calls = {}
default:draw("A~B\n a", 4, 7)
assert(#calls == 3)
checkDraw(1, quads[1], 4, 7, 1)
checkDraw(2, quads[3], 20, 7, 1)
checkDraw(3, quads[2], 12, 15, 1)

calls = {}
font:draw("\n", 0, 0)
font:draw("", 0, 0)
assert(#calls == 0)
love = previousLove

print("sprite font tests passed")
