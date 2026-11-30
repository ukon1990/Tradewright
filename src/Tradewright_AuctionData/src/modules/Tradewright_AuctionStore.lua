-- The saved auction database: setup, snapshot rows, observations, hourly history and its trim, and transactions.
local _, Tradewright = ...

local FL = Tradewright.ForeverLogic
local MarketLogic = Tradewright.MarketLogic
local shared = Tradewright.AuctionShared
local normalizeItemID = shared.normalizeItemID
local shallowCopy = shared.shallowCopy

local AUCTION_TX_MAX_EVENTS = 3000

local function hourQuantity(bucket)
	return tonumber(bucket.q) or 0
end

local function hourScans(bucket)
	return tonumber(bucket.n) or 0
end
local DAY = 24 * 3600
-- Trimming walks all history, and it is asked for after every scanned item.
local TRIM_INTERVAL_SEC = 600

function Tradewright:InitAuctionDB()
	local db = self.db or self:BuildMergedRuntimeDB(self.baseDb or {}, self.professionsDb or {}, self.inventoryDb or {}, self.auctionStorageDb or {})
	if type(db) ~= "table" then
		return nil
	end
	self.db = self.db or db
	self.db.auction = self.db.auction or {}
	local auction = self.db.auction
	auction.snapshot = auction.snapshot or {}
	auction.snapshot.commodities = auction.snapshot.commodities or {}
	auction.snapshot.items = auction.snapshot.items or {}
	auction.history = auction.history or {}
	auction.history.hourly = auction.history.hourly or {}
	auction.history.dailyPacked = auction.history.dailyPacked or {}
	auction.transactions = auction.transactions or {}
	auction.transactions.events = auction.transactions.events or {}
	auction.indexes = auction.indexes or {}
	auction.indexes.byBagItem = auction.indexes.byBagItem or {}
	auction.indexes.byRecipeOutput = auction.indexes.byRecipeOutput or {}
	auction.rules = auction.rules or {}
	auction.rules.byItemID = auction.rules.byItemID or {}
	auction.itemLastScanAt = auction.itemLastScanAt or {}
	auction.itemDepositPerUnit = auction.itemDepositPerUnit or {}
	auction.indexes.byItemID = auction.indexes.byItemID or self.AuctionFormatLogic.BuildItemIndex(auction, FL.ParseItemIDFromStorageKey)
	return auction
end

--- Long-field view of a saved snapshot row; nil when the row has no price.
function Tradewright:NormalizeAuctionSnapshotEntry(entry)
	local fields = MarketLogic.NormalizeMarketSnapshotFields(entry)
	if not fields then
		return nil
	end
	return {
		seenAt = fields.seenAt,
		source = fields.source and tostring(fields.source) or nil,
		marketLow = fields.price,
		minBuyout = fields.price,
		marketHigh = fields.marketHigh,
		sampleSize = fields.sampleSize,
		listingCount = fields.listingCount,
	}
end

--- The saved snapshot row (`t/p/s` plus `q/n/h` when above zero) for an observation or an older row.
function Tradewright:BuildCompactAuctionSnapshotEntry(observation)
	local fields = MarketLogic.NormalizeMarketSnapshotFields(observation)
	if not fields then
		return nil
	end
	local entry = {
		t = fields.seenAt or Tradewright:Now(),
		p = fields.price,
		s = tostring(fields.source or "unknown"),
	}
	if fields.sampleSize > 0 then
		entry.q = fields.sampleSize
	end
	if fields.listingCount > 0 then
		entry.n = math.floor(fields.listingCount)
	end
	if fields.marketHigh and fields.marketHigh > 0 then
		entry.h = fields.marketHigh
	end
	return entry
end

function Tradewright:CompactAuctionStorageData()
	local auction = self:InitAuctionDB()
	if not auction then
		return
	end
	local function compactSnapshotRoot(root)
		for storageKey, entry in pairs(root or {}) do
			local compact = self:BuildCompactAuctionSnapshotEntry(entry)
			if compact then
				root[storageKey] = compact
			else
				root[storageKey] = nil
			end
		end
	end
	compactSnapshotRoot(auction.snapshot and auction.snapshot.commodities or nil)
	compactSnapshotRoot(auction.snapshot and auction.snapshot.items or nil)
	auction.history = auction.history or {}
	self:TrimAuctionHistory()
end

--- At logout: the item index is rebuilt from the listing keys at the next load, so it stays out of
--- the saved file, where it would only repeat them.
function Tradewright:PrepareAuctionDataForSave()
	local auction = self.db and self.db.auction
	if type(auction) == "table" and type(auction.indexes) == "table" then
		auction.indexes.byItemID = nil
	end
end

function Tradewright:GetAuctionRegionKey()
	return tostring(GetCurrentRegion and GetCurrentRegion() or "unknown")
end

function Tradewright:GetAuctionConnectedRealmID()
	local id = tonumber(GetNormalizedRealmID and GetNormalizedRealmID() or nil)
	if id and id > 0 then
		return id
	end
	return tonumber(GetRealmID and GetRealmID() or 0) or 0
end

function Tradewright:BuildAuctionStorageKey(itemID, marketScope, itemKey)
	itemID = normalizeItemID(itemID)
	if not itemID then
		return nil
	end
	local region = self:GetAuctionRegionKey()
	if marketScope == "commodity" then
		return string.format("%s:%d", region, itemID)
	end
	local connectedRealmID = self:GetAuctionConnectedRealmID()
	local keyPart = FL.SerializeItemKey(itemKey, itemID)
	return string.format("%s:%d:%s", region, connectedRealmID, keyPart)
end

local function getBucketTable(root, storageKey)
	if type(root) ~= "table" or not storageKey then
		return nil
	end
	root[storageKey] = root[storageKey] or {}
	return root[storageKey]
end

function Tradewright:RecordAuctionObservation(observation)
	if type(observation) ~= "table" then
		return false
	end
	local auction = self:InitAuctionDB()
	local state = self:GetState()
	state.auctionDataRevision = (state.auctionDataRevision or 0) + 1
	local itemID = normalizeItemID(observation.itemID)
	if not itemID then
		return false
	end
	local marketScope = observation.isCommodity and "commodity" or "item"
	local storageKey = self:BuildAuctionStorageKey(itemID, marketScope, observation.itemKey)
	if not storageKey then
		return false
	end

	local seenAt = tonumber(observation.seenAt) or Tradewright:Now()
	local entry = self:BuildCompactAuctionSnapshotEntry(observation)
	if not entry then
		return false
	end

	local snapRoot = marketScope == "commodity" and auction.snapshot.commodities or auction.snapshot.items
	snapRoot[storageKey] = entry

	auction.indexes.byItemID[tostring(itemID)] = auction.indexes.byItemID[tostring(itemID)] or {}
	auction.indexes.byItemID[tostring(itemID)][storageKey] = true

	self:UpdateAuctionHistoryFromObservation(storageKey, entry)
	self:TouchItemAuctionScanTimestamp(itemID, seenAt)
	return true
end

function Tradewright:UpdateAuctionHistoryFromObservation(storageKey, entry)
	local auction = self:InitAuctionDB()
	if not storageKey or type(entry) ~= "table" then
		return
	end
	local fields = MarketLogic.NormalizeMarketSnapshotFields(entry)
	local seenAt = fields and fields.seenAt or Tradewright:Now()
	local hourBucketTs = math.floor(seenAt / 3600) * 3600
	local itemHistory = getBucketTable(auction.history.hourly, storageKey)
	if not itemHistory then
		return
	end
	if fields then
		local bucketKey = tostring(hourBucketTs)
		itemHistory[bucketKey] = MarketLogic.AddScanToHour(itemHistory[bucketKey] or {}, fields.price, math.max(1, fields.sampleSize), seenAt)
	end
	self:TrimAuctionHistory()
end

local function trimHourlyHistory(hourly, cutoffTs)
	for storageKey, historyByHour in pairs(hourly) do
		for hourKey in pairs(historyByHour) do
			if (tonumber(hourKey) or 0) < cutoffTs then
				historyByHour[hourKey] = nil
			end
		end
		if next(historyByHour) == nil then
			hourly[storageKey] = nil
		end
	end
end

local function pruneSnapshotRoot(pe, root, cutoffTs)
	for storageKey, entry in pairs(root or {}) do
		local fields = MarketLogic.NormalizeMarketSnapshotFields(entry)
		if not fields or not fields.seenAt or fields.seenAt < cutoffTs then
			root[storageKey] = nil
		else
			root[storageKey] = pe:BuildCompactAuctionSnapshotEntry(entry)
		end
	end
end

local function hasListing(auction, storageKey)
	local snapshot, history = auction.snapshot, auction.history
	return snapshot.commodities[storageKey] or snapshot.items[storageKey] or history.hourly[storageKey] or history.dailyPacked[storageKey]
end

-- Index entries whose listing has no snapshot row, hourly or daily prices left.
local function pruneItemIndex(auction)
	for itemKey, storageKeys in pairs(auction.indexes.byItemID or {}) do
		for storageKey in pairs(storageKeys or {}) do
			if not hasListing(auction, storageKey) then
				storageKeys[storageKey] = nil
			end
		end
		if next(storageKeys) == nil then
			auction.indexes.byItemID[itemKey] = nil
		end
	end
end

--- Days of hourly prices kept (Settings › Auction house).
function Tradewright:GetHourlyRetentionDays()
	local settings = self.db and self.db.settings and self.db.settings.auction or nil
	return math.max(1, tonumber(settings and settings.historyRetentionDays) or self.HOURLY_RETENTION_DEFAULT_DAYS)
end

--- Drops hourly prices older than the hourly retention and latest prices (snapshot rows) older than
--- LATEST_PRICE_RETENTION_DAYS. An hour the daily rollup has not folded into its day yet (from
--- `history.dailyThrough` on) is kept, so no day is lost.
function Tradewright:TrimAuctionHistory()
	local state = self:GetState()
	if state.auctionHistoryTrimmedAt and Tradewright:Now() - state.auctionHistoryTrimmedAt < TRIM_INTERVAL_SEC then
		return
	end
	state.auctionHistoryTrimmedAt = Tradewright:Now()
	local auction = self:InitAuctionDB()
	local hourlyCutoff = Tradewright:Now() - self:GetHourlyRetentionDays() * DAY
	trimHourlyHistory(auction.history.hourly, math.min(hourlyCutoff, tonumber(auction.history.dailyThrough) or 0))
	local latestCutoff = Tradewright:Now() - self.LATEST_PRICE_RETENTION_DAYS * DAY
	pruneSnapshotRoot(self, auction.snapshot.commodities, latestCutoff)
	pruneSnapshotRoot(self, auction.snapshot.items, latestCutoff)
	pruneItemIndex(auction)
end

--- Trims at once, after the player shortened how long hourly prices are kept.
function Tradewright:TrimAuctionHistoryNow()
	self:GetState().auctionHistoryTrimmedAt = nil
	self:TrimAuctionHistory()
end

--- Per-hour aggregated AH sample quantity (`weightedQty` in history buckets) for graph overlays.
--- Uses the same time range cutoff as item detail graphs (`GetHistoryRangeCutoff` from ItemAnalytics).
function Tradewright:GetAuctionHistoryQuantitySeriesForItem(itemID, rangeKey)
	itemID = tonumber(itemID)
	if not itemID then
		return {}
	end
	local auction = self:InitAuctionDB()
	local byItem = auction.indexes and auction.indexes.byItemID and auction.indexes.byItemID[tostring(itemID)]
	if not byItem or type(byItem) ~= "table" then
		return {}
	end
	local cutoff = type(self.GetHistoryRangeCutoff) == "function" and self:GetHistoryRangeCutoff(rangeKey) or nil
	local merge = {}
	for storageKey in pairs(byItem) do
		local hist = auction.history and auction.history.hourly and auction.history.hourly[storageKey]
		if type(hist) == "table" then
			for hourKey, bucket in pairs(hist) do
				local at = tonumber(hourKey)
				if at and at > 0 and (not cutoff or at >= cutoff) and type(bucket) == "table" then
					local weightedQty = hourQuantity(bucket)
					local sampleCount = hourScans(bucket)
					if weightedQty > 0 or sampleCount > 0 then
						local hourTotals = merge[at] or { weightedQty = 0, obsCount = 0 }
						hourTotals.weightedQty = hourTotals.weightedQty + weightedQty
						hourTotals.obsCount = hourTotals.obsCount + sampleCount
						merge[at] = hourTotals
					end
				end
			end
		end
	end
	local list = {}
	for at, hourTotals in pairs(merge) do
		list[#list + 1] = {
			at = at,
			value = hourTotals.weightedQty,
			meta = {
				ahHistory = true,
				sampleCount = hourTotals.obsCount,
			},
		}
	end
	table.sort(list, function(a, b)
		return a.at < b.at
	end)
	return list
end

function Tradewright:RecordAuctionTransaction(event)
	if type(event) ~= "table" then
		return false
	end
	local auction = self:InitAuctionDB()
	local kind = tostring(event.kind or "unknown")
	local entry = shallowCopy(event)
	entry.kind = kind
	entry.ts = tonumber(event.ts) or Tradewright:Now()
	entry.itemID = normalizeItemID(event.itemID)
	entry.characterKey = event.characterKey and tostring(event.characterKey) or self:GetCharacterKey()
	entry.quantity = math.max(0, tonumber(event.quantity) or 0)
	entry.unitCopper = tonumber(event.unitCopper)
	entry.totalCopper = tonumber(event.totalCopper)
	entry.source = tostring(event.source or "auction")
	table.insert(auction.transactions.events, entry)
	while #auction.transactions.events > AUCTION_TX_MAX_EVENTS do
		table.remove(auction.transactions.events, 1)
	end
	return true
end

function Tradewright:GetAuctionSnapshot(itemKey, marketScope)
	local auction = self:InitAuctionDB()
	if not itemKey then
		return nil
	end
	local id = normalizeItemID(itemKey)
	local storageKey
	if type(itemKey) == "string" and string.find(itemKey, ":", 1, true) then
		storageKey = itemKey
	else
		storageKey = self:BuildAuctionStorageKey(id, marketScope == "commodity" and "commodity" or "item")
	end
	if not storageKey then
		return nil
	end
	local snap = auction.snapshot.commodities[storageKey] or auction.snapshot.items[storageKey]
	return snap and self:NormalizeAuctionSnapshotEntry(snap) or nil
end
