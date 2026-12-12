local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Data from the website, which the Tradewright desktop app writes into the optional Tradewright_Data
-- addon: the server's prices of each auction house, sightings of all players and a restore of the
-- player's own saved data. Everything here returns nil (or does nothing) without that addon, so the
-- pack works the same as before when it is missing. The rules are in Tradewright_ServerDataLogic.lua
-- and Tradewright_PersonalRestoreLogic.lua.

local ServerDataLogic = Tradewright.ServerDataLogic
local PersonalRestoreLogic = Tradewright.PersonalRestoreLogic

-- The Tradewright_Data API when that addon is loaded and brought data, else nil.
local function serverData()
	local data = TradewrightData
	if type(data) == "table" and type(data.IsAvailable) == "function" and data.IsAvailable() then
		return data
	end
	return nil
end

-- `read(marketKey, itemKey)` for a listing key's market, then for the commodity market its item
-- may sit in instead (see ServerDataLogic.CommodityFallback); nil when neither has it.
local function lookUp(self, storageKey, read)
	local foreverMarketKey = self.IS_FOREVER and self.GetAuctionMarketKey and self:GetAuctionMarketKey() or nil
	local marketKey, itemKey = ServerDataLogic.MarketOfListing(storageKey, foreverMarketKey)
	if not marketKey then
		return nil
	end
	local found = read(marketKey, itemKey)
	if found then
		return found
	end
	local commodityKey, itemID = ServerDataLogic.CommodityFallback(marketKey, itemKey)
	return commodityKey and read(commodityKey, itemID) or nil
end

--- "retail" or "forever", as the website and the desktop app name this game client.
function Tradewright:GetServerGameVersion()
	return ServerDataLogic.GameVersion(self.IS_FOREVER)
end

--- The server's row for a listing key on its market (`{ minBuyout, quantity, usualPrice, saleRate,
--- soldPerDay, updatedAt }`), or nil.
function Tradewright:GetServerMarketRow(storageKey)
	local data = serverData()
	if not data then
		return nil
	end
	return lookUp(self, storageKey, data.GetMarket)
end

--- The server's daily average prices of a listing key on its market, `{ [dayStart] = copper }`
--- over the last 30 days, or nil. Shared table: read it, do not change it.
function Tradewright:GetServerPriceDays(storageKey)
	local data = serverData()
	if not (data and data.GetHistory) then
		return nil
	end
	return lookUp(self, storageKey, data.GetHistory)
end

--- Adds the server's daily prices to an item's days where the player has none (see
--- ServerDataLogic.AddServerDays). Returns `byDay`.
function Tradewright:AddServerPriceDays(byDay, storageKey, fromTs)
	return ServerDataLogic.AddServerDays(byDay, self:GetServerPriceDays(storageKey), fromTs)
end

--- A listing's hours for the 48 hours chart and table: `own` from the player's scans, with the
--- server's hours where there are none (see ServerDataLogic.MergeHours).
function Tradewright:MergeServerHours(own, storageKey)
	local data = serverData()
	local hours = data and data.GetHours and lookUp(self, storageKey, data.GetHours)
	return ServerDataLogic.MergeHours(own, hours, self:Now())
end

--- The server's sales a day of a listing key, `{ perDay, confidence = "server" }`, or nil.
function Tradewright:GetServerSellsPerDay(storageKey)
	return ServerDataLogic.SellsFromRow(self:GetServerMarketRow(storageKey))
end

--- The server's price of an item on the current auction house: its lowest buyout, else its usual
--- price, then the row; nil when the server has neither. Realm listings are tried before commodities.
function Tradewright:GetServerItemPrice(itemID)
	if not (serverData() and self.BuildAuctionStorageKey) then
		return nil
	end
	for _, scope in ipairs({ "item", "commodity" }) do
		local row = self:GetServerMarketRow(self:BuildAuctionStorageKey(itemID, scope))
		local price = row and (row.minBuyout or row.usualPrice)
		if price and price > 0 then
			return price, row
		end
	end
	return nil
end

--- Sightings of all players for this game client, in the shape of the sightings store, or nil.
function Tradewright:GetCommunitySightings()
	local data = serverData()
	local community = data and data.GetCommunity(self:GetServerGameVersion())
	return type(community) == "table" and community or nil
end

--- The website's recipe catalogue for this game client (see TradewrightData.GetRecipes), or nil.
function Tradewright:GetServerRecipes()
	local data = serverData()
	local catalogue = data and data.GetRecipes and data.GetRecipes(self:GetServerGameVersion())
	return type(catalogue) == "table" and catalogue or nil
end

-- The server's market keys of the current auction house: realm (or house) listings, then commodities.
local function currentMarketKeys(self)
	local foreverMarketKey = self.IS_FOREVER and self.GetAuctionMarketKey and self:GetAuctionMarketKey() or nil
	local keys = {}
	for _, scope in ipairs({ "item", "commodity" }) do
		keys[#keys + 1] = ServerDataLogic.MarketOfListing(self:BuildAuctionStorageKey(1, scope), foreverMarketKey)
	end
	return keys
end

local NO_LISTINGS = {}
local serverListings -- { house, listings } of the last house asked for; the data only changes on /reload

--- Everything the server saw listed on the current auction house, `{ [listing key] = entry }` in the
--- shape of the player's saved listings; empty without data. Commodities get item keys too, as a full
--- scan saves them. Shared table: read it, do not change it. In background work the first build of a
--- session gives way between rows; it is kept only once complete, so a caller meanwhile builds its own.
function Tradewright:GetServerListings()
	local data = serverData()
	if not (data and data.GetMarketRows and self.BuildAuctionStorageKey) then
		return NO_LISTINGS
	end
	local house = self:BuildAuctionStorageKey(1, "item")
	if not serverListings or serverListings.house ~= house then
		local listings = {}
		for _, marketKey in ipairs(currentMarketKeys(self)) do
			ServerDataLogic.AddServerListings(listings, data.GetMarketRows(marketKey), function(itemKey)
				return self:BuildAuctionStorageKey(itemKey:match("^%d+"), "item", itemKey)
			end, self.GiveWay)
		end
		serverListings = { house = house, listings = listings }
	end
	return serverListings.listings
end

-- The last GetMarketListings answer: `{ revision, house, index, commodities, items }`.
local marketListings

--- What GetMarketListings answers from: the auction data revision (a scan saved a price), the current
--- house and the item index (dropped whenever listings are removed). The same three, the same answer.
function Tradewright:GetMarketListingsKey()
	local auction = self:InitAuctionDB()
	return self:GetState().auctionDataRevision or 0, self:BuildAuctionStorageKey(1, "item"), auction.indexes.byItemID
end

--- Every listing of the current auction house, the fresher of the player's own and the server's:
--- commodities and items, each `{ [listing key] = entry }`. Read them, do not change them. Market and
--- the insights read them often, so they are kept until GetMarketListingsKey changes.
function Tradewright:GetMarketListings()
	local auction = self:InitAuctionDB()
	local revision, house, index = self:GetMarketListingsKey()
	local cached = marketListings
	if cached and cached.revision == revision and cached.house == house and cached.index == index then
		return cached.commodities, cached.items
	end
	local items, fromServer = self:GetCurrentMarketRows(auction.snapshot.items), self:GetServerListings()
	if next(fromServer) then
		items = ServerDataLogic.MergeListings(items, fromServer)
	end
	marketListings = { revision = revision, house = house, index = index, items = items,
		commodities = self:GetCurrentMarketRows(auction.snapshot.commodities) }
	return marketListings.commodities, items
end

--- When the newest prices of the current auction house are from, and whether the app brought them:
--- the player's last full scan or the server's prices. nil when there are neither.
function Tradewright:GetLatestPricesAt()
	local scanAt = self.GetLastFullAuctionScanAt and self:GetLastFullAuctionScanAt() or nil
	local status = self:GetServerDataStatus()
	local appAt = status and status.marketAt
	if appAt and appAt > (scanAt or 0) then
		return appAt, true
	end
	return scanAt, false
end

-- When the server last updated a file of the current auction house, realm listings or commodities,
-- whichever is newer, as `read(marketKey)` gives it; nil when the data addon has none for it.
local function currentHouseUpdatedAt(self, read)
	if not self.BuildAuctionStorageKey then
		return nil
	end
	local newest
	for _, marketKey in ipairs(currentMarketKeys(self)) do
		local updatedAt = tonumber(read(marketKey))
		if updatedAt and (not newest or updatedAt > newest) then
			newest = updatedAt
		end
	end
	return newest
end

--- At login: says in chat when the data addon has no server prices for this auction house, or only
--- old ones, so the player syncs in the desktop app and reloads. Silent without the data addon.
function Tradewright:WarnStaleServerData()
	local data = serverData()
	if not data then
		return
	end
	local state, days = ServerDataLogic.Freshness(currentHouseUpdatedAt(self, data.GetMarketUpdatedAt), time())
	if state == "missing" then
		self:PrintMessage(L["Tradewright Data has no prices for this auction house. Sync in the Tradewright app, then /reload."])
	elseif state == "stale" then
		self:PrintMessage(string.format(L["Server prices are %d days old. Sync in the Tradewright app, then /reload."], days))
	end
end
local APP_HINT_SETTING = "general.appHintShown"

--- Whether the desktop app's data addon (Tradewright_Data) is loaded.
function Tradewright:HasAppData()
	return type(TradewrightData) == "table"
end

--- Prints, once ever, where the desktop app comes from (StartLogic.ShouldHintApp says when).
function Tradewright:PrintAppHintOnce()
	local show = self.StartLogic.ShouldHintApp({
		hasFullScan = self.GetLastFullAuctionScanAt ~= nil and self:GetLastFullAuctionScanAt() ~= nil,
		hasAppData = self:HasAppData(),
		shown = self:GetSetting(APP_HINT_SETTING, false),
	})
	if show then
		self:SetSetting(APP_HINT_SETTING, true)
		self:PrintMessage(L["The desktop app keeps your prices up to date between scans. /tw app shows where to get it."])
	end
end

--- The current auction house's server data for the window footer: `{ marketAt, historyAt, nextAt, state,
--- days }` (`nextAt` when the server expects the house's next snapshot)
--- (`state` as ServerDataLogic.Freshness gives it: nil when fresh, "stale" or "missing"), or nil when the
--- data addon is not installed.
function Tradewright:GetServerDataStatus()
	local data = TradewrightData
	if type(data) ~= "table" or type(data.GetMarketUpdatedAt) ~= "function" then
		return nil
	end
	local marketAt = currentHouseUpdatedAt(self, data.GetMarketUpdatedAt)
	local historyAt = data.GetHistoryUpdatedAt and currentHouseUpdatedAt(self, data.GetHistoryUpdatedAt)
	-- The later of the realm's and the commodities' next update: new data is due once both have one.
	local nextAt = data.GetMarketNextUpdate and currentHouseUpdatedAt(self, data.GetMarketNextUpdate)
	local state, days = ServerDataLogic.Freshness(marketAt, time())
	return { marketAt = marketAt, historyAt = historyAt, nextAt = nextAt, state = state, days = days }
end

local function restoreTarget(self)
	local ledger = self.InitLedger and self:InitLedger()
	if not (ledger and self.inventoryDb and self.professionsDb) then
		return nil
	end
	self.professionsDb.characters = self.professionsDb.characters or {}
	return { characters = self.professionsDb.characters, inventory = self.inventoryDb, ledger = ledger }
end

-- The logged-in character and every character this WoW account has saved professions or holdings for.
local function accountCharacterKeys(self)
	local keys = { self:GetCharacterKey() }
	for _, map in ipairs({ self.professionsDb and self.professionsDb.characters, self.inventoryDb and self.inventoryDb.holdings }) do
		for characterKey in pairs(type(map) == "table" and map or {}) do
			keys[#keys + 1] = characterKey
		end
	end
	return keys
end

--- At login: merges a restore from the website that was not merged yet into the saved data (only
--- what this account lacks, see PersonalRestoreLogic) and says in chat what it added. The restore
--- file is shared by every WoW account of the install while the applied mark is per account, so it
--- is merged only on an account with a character it holds (the logged-in one or one with saved
--- data here, so a new alt merges too), and marked applied only there.
function Tradewright:ApplyPersonalRestore()
	local data = serverData()
	if not data then
		return
	end
	local gameVersion = self:GetServerGameVersion()
	local restore, exportedAt = data.GetPersonal(gameVersion)
	local target = type(restore) == "table" and PersonalRestoreLogic.HoldsAnyCharacter(restore, accountCharacterKeys(self))
		and restoreTarget(self)
	if not target then
		return
	end
	local added = PersonalRestoreLogic.Merge(target, restore)
	if self.ForgetOwnedItems then -- the restore can add holdings
		self:ForgetOwnedItems()
	end
	data.MarkPersonalApplied(gameVersion, exportedAt)
	if not PersonalRestoreLogic.AddedAnything(added) then
		self:PrintMessage(L["Restore from the website: your saved data already holds all of it."])
		return
	end
	self:PrintMessage(string.format(
		L["Restored from the website: %d characters, %d holdings, %d ledger entries, %d income days, %d salvage entries."],
		added.characters, added.holdings, added.events, added.incomeDays, added.salvage))
end
