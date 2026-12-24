local _, Tradewright = ...

-- Item names. Prices are saved and downloaded by item ID, and the client only knows the names of items
-- it has loaded, which it does when asked. So the names of everything on the auction house are asked
-- for in the background after login, and kept in a saved file of their own for the next session.

local START_DELAY_SEC = 15
local STEP_SEC = 0.1
local ITEMS_PER_STEP = 20
local COMBAT_RETRY_SEC = 5
-- Items still unnamed are asked for again after a pause; some never get a name.
local ROUND_PAUSE_SEC = 10
local MAX_ROUNDS = 5

local nameCache = {}
-- Goes up whenever an item's name becomes known or changes (GetItemNameRevision).
local nameRevision = 0
-- Visible items asked for by GetItemDisplayName: the rows on screen are redrawn when they arrive.
local requested = {}
local redrawPending = false

-- Background loading: `list` is walked from `position`, `waiting` holds the items still unnamed, and
-- `seen` every item listed this session, so none is started over once given up on. `count` items of
-- `total` still wait.
local loading = { list = {}, position = 1, round = 1, waiting = {}, count = 0, total = 0, seen = {}, running = false }

local function rememberName(pe, id, name)
	if nameCache[id] ~= name then
		nameCache[id] = name
		nameRevision = nameRevision + 1
		pe:LearnItemName(id, name)
	end
end

local function stopWaiting(id)
	if loading.waiting[id] then
		loading.waiting[id] = nil
		loading.count = loading.count - 1
	end
end

-- Asks the client to load an unknown item, once until it answers.
local function requestItemData(id)
	if type(id) == "number" and not requested[id] and C_Item and C_Item.RequestLoadItemDataByID then
		requested[id] = true
		pcall(C_Item.RequestLoadItemDataByID, id)
	end
end

-- `noRequest`: for bulk list building, where unknown items must not redraw the visible rows.
function Tradewright:GetItemDisplayName(itemID, noRequest)
	if not itemID then
		return "?"
	end
	local id = tonumber(itemID) or itemID
	if nameCache[id] then
		return nameCache[id]
	end
	local name = self:GameItemName(id)
	if name then
		rememberName(self, id, name)
		return name
	end
	if not noRequest then
		requestItemData(id)
	end
	return self:ItemNamePlaceholder(itemID)
end

--- Goes up whenever another item's name is learned: lists kept sorted by name are out of date then.
function Tradewright:GetItemNameRevision()
	return nameRevision
end

-- What GetItemDisplayName shows until the client has loaded the item.
function Tradewright:ItemNamePlaceholder(itemID)
	return "#" .. tostring(itemID)
end

--- How many items are still being named in the background, and of how many; 0 when done.
function Tradewright:GetPendingItemNameCount()
	return loading.count, loading.total
end

-- The items still unnamed become the next round's list. False when loading is over.
local function startNextRound()
	local remaining = {}
	for id in pairs(loading.waiting) do
		remaining[#remaining + 1] = id
	end
	loading.list, loading.position, loading.round = remaining, 1, loading.round + 1
	if #remaining > 0 and loading.round <= MAX_ROUNDS then
		return true
	end
	loading.list, loading.waiting, loading.count, loading.total, loading.round = {}, {}, 0, 0, 1
	return false
end

-- A few items at a time, and none in combat, so loading is never felt.
local function loadStep()
	if InCombatLockdown() then
		C_Timer.After(COMBAT_RETRY_SEC, loadStep)
		return
	end
	for _ = 1, ITEMS_PER_STEP do
		local id = loading.list[loading.position]
		if not id then
			loading.running = startNextRound()
			if loading.running then
				C_Timer.After(ROUND_PAUSE_SEC, loadStep)
			end
			return
		end
		loading.position = loading.position + 1
		-- Asking for the name makes the client load it; onItemLoaded hears when it has.
		if loading.waiting[id] and Tradewright:GetItemDisplayName(id, true) ~= Tradewright:ItemNamePlaceholder(id) then
			stopWaiting(id)
			Tradewright:RedrawMarketForLoadedItems()
		end
	end
	C_Timer.After(STEP_SEC, loadStep)
end

--- Loads the names of these items in the background; known ones and those already tried are skipped.
function Tradewright:LoadItemNames(itemIDs)
	for _, id in ipairs(itemIDs) do
		if not nameCache[id] and not loading.seen[id] then
			loading.seen[id], loading.waiting[id] = true, true
			loading.count, loading.total = loading.count + 1, loading.total + 1
			loading.list[#loading.list + 1] = id
		end
	end
	if loading.count > 0 and not loading.running then
		loading.running = true
		C_Timer.After(STEP_SEC, loadStep)
	end
end

-- Everything the current auction house has a price for, from the player's scans and the server's.
local function loadAuctionItemNames()
	if InCombatLockdown() then
		C_Timer.After(COMBAT_RETRY_SEC, loadAuctionItemNames)
		return
	end
	Tradewright:RunInBackground(function()
		local itemIDs = {}
		for _, root in ipairs({ Tradewright:GetMarketListings() }) do
			for storageKey in pairs(root) do
				Tradewright.GiveWay()
				itemIDs[#itemIDs + 1] = Tradewright.ForeverLogic.ParseItemIDFromStorageKey(storageKey)
			end
		end
		return itemIDs
	end, function(itemIDs)
		Tradewright:LoadItemNames(itemIDs or {})
	end, "Item names")
end

local function redrawVisibleRows()
	if redrawPending then
		return
	end
	redrawPending = true
	C_Timer.After(0.3, function()
		redrawPending = false
		Tradewright:RefreshVisibleItemRows()
	end)
end

local handlers = {}

function handlers.GET_ITEM_INFO_RECEIVED(itemID, success)
	local id = tonumber(itemID)
	if not id then
		return
	end
	stopWaiting(id)
	-- Reading an item the client could not load would ask for it again, and again be told so.
	local name = success ~= false and Tradewright:GameItemName(id)
	if name then
		rememberName(Tradewright, id, name)
		Tradewright:RedrawMarketForLoadedItems()
	end
	if requested[id] then
		requested[id] = nil
		redrawVisibleRows()
	end
end

-- One string for all names: every separate string counts toward what the game can load from a file.
function handlers.PLAYER_LOGOUT()
	local lines = {}
	for id, name in pairs(nameCache) do
		lines[#lines + 1] = id .. "\t" .. name
	end
	TradewrightItemNamesDB = { locale = GetLocale(), packed = table.concat(lines, "\n") }
end

-- Names from before a patch are kept: one that changed is corrected when the client loads the item.
function handlers.ADDON_LOADED(loadedAddon)
	local saved = TradewrightItemNamesDB
	if loadedAddon ~= "Tradewright_UI" or type(saved) ~= "table" or saved.locale ~= GetLocale() then
		return
	end
	for id, name in tostring(saved.packed or ""):gmatch("(%d+)\t([^\n]+)") do
		nameCache[tonumber(id)] = name
	end
end

function handlers.PLAYER_LOGIN()
	C_Timer.After(START_DELAY_SEC, loadAuctionItemNames)
end

local frame = CreateFrame("Frame")
for event in pairs(handlers) do
	frame:RegisterEvent(event)
end
frame:SetScript("OnEvent", function(_, event, ...)
	handlers[event](...)
end)
