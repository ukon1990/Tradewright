local _, Tradewright = ...

--- The steps that bring a saved auction file (`TradewrightAuctionDB`) up to the newest format.
--- No WoW API: a step gets the saved table and the addon object, for the helpers it needs.
local AuctionFormatLogic = {}
Tradewright.AuctionFormatLogic = AuctionFormatLogic

-- Item entries saved under a table address ("…:table: 0x…") move to real item keys. Data that
-- went through this repair before versions were kept says so in `storageKeyVersion`.
local function repairStorageKeys(saved, pe)
	local auction = saved.auction
	if type(auction) ~= "table" then
		return
	end
	if (tonumber(auction.storageKeyVersion) or 1) < 2 then
		pe.ForeverLogic.RepairAuctionStorageKeys(auction, function(itemID)
			return pe:BuildAuctionStorageKey(itemID, "item")
		end)
	end
	auction.storageKeyVersion = nil
end

local function wholeCopper(value)
	local n = tonumber(value)
	return n and math.floor(n + 0.5) or nil
end

-- Early versions saved hours under long field names (`min`, `weightedQty`, …).
local LONG_HOUR_FIELDS = { m = "min", x = "max", l = "last", n = "count", q = "weightedQty", w = "weightedSum", t = "lastSeenAt" }

local function hourField(bucket, field)
	return tonumber(bucket[field] or bucket[LONG_HOUR_FIELDS[field]])
end

-- The hour's average: kept, or worked out from the weighted sum, else the last price.
local function hourAverage(bucket, quantity)
	local sum = hourField(bucket, "w") or 0
	if tonumber(bucket.a) then
		return tonumber(bucket.a)
	elseif sum > 0 and quantity > 0 then
		return sum / quantity
	end
	return hourField(bucket, "l")
end

-- One hour of auction history in the short field names MarketLogic reads, with the average price
-- `a` in place of the weighted sum `w`: almost every sum differs, so each cost the file a constant.
local function compactHour(bucket)
	local quantity = hourField(bucket, "q") or 0
	return {
		m = hourField(bucket, "m"), x = hourField(bucket, "x"), l = hourField(bucket, "l"),
		n = hourField(bucket, "n") or 0, q = quantity, a = wholeCopper(hourAverage(bucket, quantity)),
		t = hourField(bucket, "t"),
	}
end

local function compactHourlyHistory(hourly)
	for _, byHour in pairs(hourly or {}) do
		for hourKey, bucket in pairs(byHour) do
			local hour = type(bucket) == "table" and compactHour(bucket)
			if hour and (hour.n > 0 or hour.q > 0 or hour.l) then
				byHour[hourKey] = hour
			else
				byHour[hourKey] = nil
			end
		end
	end
end

-- Price steps were keyed by the item ID as a number; every other per-item table uses the text.
local function keyPriceStepsByText(auction)
	if type(auction.priceSteps) ~= "table" then
		return
	end
	local byText = {}
	for itemID, entry in pairs(auction.priceSteps) do
		local key = tostring(tonumber(itemID) or itemID)
		local kept = byText[key]
		if type(entry) == "table" and (not kept or (tonumber(entry.t) or 0) > (tonumber(kept.t) or 0)) then
			byText[key] = entry
		end
	end
	auction.priceSteps = byText
end

-- Hourly averages instead of sums, price steps keyed like the rest, and no copy of each character's
-- auction events (nothing read it; `transactions.events` keeps the same facts, capped).
local function shrinkHourlyHistory(saved)
	local auction = saved.auction
	if type(auction) ~= "table" then
		return
	end
	compactHourlyHistory(auction.history and auction.history.hourly)
	keyPriceStepsByText(auction)
	if type(auction.indexes) == "table" then
		auction.indexes.byCharacterAuction = nil
	end
end

local function sameFields(left, right)
	for field, value in pairs(left) do
		if right[field] ~= value then
			return false
		end
	end
	return true
end

-- Raises an error naming the first day that does not come back the same, so the step stops.
local function checkSameDays(storageKey, byDay, unpacked)
	local count = 0
	for dayKey, entry in pairs(byDay) do
		local back = unpacked[tonumber(dayKey)]
		if type(entry) == "table" and not (back and sameFields(entry, back) and sameFields(back, entry)) then
			error(string.format("daily prices of %s on day %s do not pack back the same", tostring(storageKey), tostring(dayKey)))
		end
		count = count + 1
	end
	local unpackedCount = 0
	for _ in pairs(unpacked) do
		unpackedCount = unpackedCount + 1
	end
	if unpackedCount ~= count then
		error(string.format("daily prices of %s pack back with %d days instead of %d", tostring(storageKey), unpackedCount, count))
	end
end

-- An item's packed days with the days of its old table added. The table is checked to pack back
-- the same first. Days a login added to the packed string while this step could not run yet stay.
local function packedWithOldDays(DP, storageKey, byDay, packedText)
	local text = DP.Pack(byDay)
	if not text then
		return packedText
	end
	checkSameDays(storageKey, byDay, DP.Unpack(text))
	return packedText and DP.AddDays(packedText, DP.Unpack(text)) or text
end

-- Daily prices as one string per item (DailyPackLogic) in `history.dailyPacked`. Every item is
-- packed and checked before anything changes, so an item that would not come back the same stops
-- the step and leaves the saved data exactly as it was.
local function packDailyHistory(saved)
	local history = type(saved.auction) == "table" and saved.auction.history
	if type(history) ~= "table" or type(history.daily) ~= "table" then
		return
	end
	local DP = Tradewright.DailyPackLogic
	local packed = {}
	for storageKey, text in pairs(history.dailyPacked or {}) do
		packed[storageKey] = text
	end
	for storageKey, byDay in pairs(history.daily) do
		if type(byDay) == "table" then
			packed[storageKey] = packedWithOldDays(DP, storageKey, byDay, packed[storageKey])
		end
	end
	history.dailyPacked = packed
	history.daily = nil
end

-- Of one item's listing keys, its plain listing ("region:realm:itemID", no item level or pet) with
-- the newest snapshot row: an item can be listed on several realms.
local function snapshotTime(snapshot, storageKey)
	local row = snapshot[storageKey]
	return tonumber(row and row.t) or 0
end

local function newestPlainListing(itemIDText, keys, snapshot)
	local best, newestAt
	for storageKey in pairs(type(keys) == "table" and keys or {}) do
		local plain = type(storageKey) == "string" and storageKey:match("^[^:]+:%d+:" .. itemIDText .. "$")
		if plain and (not newestAt or snapshotTime(snapshot, storageKey) > newestAt) then
			best, newestAt = storageKey, snapshotTime(snapshot, storageKey)
		end
	end
	return best
end

-- Each item ID's plain listing key, from an item index.
local function plainListingKeys(auction, index)
	local listingOf = {}
	local snapshot = auction.snapshot and auction.snapshot.items or {}
	for itemIDText, keys in pairs(index) do
		listingOf[tostring(itemIDText)] = newestPlainListing(tostring(itemIDText), keys, snapshot)
	end
	return listingOf
end

-- Entries keyed by item ID re-keyed by listing; on two meeting one listing, `isNewer(value, kept)`
-- picks. A key that already is a listing key stays. An ID without a listing is dropped: the file
-- holds no price of it (such as steps and scan times from before a realm changed its id).
local function keyByListing(byKey, listingOf, isNewer)
	local byListing = {}
	for key, value in pairs(byKey or {}) do
		local listing = (type(key) == "string" and key:find(":", 1, true)) and key or listingOf[tostring(key)]
		if listing and (byListing[listing] == nil or isNewer(value, byListing[listing])) then
			byListing[listing] = value
		end
	end
	return byListing
end

local function newerSteps(new, kept)
	return (tonumber(new.t) or 0) > (tonumber(kept.t) or 0)
end

local function newerTime(new, kept)
	return (tonumber(new) or 0) > (tonumber(kept) or 0)
end

-- Price steps and scan times keyed by listing, and the item index left out of the file: keyed by
-- the item ID as text, they cost the file one constant per item that the listing keys already pay.
-- Without a saved index (it is left out at logout), one is built from the listings.
local function keyByListingInsteadOfItemID(saved, pe)
	local auction = saved.auction
	if type(auction) ~= "table" then
		return
	end
	auction.indexes = type(auction.indexes) == "table" and auction.indexes or {}
	local index = type(auction.indexes.byItemID) == "table" and auction.indexes.byItemID
		or AuctionFormatLogic.BuildItemIndex(auction, pe.ForeverLogic.ParseItemIDFromStorageKey)
	local listingOf = plainListingKeys(auction, index)
	auction.priceSteps = keyByListing(auction.priceSteps, listingOf, newerSteps)
	auction.itemLastScanAt = keyByListing(auction.itemLastScanAt, listingOf, newerTime)
	auction.indexes.byItemID = nil
end

AuctionFormatLogic.STEPS = { repairStorageKeys, shrinkHourlyHistory, packDailyHistory, keyByListingInsteadOfItemID }
Tradewright.SavedFormatLogic.STEPS.TradewrightAuctionDB = AuctionFormatLogic.STEPS

local function addListings(index, root, parseItemID)
	for storageKey in pairs(root or {}) do
		local itemID = parseItemID(storageKey)
		if itemID then
			local key = tostring(itemID)
			index[key] = index[key] or {}
			index[key][storageKey] = true
		end
	end
end

--- The item index (`indexes.byItemID`: item ID as text -> { [storageKey] = true }), built from the
--- listings the file holds. It is not saved (see PrepareAuctionDataForSave): the listing keys say it all.
function AuctionFormatLogic.BuildItemIndex(auction, parseItemID)
	local index = {}
	local snapshot, history = auction.snapshot or {}, auction.history or {}
	for _, root in ipairs({ snapshot.items, snapshot.commodities, history.hourly, history.dailyPacked }) do
		addListings(index, root, parseItemID)
	end
	return index
end

local DAY = 24 * 3600

local function oldestHour(hourly)
	local oldest
	for _, byHour in pairs(hourly or {}) do
		for hourKey in pairs(byHour) do
			local at = tonumber(hourKey)
			if at and (not oldest or at < oldest) then
				oldest = at
			end
		end
	end
	return oldest
end

--- Drops the oldest day of hourly prices, when the daily rollup already holds it (it is before
--- `history.dailyThrough`). True when a day was dropped.
function AuctionFormatLogic.DropOldestHourlyDay(history)
	local oldest = oldestHour(history.hourly)
	local rolledThrough = tonumber(history.dailyThrough) or 0
	if not oldest or oldest >= rolledThrough then
		return false
	end
	local cutoff = math.min(math.floor(oldest / DAY) * DAY + DAY, rolledThrough)
	for storageKey, byHour in pairs(history.hourly) do
		for hourKey in pairs(byHour) do
			if (tonumber(hourKey) or 0) < cutoff then
				byHour[hourKey] = nil
			end
		end
		if next(byHour) == nil then
			history.hourly[storageKey] = nil
		end
	end
	return true
end

-- Latest time a listing was seen: its snapshot row, its newest hour or its newest daily day.
local function lastSeenByListing(auction)
	local DP = Tradewright.DailyPackLogic
	local seen = {}
	local function note(storageKey, at)
		if at and at > (seen[storageKey] or -1) then
			seen[storageKey] = at
		end
	end
	for _, root in ipairs({ auction.snapshot.items, auction.snapshot.commodities }) do
		for storageKey, row in pairs(root or {}) do
			note(storageKey, tonumber(row.t))
		end
	end
	for storageKey, byHour in pairs(auction.history.hourly or {}) do
		for hourKey in pairs(byHour) do
			note(storageKey, tonumber(hourKey))
		end
	end
	for storageKey, text in pairs(auction.history.dailyPacked or {}) do
		note(storageKey, DP.NewestDay(text))
	end
	return seen
end

local function removeListing(auction, storageKey)
	auction.snapshot.items[storageKey] = nil
	auction.snapshot.commodities[storageKey] = nil
	auction.history.hourly[storageKey] = nil
	auction.history.dailyPacked[storageKey] = nil
	if auction.priceSteps then
		auction.priceSteps[storageKey] = nil
	end
	if auction.itemLastScanAt then
		auction.itemLastScanAt[storageKey] = nil
	end
end

--- Removes the `count` listings seen longest ago, with all their prices, but none seen since
--- `keepFrom`. Dropping days frees almost no room (an item's daily prices are one string however
--- many days it holds), so this is what makes room once hourly prices are down to the rolled-up
--- days. Returns how many were removed; the item index must be rebuilt after.
function AuctionFormatLogic.RemoveStalestListings(auction, count, keepFrom)
	local listings = {}
	for storageKey, at in pairs(lastSeenByListing(auction)) do
		if at < keepFrom then
			listings[#listings + 1] = { key = storageKey, at = at }
		end
	end
	table.sort(listings, function(a, b) return a.at < b.at end)
	local removed = math.min(count, #listings)
	for index = 1, removed do
		removeListing(auction, listings[index].key)
	end
	return removed
end

return AuctionFormatLogic
