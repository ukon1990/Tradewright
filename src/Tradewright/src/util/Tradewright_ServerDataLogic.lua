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
