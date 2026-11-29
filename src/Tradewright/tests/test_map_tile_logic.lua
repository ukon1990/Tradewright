-- Run with: lua5.1 tests/test_map_tile_logic.lua (from Tradewright root)
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."

local failed = 0
local function check(name, cond, detail)
	if cond then
		print("OK  " .. name)
	else
		failed = failed + 1
		print("FAIL " .. name .. (detail and (" — " .. tostring(detail)) or ""))
	end
end

local pe = {}
local chunk, err = loadfile(root .. "/src/util/Tradewright_MapTileLogic.lua")
assert(chunk, err)
chunk("Tradewright", pe)
local ML = pe.MapTileLogic
local function near(a, b)
	return math.abs(a - b) < 1e-6
end

-- Positions
do
	local tx, ty = ML.TilePosition(0, 0)
	check("Tile position: the world's middle is the grid's middle", tx == 32 and ty == 32)
	tx, ty = ML.TilePosition(ML.TILE_YARDS, -2 * ML.TILE_YARDS)
	check("Tile position: north is a lower row, east a higher column", near(tx, 34) and near(ty, 31))
	check("Tile index: row by row", ML.TileIndex(35, 20) == 20 * 64 + 35)
end

-- The view
do
	local points = { { tx = 35.2, ty = 20.4 }, { tx = 36.2, ty = 20.9 } }
	local view = ML.View(points, 300, 150, 1)
	check("View: centred on the spots", near(view.centerX, 35.7) and near(view.centerY, 20.65))
	local left1 = ML.Pixel(view, 35.2, 20.4)
	local left2 = ML.Pixel(view, 36.2, 20.9)
	check("View: every spot fits, with room around", left1 > 0 and left2 < 300 and left1 > 20)
	local zoomed = ML.View(points, 300, 150, 2)
	check("View: zoom in doubles the scale", near(zoomed.pixelsPerTile, view.pixelsPerTile * 2))
	check("View: zoom stays within its limits", near(ML.View(points, 300, 150, 100).pixelsPerTile, view.pixelsPerTile * ML.MAX_ZOOM))
	local single = ML.View({ { tx = 10.5, ty = 10.5 } }, 300, 150, 1)
	check("View: one spot still shows some land around it", near(single.pixelsPerTile, 300 / (ML.MIN_SPAN * (1 + ML.MARGIN))))
	local px, py = ML.Pixel(single, 10.5, 10.5)
	check("View: a lone spot sits in the middle", near(px, 150) and near(py, 75))
end

-- Distance
do
	check("Yards: one tile is 533 yards", near(ML.Yards(10, 10, 11, 10), ML.TILE_YARDS))
	local points = {
		{ tx = 10, ty = 10.5, spot = { highlight = false } },
		{ tx = 12, ty = 10, spot = { highlight = true } },
		{ tx = 13, ty = 10, spot = { highlight = true } },
	}
	check("Nearest: only the picked spots count when there are any", near(ML.NearestYards(points, 10, 10), 2 * ML.TILE_YARDS))
	points[2].spot.highlight, points[3].spot.highlight = false, false
	check("Nearest: else every spot", near(ML.NearestYards(points, 10, 10), 0.5 * ML.TILE_YARDS))
	check("Nearest: none without spots", ML.NearestYards({}, 10, 10) == nil)
end

-- Tiles
do
	local view = ML.View({ { tx = 35.2, ty = 20.4 }, { tx = 36.2, ty = 20.9 } }, 300, 150, 1)
	local tiles = ML.VisibleTiles(view)
	local found = {}
	for _, tile in ipairs(tiles) do
		found[tile.x .. "_" .. tile.y] = tile
	end
	check("Tiles: the ones under the spots are drawn", found["35_20"] ~= nil and found["36_20"] ~= nil)
	check("Tiles: none far away", found["30_20"] == nil and #tiles <= 9)
	local left, top = ML.Pixel(view, 35, 20)
	check("Tiles: placed at their top left corner", near(found["35_20"].left, left) and near(found["35_20"].top, top)
		and near(found["35_20"].size, view.pixelsPerTile))
	local edge = ML.VisibleTiles(ML.View({ { tx = 0.1, ty = 0.1 } }, 300, 150, 1))
	check("Tiles: none outside the grid", edge[1].x == 0 and edge[1].y == 0)
end

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All map tile logic checks passed")
