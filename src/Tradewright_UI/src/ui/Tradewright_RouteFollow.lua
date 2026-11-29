local Tradewright = select(2, ...)

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Following a farming route: the waypoint arrow points at one spot of the route at a time, nearest
-- first. A spot counts as reached when the player loots there or comes close; then the arrow moves on
-- and chat says so. Only the waypoint is set: nothing moves, targets or loots for the player.
-- The route followed is kept for the session only.

local RouteLogic = Tradewright.RouteLogic

local CHECK_SEC = 2

-- `{ title, spots = { { mapID, x, y, name }, … }, index, startedAt }`, or nil.
local followed
local ticker

local function coords(spot)
	return string.format("%.1f, %.1f", spot.x * 100, spot.y * 100)
end

local function changed(pe)
	if pe.RefreshFarmWindow then
		pe:RefreshFarmWindow()
	end
end

-- Points the arrow at the spot now wanted. Returns whether a waypoint was set.
local function pointAtSpot(pe)
	local spot = followed.spots[followed.index]
	return pe:SetWaypointTo(spot, spot.name .. " (" .. followed.title .. ")")
end

local function waypointNote(marked)
	return marked and L[" Waypoint set."] or ""
end

local function stopTicker()
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
end

--- The route being followed: `{ title, spots, index, startedAt }`, or nil.
function Tradewright:GetFollowedRoute()
	return followed
end

--- Stops following the route; the last waypoint stays where it is.
function Tradewright:StopRoute()
	followed = nil
	stopTicker()
	changed(self)
end

-- Moves on to the next spot, or ends the route after the last one. `how` is the chat text for the
-- spot just left ("Spot %d looted.", "Spot %d reached." or "Spot %d skipped.").
local function nextSpot(pe, how)
	local done = followed.index
	if done >= #followed.spots then
		local minutes = math.floor((time() - followed.startedAt) / 60 + 0.5)
		pe:PrintMessage(string.format(L["Route done: %d spots in %d min."], #followed.spots, minutes))
		pe:StopRoute()
		return
	end
	followed.index = done + 1
	local spot = followed.spots[followed.index]
	pe:PrintMessage(string.format(how, done) .. " " .. string.format(L["Next: %s, %s."], spot.name, coords(spot))
		.. waypointNote(pointAtSpot(pe)))
	changed(pe)
end

local function checkReached(pe)
	local spot = followed and followed.spots[followed.index]
	if spot and RouteLogic.IsSpotReached(spot, pe:GetPlayerPlace()) then
		nextSpot(pe, L["Spot %d reached."])
	end
end

--- Starts following a route: `spots = { { mapID, x, y, name }, … }` on one map, put in walking
--- order from where the player stands (RouteLogic.OrderSpots). Says the first spot in chat.
function Tradewright:FollowRoute(title, spots)
	if not spots[1] then
		return
	end
	local here = self:GetPlayerPlace()
	local from = here.mapID == spots[1].mapID and here or nil
	followed = { title = title, spots = RouteLogic.OrderSpots(spots, from), index = 1, startedAt = time() }
	local spot = followed.spots[1]
	self:PrintMessage(string.format(L["Following %s: %d spots. First: %s, %s."], title, #spots, spot.name, coords(spot))
		.. waypointNote(pointAtSpot(self)))
	stopTicker()
	ticker = C_Timer.NewTicker(CHECK_SEC, function() checkReached(self) end)
	if self.ShowFarmWindow then
		self:ShowFarmWindow()
	end
	changed(self)
end

--- Leaves the spot the arrow points at for the next one.
function Tradewright:SkipRouteSpot()
	if followed then
		nextSpot(self, L["Spot %d skipped."])
	end
end

--- A loot at `place` (called by Tradewright:RecordLootSighting): looting at the wanted spot reaches it.
function Tradewright:NoteRouteLoot(place)
	local spot = followed and followed.spots[followed.index]
	if spot and RouteLogic.IsSpotReached(spot, place) then
		nextSpot(self, L["Spot %d looted."])
	end
end

--- Fact rows for the farm window while a route is followed: the spot wanted and where it is.
function Tradewright:FollowedRouteRows()
	if not followed then
		return {}
	end
	local spot = followed.spots[followed.index]
	return {
		{ L["Route"], string.format(L["Spot %d of %d"], followed.index, #followed.spots) },
		{ spot.name, coords(spot) },
	}
end
