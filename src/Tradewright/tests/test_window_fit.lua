-- Run with: lua5.1 tests/test_window_fit.lua (from Tradewright root)
-- The Tradewright window stays inside the screen.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."

local pe = {}
local chunk, err = loadfile(root .. "/../Tradewright_UI/src/ui/Tradewright_WindowFit.lua")
assert(chunk, err)
chunk("Tradewright_UI", pe)
local Fit = pe.WindowFit.Fit

local big = Fit({ width = 1300, height = 900, scale = 1.2 }, 2560, 1440)
assert(big.width == 1300 and big.height == 900 and big.scale == 1.2, "room for it all: kept as saved")

local handheld = Fit({ width = 1343, height = 980, scale = 1 }, 1365, 768)
assert(handheld.scale == 1 and handheld.width == 1343 and handheld.height == 758, "size gives way before scale")

for _, screen in ipairs({ { 1365, 768 }, { 1228, 768 }, { 950, 535 }, { 800, 900 }, { 2560, 1440 } }) do
	for _, scale in ipairs({ 0.9, 1, 1.2 }) do
		local fit = Fit({ width = 1400, height = 980, scale = scale }, screen[1], screen[2])
		assert(fit.width * fit.scale <= screen[1] and fit.height * fit.scale <= screen[2], "inside the screen")
		assert(fit.width >= 860 and fit.height >= 580 and fit.scale <= scale, "never under the smallest size")
		assert(fit.maxWidth >= fit.width and fit.maxHeight >= fit.height, "resizing allows the fitted size")
	end
end
print("OK  window fit")
