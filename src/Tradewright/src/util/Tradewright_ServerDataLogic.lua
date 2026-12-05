local _, Tradewright = ...

--- Pure helpers for reading the Tradewright_Data addon (data the desktop app writes from the
--- website): which of its markets a listing key belongs to. No WoW API.
---
--- The server keys a market like the addon's listing keys: "<region>:<realmID>" for a retail realm
--- house, "<region>" for retail commodities, "<region>:ah<houseID>" for a WoW Forever house and
--- "<region>:ah<houseID>:c" for its commodities. Its item keys are the item part of a listing key.
local ServerDataLogic = {}
Tradewright.ServerDataLogic = ServerDataLogic

--- "retail" or "forever": the game version the website and the desktop app file data under.
function ServerDataLogic.GameVersion(isForever)
	return isForever and "forever" or "retail"
end

--- The server's market key and item key of a listing key ("<region>:<itemID>" for a commodity,
--- "<region>:<realm part>:<item part>" otherwise), or nil. Forever commodities belong to an auction
--- house: `foreverMarketKey` is the current one ("<region>:ah<houseID>"), nil on retail.
function ServerDataLogic.MarketOfListing(storageKey, foreverMarketKey)
	if type(storageKey) ~= "string" then
		return nil
	end
	local region, itemID = storageKey:match("^([^:]+):(%d+)$")
	if region then
		if foreverMarketKey then
			return foreverMarketKey .. ":c", itemID
		end
		return region, itemID
	end
	local market, itemKey = storageKey:match("^([^:]+:[^:]+):(%d+[%d:]*)$")
	return market, itemKey
end

--- The commodity market a realm or house listing's item may sit in instead: a full scan saves
--- commodities under the realm (or house) key, while the server files them under the region's
--- (or the house's) commodity market. Returns that market key and the bare item id, or nil.
function ServerDataLogic.CommodityFallback(marketKey, itemKey)
	local itemID = type(itemKey) == "string" and itemKey:match("^%d+")
	if not (itemID and type(marketKey) == "string") then
		return nil
	end
	if marketKey:match("^[^:]+:ah%d+$") then
		return marketKey .. ":c", itemID
	end
	local region = marketKey:match("^([^:]+):%d+$")
	return region, region and itemID
end

-- Server prices older than this get a reminder at login to sync in the desktop app.
ServerDataLogic.STALE_AFTER_SECONDS = 3 * 24 * 3600

--- What to tell the player about the age of the current house's server prices: "missing" when the
--- data addon brought none for it, "stale" (and the age in whole days) when they are older than
--- STALE_AFTER_SECONDS, nil when they are fresh.
function ServerDataLogic.Freshness(updatedAt, now)
	if not updatedAt then
		return "missing"
	end
	local age = now - updatedAt
	if age > ServerDataLogic.STALE_AFTER_SECONDS then
		return "stale", math.floor(age / (24 * 3600))
	end
	return nil
end

--- Adds the server's daily prices (`{ [dayStart] = copper }`) from `fromTs` on to an item's days
--- (`{ [dayStart] = entry }`, see MarketSignals.ItemDays) where it has none of its own, as entries
--- `{ p = copper, server = true }`. The player's own days always win. Returns `byDay`.
function ServerDataLogic.AddServerDays(byDay, serverDays, fromTs)
	for at, price in pairs(serverDays or {}) do
		if at >= (fromTs or 0) and byDay[at] == nil and tonumber(price) and price > 0 then
			byDay[at] = { p = price, server = true }
		end
	end
	return byDay
end

--- The server's sales a day as a sells estimate (`{ perDay, confidence = "server" }`), or nil.
function ServerDataLogic.SellsFromRow(row)
	local perDay = row and tonumber(row.soldPerDay)
	return perDay and perDay >= 0 and { perDay = perDay, confidence = "server" } or nil
end
