local _, Tradewright = ...

--- Pure maths for the small map in the Routes side pane: which minimap tiles to draw and where the
--- spots sit on them. No WoW API.
---
--- A continent is a grid of 64 × 64 tiles, each 533⅓ yards wide (Tradewright_MinimapTileData.lua
--- lists the tile textures). A position in tile units is `tx, ty`: the column and row, with the
--- fraction inside the tile. World positions run the other way round: world x grows to the north
--- and world y to the west, both 0 at the middle of the grid.
local MapTileLogic = {}
Tradewright.MapTileLogic = MapTileLogic

MapTileLogic.TILES_PER_SIDE = 64
MapTileLogic.TILE_YARDS = 1600 / 3
-- The least of a continent the map shows, in tiles, so a single spot is not drawn as a blur.
MapTileLogic.MIN_SPAN = 0.4
-- Room left around the spots, as a share of the span they cover.
MapTileLogic.MARGIN = 0.3
-- The least and most the map can be zoomed in, over the view that fits every spot.
MapTileLogic.MIN_ZOOM, MapTileLogic.MAX_ZOOM = 1, 8

local HALF_GRID = MapTileLogic.TILES_PER_SIDE / 2

--- A world position (yards, as C_Map.GetWorldPosFromMapPos gives it) in tile units: `tx, ty`.
function MapTileLogic.TilePosition(worldX, worldY)
	return HALF_GRID - worldY / MapTileLogic.TILE_YARDS, HALF_GRID - worldX / MapTileLogic.TILE_YARDS
end

--- The key of tile column `x`, row `y` in a continent's tile list.
function MapTileLogic.TileIndex(x, y)
	return y * MapTileLogic.TILES_PER_SIDE + x
end

-- The middle and size, in tiles, of the box around `points` (each `{ tx, ty }`).
local function bounds(points)
	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	for _, point in ipairs(points) do
		minX, maxX = math.min(minX, point.tx), math.max(maxX, point.tx)
		minY, maxY = math.min(minY, point.ty), math.max(maxY, point.ty)
	end
	return (minX + maxX) / 2, (minY + maxY) / 2, maxX - minX, maxY - minY
end

--- How to draw `points` (each `{ tx, ty }`, at least one) in a `width` × `height` pixel view, zoomed
--- in `zoom` times over the view that fits them all: `{ centerX, centerY, pixelsPerTile }`.
function MapTileLogic.View(points, width, height, zoom)
	local centerX, centerY, spanX, spanY = bounds(points)
	local span = math.max(spanX, spanY * width / height, MapTileLogic.MIN_SPAN) * (1 + MapTileLogic.MARGIN)
	zoom = math.max(MapTileLogic.MIN_ZOOM, math.min(MapTileLogic.MAX_ZOOM, zoom or 1))
	return { centerX = centerX, centerY = centerY, pixelsPerTile = width / span * zoom, width = width, height = height }
end

--- How far apart two points in tile units are, in yards.
function MapTileLogic.Yards(fromX, fromY, toX, toY)
	local dx, dy = toX - fromX, toY - fromY
	return math.sqrt(dx * dx + dy * dy) * MapTileLogic.TILE_YARDS
end

--- The yards from `tx, ty` to the nearest of `points` (each `{ tx, ty, spot }`), counting only
--- spots with `highlight` when there are any. nil without points.
function MapTileLogic.NearestYards(points, tx, ty)
	local anyHighlight = false
	for _, point in ipairs(points) do
		anyHighlight = anyHighlight or (point.spot and point.spot.highlight) == true
	end
	local nearest
	for _, point in ipairs(points) do
		if not anyHighlight or point.spot.highlight then
			local yards = MapTileLogic.Yards(tx, ty, point.tx, point.ty)
			nearest = nearest and math.min(nearest, yards) or yards
		end
	end
	return nearest
end

--- Where a point in tile units lands in the view: `left, top` in pixels from its top left corner.
function MapTileLogic.Pixel(view, tx, ty)
	return (tx - view.centerX) * view.pixelsPerTile + view.width / 2, (ty - view.centerY) * view.pixelsPerTile + view.height / 2
end

--- The tiles the view shows, each `{ x, y, left, top, size }` (pixels; a tile may stick out past the
--- edges, which the map clips). Only tiles inside the continent's grid.
function MapTileLogic.VisibleTiles(view)
	local halfWidth, halfHeight = view.width / 2 / view.pixelsPerTile, view.height / 2 / view.pixelsPerTile
	local firstX, lastX = math.floor(view.centerX - halfWidth), math.floor(view.centerX + halfWidth)
	local firstY, lastY = math.floor(view.centerY - halfHeight), math.floor(view.centerY + halfHeight)
	local tiles = {}
	for y = math.max(0, firstY), math.min(MapTileLogic.TILES_PER_SIDE - 1, lastY) do
		for x = math.max(0, firstX), math.min(MapTileLogic.TILES_PER_SIDE - 1, lastX) do
			local left, top = MapTileLogic.Pixel(view, x, y)
			tiles[#tiles + 1] = { x = x, y = y, left = left, top = top, size = view.pixelsPerTile }
		end
	end
	return tiles
end

return MapTileLogic
