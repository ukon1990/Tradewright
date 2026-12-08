-- Run with: lua5.1 tests/test_gamepad_logic.lua (from Tradewright root)
-- Which control the d-pad moves to, and how far a list scrolls to show it.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."

local pe = {}
local chunk, err = loadfile(root .. "/src/util/Tradewright_GamepadLogic.lua")
assert(chunk, err)
chunk("Tradewright", pe)
local Logic = pe.GamepadLogic

local function target(name, left, bottom, width, height)
	return { name = name, box = { left = left, right = left + width, bottom = bottom, top = bottom + height } }
end

-- Two tabs over a table of two wide rows, each with a button at its right end.
local tabLeft, tabRight = target("tabLeft", 0, 200, 80, 20), target("tabRight", 90, 200, 80, 20)
local rowOne, rowTwo = target("rowOne", 0, 150, 600, 20), target("rowTwo", 0, 130, 600, 20)
local buttonOne, buttonTwo = target("buttonOne", 540, 152, 50, 16), target("buttonTwo", 540, 132, 50, 16)
local all = { tabLeft, tabRight, rowOne, rowTwo, buttonOne, buttonTwo }

local function expect(from, direction, wanted)
	local got = Logic.PickTarget(from.box, all, direction)
	assert(got == wanted, from.name .. " " .. direction .. ": got " .. tostring(got and got.name))
end
expect(tabLeft, "right", tabRight)
expect(tabLeft, "left", nil)
expect(tabLeft, "up", nil)
expect(tabLeft, "down", rowOne)
expect(rowOne, "down", rowTwo)
expect(rowOne, "right", buttonOne)
expect(buttonOne, "down", buttonTwo)
expect(buttonTwo, "up", buttonOne)
expect(buttonOne, "left", rowOne)
expect(rowTwo, "down", nil)

assert(Logic.Nearest(target("", 545, 130, 50, 16).box, all) == buttonTwo, "nearest by centre")
assert(Logic.Nearest(rowOne.box, {}) == nil, "nothing to focus")

local view = target("view", 0, 100, 600, 100).box
assert(Logic.ScrollToReveal(target("", 0, 120, 600, 20).box, view) == 0, "in view")
assert(Logic.ScrollToReveal(target("", 0, 90, 600, 20).box, view) == 10, "below: scrolls down")
assert(Logic.ScrollToReveal(target("", 0, 195, 600, 20).box, view) == -15, "above: scrolls up")
assert(Logic.IsCenterInside(target("", 0, 95, 600, 20).box, view), "half shown counts as seen")
assert(not Logic.IsCenterInside(target("", 0, 60, 600, 20).box, view), "scrolled out")

local tabs = { "overview", "market", "settings" }
assert(Logic.Cycle(tabs, "overview", 1) == "market")
assert(Logic.Cycle(tabs, "settings", 1) == "overview", "wraps forward")
assert(Logic.Cycle(tabs, "overview", -1) == "settings", "wraps back")
assert(Logic.Cycle(tabs, "gone", 1) == "overview", "unknown tab: the first")
print("OK  gamepad logic")
