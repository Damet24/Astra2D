local CollisionFilter = require("engine.physics.collisionFilter")

local function newFixture()
    local fixture = { categoryCalls = 0, maskCalls = 0 }
    function fixture:setCategory(...)
        self.categoryCalls = self.categoryCalls + 1
        self.categories = { ... }
    end
    function fixture:setMask(...)
        self.maskCalls = self.maskCalls + 1
        self.ignored = { ... }
    end
    return fixture
end

local function assertList(actual, expected)
    assert(actual and #actual == #expected, "unexpected category count")
    for i, value in ipairs(expected) do
        assert(actual[i] == value, "unexpected category at index " .. i)
    end
end

local function assertInvalid(collider, message)
    local ok, err = pcall(CollisionFilter.apply, newFixture(), collider)
    assert(not ok and tostring(err):find(message, 1, true), "expected error: " .. message)
end

-- A missing mask leaves Box2D's existing mask untouched.
local fixture = newFixture()
CollisionFilter.apply(fixture)
assertList(fixture.categories, { 1 })
assert(fixture.categoryCalls == 1 and fixture.maskCalls == 0)

fixture = newFixture()
CollisionFilter.apply(fixture, { layer = { 16, 1, 16, 4, 1 } })
assertList(fixture.categories, { 16, 1, 4 })
assert(fixture.maskCalls == 0)

-- Engine masks are allowed categories, whereas LÖVE masks are ignored categories.
fixture = newFixture()
CollisionFilter.apply(fixture, { layer = { 2 }, mask = { 16, 1, 2, 2 } })
assertList(fixture.categories, { 2 })
assertList(fixture.ignored, { 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 })
assert(fixture.maskCalls == 1)

fixture = newFixture()
CollisionFilter.apply(fixture, { mask = {} })
assertList(fixture.ignored, { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 })

fixture = newFixture()
CollisionFilter.apply(fixture, { mask = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 } })
assert(fixture.maskCalls == 1)
assertList(fixture.ignored, {})

assertInvalid({ layer = {} }, "layer must contain at least one category")
for _, field in ipairs({ "layer", "mask" }) do
    assertInvalid({ [field] = "1" }, field .. " must be a table")
    for _, value in ipairs({ 0, 17, -1, 1.5, "1", false }) do
        assertInvalid({ [field] = { value } }, field .. " categories must be integers between 1 and 16")
    end
end

print("collision filter tests passed")
