-- Run with: lua5.1 tests/test_item_names.lua (from Tradewright root)
-- Item names: loaded in the background after login in small steps, learned when the client reports an
-- item, and kept between sessions.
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

local ITEM_COUNT = 100
local game -- The client of the current session: `{ names, asked, inCombat, timers, fire }`.

local function runTimers(count)
	for _ = 1, count do
		local callback = table.remove(game.timers, 1)
		if not callback then
			return
		end
		callback()
	end
end

-- A fresh login: the addon's file loaded anew, with `saved` as its saved names.
local function login(saved, locale)
	game = { names = {}, asked = {}, inCombat = false, timers = {}, redraws = 0 }
	local pe = { ForeverLogic = { ParseItemIDFromStorageKey = function(key) return tonumber(key:match("%d+$")) end } }
	rawset(_G, "TradewrightItemNamesDB", saved)
	rawset(_G, "GetLocale", function() return locale or "enUS" end)
	rawset(_G, "InCombatLockdown", function() return game.inCombat end)
	rawset(_G, "C_Timer", { After = function(_, callback) game.timers[#game.timers + 1] = callback end })
	rawset(_G, "CreateFrame", function()
		return { RegisterEvent = function() end, SetScript = function(_, _, handler)
			game.fire = function(...) handler(nil, ...) end
		end }
	end)
	function pe:GameItemName(id)
		game.asked[id] = (game.asked[id] or 0) + 1
		return game.names[id]
	end
	function pe:LearnItemName() end
	function pe:RedrawMarketForLoadedItems() game.redraws = game.redraws + 1 end
	function pe:RefreshVisibleItemRows() end
	function pe.GiveWay() end
	function pe:RunInBackground(work, done) done(work()) end
	function pe:GetMarketListings()
		local items = {}
		for id = 1, ITEM_COUNT do
			items["3:ah113:" .. id] = {}
		end
		return {}, items
	end
	assert(loadfile(root .. "/../Tradewright_UI/src/ui/Tradewright_ItemNames.lua"))("Tradewright_UI", pe)
	game.fire("ADDON_LOADED", "Tradewright_UI")
	game.fire("PLAYER_LOGIN")
	return pe
end

local function askedCount()
	local count = 0
	for _ in pairs(game.asked) do
		count = count + 1
	end
	return count
end

local pe = login(nil)
check("Login: nothing is asked for right away", askedCount() == 0)
game.inCombat = true
runTimers(3)
check("Combat: nothing is asked for", askedCount() == 0 and pe:GetPendingItemNameCount() == 0)
game.inCombat = false
runTimers(1)
check("Background: every auction house item waits for its name", pe:GetPendingItemNameCount() == ITEM_COUNT)
runTimers(1)
check("Progress: counted against everything listed", select(2, pe:GetPendingItemNameCount()) == ITEM_COUNT)
check("Background: one step asks for only a few items", askedCount() == 20, askedCount())
game.inCombat = true
runTimers(2)
check("Combat: loading pauses", askedCount() == 20, askedCount())
game.inCombat = false
runTimers(5)
check("Background: every item is asked for", askedCount() == ITEM_COUNT, askedCount())

local revision = pe:GetItemNameRevision()
game.names[7] = "Heart of the Wild"
game.fire("GET_ITEM_INFO_RECEIVED", 7, true)
check("Loaded item: named without being looked up again", pe:GetItemDisplayName(7, true) == "Heart of the Wild"
	and pe:GetPendingItemNameCount() == ITEM_COUNT - 1)
check("Loaded item: lists by name are out of date and the Market redraws",
	pe:GetItemNameRevision() == revision + 1 and game.redraws == 1)
local askedBefore = game.asked[8]
game.fire("GET_ITEM_INFO_RECEIVED", 8, false)
check("Item the client cannot load: not asked for again, not waited for", game.asked[8] == askedBefore
	and pe:GetPendingItemNameCount() == ITEM_COUNT - 2)

game.names[9] = "Linen Cloth"
runTimers(6)
check("Missed event: the next round finds the name", pe:GetItemDisplayName(9, true) == "Linen Cloth")
runTimers(1000)
check("Items without a name: loading ends", pe:GetPendingItemNameCount() == 0
	and select(2, pe:GetPendingItemNameCount()) == 0 and #game.timers == 0)
pe:LoadItemNames({ 10, 11 })
check("Items without a name: not started over", pe:GetPendingItemNameCount() == 0)

game.fire("PLAYER_LOGOUT")
local saved = TradewrightItemNamesDB
pe = login(saved)
check("Next session: the name is there at once", pe:GetItemDisplayName(7, true) == "Heart of the Wild" and not game.asked[7])
runTimers(2)
check("Next session: only items without a name are loaded", pe:GetPendingItemNameCount() == ITEM_COUNT - 2)
game.names[7] = "Heart of the Forest"
game.fire("GET_ITEM_INFO_RECEIVED", 7, true)
check("Renamed by a patch: corrected when the client loads it", pe:GetItemDisplayName(7, true) == "Heart of the Forest")
pe = login(saved, "deDE")
check("Another language: saved names are not used", pe:GetItemDisplayName(7, true) == "#7")

if failed > 0 then
	print(failed .. " item name check(s) failed")
	os.exit(1)
end
print("All item name checks passed")
