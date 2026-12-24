local _, Tradewright = ...

-- The Market tab's rows: one per item the current auction house has a price for, from the player's
-- scans and the server's. Building them reads every listing and every item name, and the table then
-- sorts them and fits its columns to them: far too much for one frame with a whole auction house. So
-- they are built in the background and kept; opening the tab again, searching and filtering only
-- narrow them. While a newer build runs, the last rows stay on screen.

local function resolveMarketName(itemID)
	return Tradewright:GetItemDisplayName(itemID, true)
end

-- The last finished build, `{ revision, house, index, names, rows }`, and whether one is running.
local built, building

-- What the rows are built from: the listings (GetMarketListingsKey). `names` is added once built.
local function currentStamp(pe)
	local revision, house, index = pe:GetMarketListingsKey()
	return { revision = revision, house = house, index = index }
end

-- Rows are named once, so a name the client learned since (GetItemNameRevision) calls for a new build.
local function isCurrent(pe, stamp)
	return built ~= nil and built.revision == stamp.revision and built.house == stamp.house and built.index == stamp.index
		and built.names == pe:GetItemNameRevision()
end

-- Items a new scan found are named in the background too, for search.
local function loadMissingNames(pe, rows)
	local unnamed = {}
	for _, row in ipairs(rows) do
		if row.name == pe:ItemNamePlaceholder(row.itemID) then
			unnamed[#unnamed + 1] = row.itemID
		end
	end
	pe:LoadItemNames(unnamed)
end

-- Seconds between redraws while items load: thousands arrive in a row.
local LOADED_REDRAW_SEC = 5
local loadedRedrawPending = false

--- Call when the client has loaded an item: its name, colour and quality can now be shown and
--- filtered. Redraws the Market tab a little later, when it is open.
function Tradewright:RedrawMarketForLoadedItems()
	if loadedRedrawPending then
		return
	end
	loadedRedrawPending = true
	C_Timer.After(LOADED_REDRAW_SEC, function()
		loadedRedrawPending = false
		if building then
			self:RedrawMarketForLoadedItems()
			return
		end
		local ui = self.ui
		if ui and ui.mainFrame and ui.mainFrame:IsShown() then
			self:RefreshMarketTab()
		end
	end)
end

local function startBuild(pe, stamp)
	building = true
	-- Stamped with the names known now: one learned during the build may be missing from its rows.
	local namesAtStart = pe:GetItemNameRevision()
	pe:RunInBackground(function()
		local commodities, items = pe:GetMarketListings()
		local rows = pe.MarketLogic.MarketRows(commodities, items, { resolveName = resolveMarketName, yield = pe.GiveWay })
		local marketTable = pe.ui and pe.ui.marketTable
		if marketTable then
			marketTable:PrepareRows(rows, pe.GiveWay)
		end
		-- Kept for these rows, so the filter row has its choices ready.
		pe:BuildItemClassOptions(rows, pe.GiveWay)
		-- The redraw that follows gets a frame of its own, not the rest of the sort's.
		coroutine.yield()
		return rows
	end, function(rows)
		building = nil
		if rows then
			stamp.rows, stamp.names = rows, namesAtStart
			built = stamp
			loadMissingNames(pe, rows)
		end
		-- Drawn without starting another build: while a scan saves prices, each build would
		-- otherwise start the next for as long as the scan runs.
		pe:RefreshMarketTab(true)
	end, "Market rows")
end

--- The Market rows that match the search box (shared rows: read them), whether newer rows are being
--- built, and how many rows there are without the search. Outdated rows start a build, unless
--- `noRebuild`; until it ends the last rows are returned, none the first time.
function Tradewright:CollectMarketBrowserRows(noRebuild)
	if not self:InitAuctionDB() then
		return {}, false, 0
	end
	local stamp = currentStamp(self)
	if not building and not noRebuild and not isCurrent(self, stamp) then
		startBuild(self, stamp)
	end
	local ui = self.ui or {}
	local query = self:Trim(ui.marketSearchBox and ui.marketSearchBox:GetText() or "")
	local rows = built and built.rows or {}
	return self.MarketLogic.MarketRowsMatching(rows, query), building == true, #rows
end

function Tradewright:FilterMarketBrowserRows(allRows, filters)
	return self.MarketLogic.FilterMarketRows(allRows, {
		classes = filters.classes,
		subclasses = filters.subclasses,
		qualities = filters.qualities,
		expansions = self.IS_RETAIL and filters.expansions or nil,
		ownedOnly = filters.ownedOnly,
		owned = filters.ownedOnly and self:GetOwnedItemSet() or nil,
		minPrice = filters.minGold and filters.minGold * 10000 or nil,
		maxPrice = filters.maxGold and filters.maxGold * 10000 or nil,
	}, function(itemID)
		return Tradewright:GetItemFilterInfo(itemID)
	end, function(itemID)
		return Tradewright:GetItemExpansionTag(itemID)
	end)
end
