local _, Tradewright = ...

--- Pure helpers for reading the Tradewright_Data addon (data the desktop app writes from the
--- website): which of its markets a listing key belongs to, and which of the player's own and the
--- server's data a reader uses. No WoW API.
---
--- The server keys a market like the addon's listing keys: "<region>:<realmID>" for a retail realm
--- house, "<region>" for retail commodities, "<region>:ah<houseID>" for a WoW Forever house and
--- "<region>:ah<houseID>:c" for its commodities. Its item keys are the item part of a listing key.
local ServerDataLogic = {}
Tradewright.ServerDataLogic = ServerDataLogic

-- Days a usual price must rest on before the player's own beats the server's: the server's usual
-- price is the median of seven days.
ServerDataLogic.OWN_USUAL_PRICE_DAYS = 7

--- The fresher of two observations of one item on one market, used whole so a price and a quantity
--- never come from different sides: `own = { price, quantity, seenAt }` from the player's scans,
--- `server` the same from the website (`seenAt` its `updatedAt`), times in epoch seconds. A tie goes
--- to the player's own; with one side only, that side. Returns the observation and "own" or
--- "server", or nil.
function ServerDataLogic.Fresher(own, server)
	if server and (not own or (tonumber(server.seenAt) or 0) > (tonumber(own.seenAt) or 0)) then
		return server, "server"
	end
	return own, own and "own" or nil
end

--- The usual price a deal is measured against: the player's own (`own = { usual, days, … }` as
--- GetUsualPrice gives it) once it rests on OWN_USUAL_PRICE_DAYS days, else the server's
--- (`serverUsual`, copper), else the own one there is. Returns the usual price table (the server's
--- as `{ usual }`) and whether it is the server's.
function ServerDataLogic.PickUsualPrice(own, serverUsual)
	if own and (own.days or 0) >= ServerDataLogic.OWN_USUAL_PRICE_DAYS then
		return own, false
	end
	if serverUsual then
		return { usual = serverUsual }, true
	end
	return own, false
end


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

--- After the house's expected next snapshot, how long before the pack says new data is due: the server's
--- time is the earliest Blizzard has published, and polling, the export and the app's fetch come on top.
ServerDataLogic.DUE_GRACE_SECONDS = 30 * 60

--- Whether newer server data than the loaded one should exist: "due" and the seconds since it was
--- expected once DUE_GRACE_SECONDS have passed, else "next" and the seconds until the next snapshot
--- (0 while within the grace); nil without a time.
function ServerDataLogic.NextData(nextAt, now)
	if not nextAt then
		return nil
	end
	if now >= nextAt + ServerDataLogic.DUE_GRACE_SECONDS then
		return "due", now - nextAt
	end
	return "next", math.max(0, nextAt - now)
end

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

--- When the app's prices of the current house (`status` as GetServerDataStatus gives it) are fresh and
--- newer than the player's last full scan there: their time, so the scan footer shows their age instead
--- of the scan's. nil otherwise.
function ServerDataLogic.NewerThanScan(status, lastScanAt)
	local marketAt = status and not status.state and tonumber(status.marketAt)
	if marketAt and marketAt > (tonumber(lastScanAt) or 0) then
		return marketAt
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
