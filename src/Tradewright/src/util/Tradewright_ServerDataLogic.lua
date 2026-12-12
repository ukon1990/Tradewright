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

--- The fresher of two saved listings of one key (compact snapshot entries, `t` when they were seen);
--- a tie goes to the player's own.
function ServerDataLogic.FresherListing(own, server)
	if server and (not own or (tonumber(server.t) or 0) > (tonumber(own.t) or 0)) then
		return server
	end
	return own
end

--- Adds a market's server rows (`{ [itemKey] = row }`) to `listings` as compact snapshot entries under
--- `buildKey(itemKey)`, skipping keys already there and items nobody sells right now. `yield`, when
--- given, is called after each row (Tradewright.GiveWay in background work).
function ServerDataLogic.AddServerListings(listings, rows, buildKey, yield)
	for itemKey, row in pairs(rows or {}) do
		if yield then
			yield()
		end
		local price = tonumber(row.minBuyout)
		local storageKey = price and price > 0 and buildKey(itemKey)
		if storageKey and not listings[storageKey] then
			listings[storageKey] = { p = price, q = tonumber(row.quantity), t = tonumber(row.updatedAt), s = "server" }
		end
	end
	return listings
end

--- The player's own listings with the server's fresher and missing ones in their place, as a new table.
function ServerDataLogic.MergeListings(own, server)
	local merged = {}
	for storageKey, entry in pairs(own or {}) do
		merged[storageKey] = entry
	end
	for storageKey, entry in pairs(server) do
		merged[storageKey] = ServerDataLogic.FresherListing(merged[storageKey], entry)
	end
	return merged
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

-- The server's hours are shown this far back.
ServerDataLogic.SERVER_HOURS_SECONDS = 48 * 3600

--- The player's hours of one listing (`auction.history.hourly[storageKey]`) with the server's
--- (`{ [hourTs] = { price, quantity } }`) of the 48 hours before `now` where the player has none, marked
--- `server`. A new table when the server adds any, else `own`.
function ServerDataLogic.MergeHours(own, serverHours, now)
	if not serverHours then
		return own
	end
	local merged = {}
	for at, hour in pairs(serverHours) do
		if at > now - ServerDataLogic.SERVER_HOURS_SECONDS then
			merged[at] = { l = hour.price, m = hour.price, x = hour.price, a = hour.price, q = hour.quantity, n = 1, server = true }
		end
	end
	for at, hour in pairs(own or {}) do
		merged[tonumber(at) or at] = hour
	end
	return merged
end

--- The server's sales a day as a sells estimate (`{ perDay, confidence = "server" }`), or nil.
function ServerDataLogic.SellsFromRow(row)
	local perDay = row and tonumber(row.soldPerDay)
	return perDay and perDay >= 0 and { perDay = perDay, confidence = "server" } or nil
end

local function byProfessionThenRecipe(left, right)
	if left.professionName ~= right.professionName then
		return tostring(left.professionName or "") < tostring(right.professionName or "")
	end
	return tostring(left.recipeName) < tostring(right.recipeName)
end

-- What the scanned rows already cover: their recipe ids, and the output items of rows whose id is
-- none of the catalogue's. A client without skillLineAbilityID keys a scanned recipe by its spell id,
-- so such a row can only be matched by what it crafts.
local function scannedCoverage(rows, entries)
	local catalogueIDs = {}
	for _, entry in ipairs(entries) do
		catalogueIDs[(entry.recipe or entry).id] = true
	end
	local ids, outputs = {}, {}
	for _, row in ipairs(rows) do
		local id = tonumber(row.recipeID) or row.recipeID
		ids[id] = true
		if not catalogueIDs[id] and row.outputItemID then
			outputs[row.outputItemID] = true
		end
	end
	return ids, outputs
end

-- Appends one row per catalogue recipe the scanned rows do not cover, sorted among themselves after
-- the scanned rows (which keep their order); `quantityOf(entry)` gives a row's quantity.
local function addMissing(rows, entries, describe, quantityOf)
	entries = entries or {}
	local scannedIDs, scannedOutputs = scannedCoverage(rows, entries)
	local added = {}
	for _, entry in ipairs(entries) do
		local recipe = entry.recipe or entry
		if not (scannedIDs[recipe.id] or (recipe.outputItemId and scannedOutputs[recipe.outputItemId])) then
			scannedIDs[recipe.id] = true
			local professionName, recipeName = describe(recipe)
			added[#added + 1] = {
				learned = false,
				professionName = professionName,
				recipeID = recipe.id,
				recipeName = recipeName,
				outputItemID = recipe.outputItemId,
				reagents = recipe.reagents,
				outputQuantity = recipe.outputQty,
				quantityRequired = quantityOf and quantityOf(entry) or nil,
			}
		end
	end
	table.sort(added, byProfessionThenRecipe)
	for _, row in ipairs(added) do
		rows[#rows + 1] = row
	end
end

--- Adds the website's recipe catalogue (TradewrightData.GetRecipes) to an item's scanned recipe rows
--- (`{ producedBy, usedBy }` as GetItemRecipeRelationships builds them): every catalogue recipe that
--- makes or uses the item and that no scanned row has, as a row without a character and with
--- `learned = false`. `describe(recipe)` returns the profession name and the recipe name the player
--- sees. The scanned rows come first as they were, the added ones after them by profession and
--- recipe. Returns `relationships`.
function ServerDataLogic.AddCatalogueRecipes(relationships, catalogue, itemID, describe)
	itemID = tonumber(itemID)
	if not (catalogue and itemID) then
		return relationships
	end
	addMissing(relationships.producedBy, catalogue.byOutput[itemID], describe)
	addMissing(relationships.usedBy, catalogue.byReagent[itemID], describe, function(use) return use.quantity end)
	return relationships
end
