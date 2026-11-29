local Tradewright = select(2, ...)

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The small map in the Routes side pane: where the picked mob or node was looted, drawn on the
-- game's minimap tiles of that zone, in any zone (Tradewright_MapTileLogic.lua places them). Spots
-- show their name and coordinates on hover and set the waypoint on click. Nothing is drawn on the
-- game's own map or minimap.
-- The tile list ships for Forever only (Tradewright_MinimapTileData.lua): retail tiles are other
-- files, so retail shows a note instead of a map.

local MapTileLogic = Tradewright.MapTileLogic

local MAP_HEIGHT = 150
local BAR_HEIGHT = 18
local DOT_SIZE = 7
local HIGHLIGHT_DOT_SIZE = 9
local PLAYER_SIZE = 14
local ZOOM_STEP = 2
-- The arrow follows the player this often while the map is shown.
local PLAYER_UPDATE_SEC = 0.5
-- Spots lie above the tiles; the bar and buttons above the spots, so a spot never takes their click.
local DOT_LEVEL, HIGHLIGHT_DOT_LEVEL, OVERLAY_LEVEL = 2, 3, 6
local PLAYER_ARROW = "Interface\\Minimap\\MinimapArrow"
-- A white disc, tinted per spot; a dark one under it rings the spot so it shows on any tile.
local DISC = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
local RING_WIDTH = 1.5
-- A place only seen is drawn as a ring, which needs to be thicker to read as one.
local SEEN_RING_WIDTH = 2.5

local function tileData()
	return not Tradewright.IS_RETAIL and Tradewright.MINIMAP_TILE_DATA or nil
end

-- A position on a zone map as a continent and tile units, or nil when the client cannot tell.
local function tilePositionOf(mapID, x, y)
	if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D and mapID) then
		return nil
	end
	local continentID, world = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(x, y))
	if not (continentID and world) then
		return nil
	end
	local worldX, worldY = world:GetXY()
	local tx, ty = MapTileLogic.TilePosition(worldX, worldY)
	return continentID, tx, ty
end

-- ---------- Drawing ----------

local function acquire(pool, index, create)
	pool[index] = pool[index] or create()
	return pool[index]
end

local function hideFrom(pool, first)
	for index = first, #pool do
		pool[index]:Hide()
	end
end

local function drawTiles(map, view, tiles)
	local count = 0
	for _, tile in ipairs(MapTileLogic.VisibleTiles(view)) do
		local fileID = tiles[MapTileLogic.TileIndex(tile.x, tile.y)]
		if fileID then
			count = count + 1
			local texture = acquire(map.tiles, count, function() return map.canvas:CreateTexture(nil, "ARTWORK") end)
			texture:SetTexture(fileID)
			texture:ClearAllPoints()
			texture:SetPoint("TOPLEFT", map.canvas, "TOPLEFT", tile.left, -tile.top)
			texture:SetSize(tile.size, tile.size)
			texture:Show()
		end
	end
	hideFrom(map.tiles, count + 1)
end

local function showSpotTooltip(dot)
	GameTooltip:SetOwner(dot, "ANCHOR_RIGHT")
	GameTooltip:SetText(dot.spot.name or "")
	-- A seen place is where the player stood when the mob came into view, so only about there.
	GameTooltip:AddLine(dot.spot.seen and L["Seen about here"] or L["Looted here"], 0.66, 0.69, 0.72)
	GameTooltip:AddLine(string.format(L["%.1f, %.1f · click to set the waypoint"], dot.spot.x * 100, dot.spot.y * 100), 0.66, 0.69, 0.72)
	GameTooltip:Show()
end

local function newDot(pe, map)
	local dot = CreateFrame("Button", nil, map.canvas)
	dot.ring = dot:CreateTexture(nil, "ARTWORK")
	dot.ring:SetTexture(DISC)
	dot.ring:SetVertexColor(0.05, 0.06, 0.07, 0.9)
	dot.fill = dot:CreateTexture(nil, "OVERLAY")
	dot.fill:SetAllPoints()
	dot.fill:SetTexture(DISC)
	dot:SetScript("OnEnter", showSpotTooltip)
	dot:SetScript("OnLeave", function() GameTooltip:Hide() end)
	dot:SetScript("OnClick", function(self)
		pe:SetWaypointTo(self.spot, self.spot.name)
	end)
	return dot
end

-- A looted place is a filled disc with a dark ring; a place only seen is a coloured ring around a
-- dark middle. Picked ones are gold, the others grey.
local function paintDot(pe, dot, spot)
	local color = spot.highlight and "gold" or "textMuted"
	local width = spot.seen and SEEN_RING_WIDTH or RING_WIDTH
	dot.ring:ClearAllPoints()
	dot.ring:SetPoint("TOPLEFT", -width, width)
	dot.ring:SetPoint("BOTTOMRIGHT", width, -width)
	if spot.seen then
		pe:TintTexture(dot.ring, color, 1)
		dot.fill:SetVertexColor(0.05, 0.06, 0.07, 0.9)
	else
		dot.ring:SetVertexColor(0.05, 0.06, 0.07, 0.9)
		pe:TintTexture(dot.fill, color, 1)
	end
end

-- Grey spots first, so the picked ones lie on top.
local function drawDots(pe, map, view, points)
	table.sort(points, function(a, b) return (a.spot.highlight and 1 or 0) < (b.spot.highlight and 1 or 0) end)
	for index, point in ipairs(points) do
		local dot = acquire(map.dots, index, function() return newDot(pe, map) end)
		local size = point.spot.highlight and HIGHLIGHT_DOT_SIZE or DOT_SIZE
		local left, top = MapTileLogic.Pixel(view, point.tx, point.ty)
		dot.spot = point.spot
		dot:SetSize(size, size)
		dot:ClearAllPoints()
		dot:SetPoint("CENTER", map.canvas, "TOPLEFT", left, -top)
		dot:SetFrameLevel(map.canvas:GetFrameLevel() + (point.spot.highlight and HIGHLIGHT_DOT_LEVEL or DOT_LEVEL))
		paintDot(pe, dot, point.spot)
		dot:Show()
	end
	hideFrom(map.dots, #points + 1)
end

-- Where the player is, in tile units, when on the continent drawn (`map.continentID`); else nil.
local function playerPoint(map)
	local place = Tradewright:GetPlayerPlace()
	local continentID, tx, ty = tilePositionOf(place.mapID, place.x, place.y)
	if continentID == nil or continentID ~= map.continentID then
		return nil
	end
	return { tx = tx, ty = ty }
end

-- "340 yd to the nearest spot", or that the player is on another continent or inside.
local function distanceText(map, player)
	if not player then
		return L["you are elsewhere"]
	end
	local yards = MapTileLogic.NearestYards(map.points, player.tx, player.ty)
	return yards and string.format(L["%s yd away"], Tradewright:FormatNumberGrouped(math.floor(yards + 0.5))) or ""
end

-- The player as the minimap arrow, when on the continent drawn, and how far the spots are.
local function drawPlayer(map)
	local player = map.view and playerPoint(map)
	map.distance:SetText(map.view and distanceText(map, player) or "")
	map.player:SetShown(player ~= nil)
	if player then
		local left, top = MapTileLogic.Pixel(map.view, player.tx, player.ty)
		map.player:ClearAllPoints()
		map.player:SetPoint("CENTER", map.canvas, "TOPLEFT", left, -top)
		map.player:SetRotation(GetPlayerFacing and GetPlayerFacing() or 0)
	end
end

-- The points the view fits: the spots, and the player too while Me is on.
local function viewPoints(map, points)
	local player = map.showPlayer and playerPoint(map)
	if not player then
		return points
	end
	local all = { player }
	for _, point in ipairs(points) do
		all[#all + 1] = point
	end
	return all
end

-- ---------- One zone ----------

-- The spots of a zone in tile units, and the continent they are on.
local function zonePoints(zone)
	local points, continentID = {}, nil
	for _, spot in ipairs(zone.spots) do
		local continent, tx, ty = tilePositionOf(zone.mapID, spot.x, spot.y)
		if continent then
			continentID = continentID or continent
			points[#points + 1] = { spot = spot, tx = tx, ty = ty }
		end
	end
	return points, continentID
end

local function showNote(map, text)
	map.view = nil
	map.note:SetText(text)
	map.note:Show()
	hideFrom(map.tiles, 1)
	hideFrom(map.dots, 1)
	map.player:Hide()
end

local function barText(pe, map, zone)
	local highlighted = 0
	for _, spot in ipairs(zone.spots) do
		highlighted = highlighted + (spot.highlight and 1 or 0)
	end
	local text = string.format(L["%s · %d spots"], pe:GetMapName(zone.mapID) or L["Unknown zone"], highlighted)
	if #map.zones > 1 then
		text = text .. string.format(L["  ·  %d of %d zones"], map.zoneIndex, #map.zones)
	end
	return text
end

-- The zone's name and spots, and the zone buttons when there is more than one zone.
local function showBar(pe, map, zone)
	map.previous:SetShown(#map.zones > 1)
	map.next:SetShown(#map.zones > 1)
	map.barText:SetText(zone and barText(pe, map, zone) or "")
end

local function redraw(pe, map)
	local width, height = map.canvas:GetWidth(), map.canvas:GetHeight()
	if width <= 0 or height <= 0 then
		return -- not laid out yet; OnSizeChanged draws it
	end
	local zone = map.zones[map.zoneIndex]
	showBar(pe, map, zone)
	if not zone then
		return showNote(map, map.emptyText or L["No places kept"])
	end
	local points, continentID = zonePoints(zone)
	local tiles = continentID and tileData() and tileData()[continentID]
	if not (tiles and points[1]) then
		return showNote(map, L["No map of this zone on this client"])
	end
	map.note:Hide()
	map.continentID, map.points = continentID, points
	local view = MapTileLogic.View(viewPoints(map, points), width, height, map.zoom)
	map.view = view
	drawTiles(map, view, tiles)
	drawDots(pe, map, view, points)
	drawPlayer(map)
end

-- ---------- Building ----------

local function stepZone(pe, map, step)
	map.zoneIndex = (map.zoneIndex - 1 + step) % #map.zones + 1
	map.zoom = 1
	redraw(pe, map)
end

local function toggleShowPlayer(pe, map)
	map.showPlayer = not map.showPlayer
	pe:StyleShellButton(map.me, map.showPlayer)
	redraw(pe, map)
end

local function setZoom(pe, map, factor)
	map.zoom = math.max(MapTileLogic.MIN_ZOOM, math.min(MapTileLogic.MAX_ZOOM, map.zoom * factor))
	redraw(pe, map)
end

-- The zone bar above the canvas, and the zoom buttons over it, on a frame above the spots.
local function buildOverlay(pe, map)
	local overlay = CreateFrame("Frame", nil, map)
	overlay:SetAllPoints()
	overlay:SetFrameLevel(map.canvas:GetFrameLevel() + OVERLAY_LEVEL)
	map.next = pe:CreateButton(overlay, "›", function() stepZone(pe, map, 1) end, { small = true, width = 18 })
	map.next:SetPoint("TOPRIGHT", -1, -1)
	map.previous = pe:CreateButton(overlay, "‹", function() stepZone(pe, map, -1) end, { small = true, width = 18 })
	map.previous:SetPoint("RIGHT", map.next, "LEFT", -1, 0)
	map.distance = pe:CreateText(overlay, "GameFontHighlightSmall", "textMuted", "RIGHT")
	map.distance:SetPoint("RIGHT", map.previous, "LEFT", -6, 0)
	map.barText = pe:CreateText(overlay, "GameFontHighlightSmall")
	map.barText:SetPoint("TOPLEFT", 6, -3)
	map.barText:SetPoint("RIGHT", map.distance, "LEFT", -6, 0)
	map.me = pe:CreateButton(overlay, L["Me"], function() toggleShowPlayer(pe, map) end,
		{ small = true, width = 28, tooltip = L["Fit where you are into the map too, to see the way there."] })
	map.zoomIn = pe:CreateButton(overlay, "+", function() setZoom(pe, map, ZOOM_STEP) end, { small = true, width = 20 })
	map.zoomIn:SetPoint("BOTTOMRIGHT", -4, 26)
	map.me:SetPoint("BOTTOM", map.zoomIn, "TOP", 0, 2)
	map.zoomOut = pe:CreateButton(overlay, "-", function() setZoom(pe, map, 1 / ZOOM_STEP) end, { small = true, width = 20 })
	map.zoomOut:SetPoint("TOP", map.zoomIn, "BOTTOM", 0, -2)
	map.note = pe:CreateText(overlay, "GameFontHighlightSmall", "textMuted", "CENTER")
	map.note:SetPoint("LEFT", 10, 0)
	map.note:SetPoint("RIGHT", -10, 0)
end

local function followPlayer(map)
	local elapsed = 0
	map:SetScript("OnUpdate", function(_, delta)
		elapsed = elapsed + delta
		if elapsed >= PLAYER_UPDATE_SEC then
			elapsed = 0
			drawPlayer(map)
		end
	end)
end

--- A small map for a side pane. `map:SetZones(zones, emptyText)` shows `zones = { { mapID, spots =
--- { { mapID, x, y, name, highlight }, … } }, … }`, starting at the first zone that has a spot with
--- `highlight`; `emptyText` says why when there is none.
function Tradewright:CreatePlaceMap(parent)
	local pe = self
	local theme = pe:GetTheme()
	local map = CreateFrame("Frame", nil, parent)
	map:SetHeight(MAP_HEIGHT)
	pe:AddSurface(map, theme.surface2, theme.borderSubtle)
	-- Inside the border and below the zone bar, so tiles cover neither.
	map.canvas = CreateFrame("Frame", nil, map)
	map.canvas:SetPoint("TOPLEFT", 1, -BAR_HEIGHT)
	map.canvas:SetPoint("BOTTOMRIGHT", -1, 1)
	map.canvas:SetClipsChildren(true)
	map.tiles, map.dots, map.zones, map.zoneIndex, map.zoom = {}, {}, {}, 1, 1
	map.player = map.canvas:CreateTexture(nil, "OVERLAY", nil, 7)
	map.player:SetTexture(PLAYER_ARROW)
	map.player:SetSize(PLAYER_SIZE, PLAYER_SIZE)
	buildOverlay(pe, map)
	followPlayer(map)
	map.canvas:SetScript("OnSizeChanged", function() redraw(pe, map) end)
	function map:SetZones(zones, emptyText)
		self.zones, self.emptyText, self.zoneIndex, self.zoom = zones, emptyText, 1, 1
		for index, zone in ipairs(zones) do
			if zone.highlighted then
				self.zoneIndex = index
				break
			end
		end
		redraw(pe, self)
	end
	return map
end

--- `places` lists (`{ { mapID, x, y }, … }`, with the name each is shown by) as zones for SetZones.
--- `groups = { { places, name, highlight, seen }, … }`; `seen` marks places where a mob was seen,
--- not looted.
function Tradewright:PlaceMapZones(groups)
	local zones, byMap = {}, {}
	for _, group in ipairs(groups) do
		for _, place in ipairs(group.places) do
			local zone = byMap[place[1]]
			if not zone then
				zone = { mapID = place[1], spots = {} }
				byMap[place[1]] = zone
				zones[#zones + 1] = zone
			end
			zone.spots[#zone.spots + 1] = {
				mapID = place[1], x = place[2], y = place[3], name = group.name, highlight = group.highlight, seen = group.seen,
			}
			zone.highlighted = zone.highlighted or group.highlight
		end
	end
	return zones
end
