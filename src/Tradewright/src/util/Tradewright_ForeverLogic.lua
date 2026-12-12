local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
--- Pure client flags, auction storage keys and the AHLUA1 export encoding (offline-testable).
local ForeverLogic = {}
Tradewright.ForeverLogic = ForeverLogic

--- Detect Forever vs true retail. Forever shares WOW_PROJECT_MAINLINE; use interface band 16000-16999.
function ForeverLogic.DetectClientFlags(interfaceVersion, projectId, mainlineId)
	interfaceVersion = tonumber(interfaceVersion) or 0
	local isForever = interfaceVersion >= 16000 and interfaceVersion < 17000
	local isRetail = (projectId == mainlineId) and not isForever
	return {
		IS_FOREVER = isForever,
		IS_RETAIL = isRetail,
		IS_SUPPORTED = isRetail or isForever,
	}
end

function ForeverLogic.ApplyClientFlags(target)
	target = target or Tradewright
	local flags = ForeverLogic.DetectClientFlags(
		select(4, GetBuildInfo()),
		WOW_PROJECT_ID,
		WOW_PROJECT_MAINLINE
	)
	target.IS_FOREVER = flags.IS_FOREVER
	target.IS_RETAIL = flags.IS_RETAIL
	target.IS_SUPPORTED = flags.IS_SUPPORTED
	return flags
end

if type(GetBuildInfo) == "function" then
	ForeverLogic.ApplyClientFlags(Tradewright)
end

--- Forever rulesets as the web API numbers them (`/data/wow/ruleset/index`). Forever has no realm list,
--- so the ruleset is what tells a website which auction house a realm's prices belong to.
ForeverLogic.RULESETS = {
	pvp = { id = 1, name = "PvP" },
	normal = { id = 2, name = "Normal" },
	roleplay = { id = 3, name = "Roleplay" },
	hardcore = { id = 4, name = "Hardcore" },
	roleplayPvp = { id = 15, name = "Roleplay PvP" },
}

local function rulesetKey(rules)
	if rules.hardcore then
		return "hardcore"
	elseif rules.roleplay then
		return rules.pvp and "roleplayPvp" or "roleplay"
	end
	return rules.pvp and "pvp" or "normal"
end

--- Ruleset from the active game rules `{ pvp, roleplay, hardcore }` (booleans); nil when the rules are unknown.
--- Hardcore wins over the others, as on the realm list; RP plus PvP is its own ruleset.
function ForeverLogic.RulesetFromRules(rules)
	if type(rules) ~= "table" then
		return nil
	end
	local ruleset = ForeverLogic.RULESETS[rulesetKey(rules)]
	return { id = ruleset.id, name = ruleset.name }
end

-- Auction house ids of the web API, per ruleset id and house: Alliance, Horde, and the neutral
-- Blackwater house (goblin auctioneers in Booty Bay, Gadgetzan and Everlook).
local AUCTION_HOUSE_IDS = {
	[1] = { Alliance = 110, Horde = 113, Blackwater = 116 },
	[2] = { Alliance = 111, Horde = 114, Blackwater = 117 },
	[4] = { Alliance = 112, Horde = 115, Blackwater = 118 },
	[3] = { Alliance = 119, Horde = 120, Blackwater = 121 },
	[15] = { Alliance = 123, Horde = 124, Blackwater = 125 },
}

--- The house an auctioneer belongs to, from its faction group (`UnitFactionGroup("npc")`): auctioneers
--- with no faction are the neutral Blackwater house.
function ForeverLogic.AuctionHouseFaction(auctioneerFaction)
	if auctioneerFaction == "Alliance" or auctioneerFaction == "Horde" then
		return auctioneerFaction
	end
	return "Blackwater"
end

--- Web API auction house id for a ruleset id and house ("Alliance", "Horde", "Blackwater"); nil if unknown.
function ForeverLogic.AuctionHouseID(rulesetID, houseFaction)
	local byHouse = AUCTION_HOUSE_IDS[rulesetID]
	return byHouse and byHouse[houseFaction] or nil
end

local function characterMeta(character)
	return type(character) == "table" and type(character.meta) == "table" and character.meta or {}
end

local function guidServer(meta)
	return type(meta.guid) == "string" and meta.guid:match("^Player%-(%d+)%-") or nil
end

-- Ruleset id per game server (the number in "Player-<server>-…" GUIDs) from the characters whose
-- ruleset is known: a server runs one ruleset, so its other characters share it.
local function rulesetByServer(characters)
	local byServer = {}
	for _, character in pairs(characters or {}) do
		local meta = characterMeta(character)
		local server = guidServer(meta)
		if server and type(meta.ruleset) == "table" then
			byServer[server] = meta.ruleset.id
		end
	end
	return byServer
end

--- The one auction house every saved character trades at, from each character's `meta.ruleset` (or
--- that of a character on the same server) and `meta.faction`; nil when a character's ruleset is not
--- known yet (it is saved at its next login) or the characters trade at different houses.
function ForeverLogic.SoleAuctionHouse(characters)
	local byServer = rulesetByServer(characters)
	local sole
	for _, character in pairs(characters or {}) do
		local meta = characterMeta(character)
		local rulesetID = type(meta.ruleset) == "table" and meta.ruleset.id or byServer[guidServer(meta) or ""]
		local houseID = ForeverLogic.AuctionHouseID(rulesetID, meta.faction)
		if not houseID or (sole and sole ~= houseID) then
			return nil
		end
		sole = houseID
	end
	return sole
end

--- Realm part of Forever listing keys: "ah<auctionHouseID>" (e.g. "ah111"). Forever has no realms
--- (`GetRealmID()` is 0), so its prices belong to an auction house instead.
function ForeverLogic.AuctionHouseKey(auctionHouseID)
	return auctionHouseID and ("ah" .. auctionHouseID) or nil
end

--- True when a listing key belongs to the market `marketKey` ("<region>:<realm part>"). Commodity
--- keys ("<region>:<itemID>") have no realm part and belong to every market of their region.
function ForeverLogic.IsListingOfMarket(storageKey, marketKey)
	if type(storageKey) ~= "string" or type(marketKey) ~= "string" then
		return false
	end
	if storageKey:sub(1, #marketKey + 1) == marketKey .. ":" then
		return true
	end
	local region = storageKey:match("^([^:]+):%d+$")
	return region ~= nil and marketKey:sub(1, #region + 1) == region .. ":"
end

--- True when a listing key is from before Forever prices were keyed by auction house: its realm part
--- is a number (Forever has no realms; the game has given 0 and, in earlier patches, the server id).
function ForeverLogic.IsOldForeverListing(storageKey)
	return type(storageKey) == "string" and storageKey:match("^[^:]+:%d+:%d") ~= nil
end

--- Item ID from auction storage keys (`region:itemID` or `region:realm:itemID`).
--- Storage keys: commodities "<region>:<itemID>"; items "<region>:<realmID>:<itemID>[:<ilvl>:<suffix>:<pet>]".
--- The item ID sits at a fixed position; keys that do not have one there (such as legacy keys built
--- from a table's address, "<region>:<realm>:table: 0x…") return nil.
--- Every listing key goes through here at load and in each view that lists every item, so it
--- matches patterns instead of splitting the key into a table.
function ForeverLogic.ParseItemIDFromStorageKey(storageKey)
	if type(storageKey) ~= "string" then
		return nil
	end
	local digits = storageKey:match("^[^:]*:(%d+)$") or storageKey:match("^[^:]*:[^:]*:(%d+)$")
		or storageKey:match("^[^:]*:[^:]*:(%d+):")
	local itemID = tonumber(digits)
	return itemID and itemID > 0 and itemID or nil
end

--- The item part of an item storage key. A C_AuctionHouse item key table becomes
--- "<itemID>:<ilvl>:<suffix>:<pet>"; anything else becomes the plain item ID.
function ForeverLogic.SerializeItemKey(itemKey, itemID)
	if type(itemKey) == "table" then
		local id = tonumber(itemKey.itemID) or tonumber(itemID) or 0
		local ilvl = math.floor(tonumber(itemKey.itemLevel) or 0)
		local suffix = math.floor(tonumber(itemKey.itemSuffix) or 0)
		local pet = math.floor(tonumber(itemKey.battlePetSpeciesID) or 0)
		if ilvl == 0 and suffix == 0 and pet == 0 then
			return tostring(id)
		end
		return string.format("%d:%d:%d:%d", id, ilvl, suffix, pet)
	end
	if itemKey ~= nil and tostring(itemKey):match("^%d+[%d:]*$") then
		return tostring(itemKey)
	end
	return tostring(tonumber(itemID) or 0)
end

--- One-time repair of item snapshot / history entries stored under a table address. The item ID is
--- recovered from `indexes.byItemID`; `buildKey(itemID)` returns the correct key. Entries that cannot
--- be traced back to an item are dropped. Returns the number of entries moved.
function ForeverLogic.RepairAuctionStorageKeys(auction, buildKey)
	if type(auction) ~= "table" or type(buildKey) ~= "function" then
		return 0
	end
	local snapshot = auction.snapshot and auction.snapshot.items or {}
	local hourly = auction.history and auction.history.hourly or {}
	local byItemID = auction.indexes and auction.indexes.byItemID or {}
	local function isBroken(key)
		return type(key) == "string" and key:find("table:", 1, true) ~= nil
	end
	local moved = 0
	for itemIDText, keys in pairs(byItemID) do
		local itemID = tonumber(itemIDText)
		local brokenKeys = {}
		if itemID and type(keys) == "table" then
			for key in pairs(keys) do
				if isBroken(key) then
					brokenKeys[#brokenKeys + 1] = key
				end
			end
		end
		for _, oldKey in ipairs(brokenKeys) do
			local newKey = buildKey(itemID)
			local entry = snapshot[oldKey]
			if entry then
				local existing = snapshot[newKey]
				local entryAt = tonumber(entry.t or entry.seenAt) or 0
				local existingAt = existing and (tonumber(existing.t or existing.seenAt) or 0) or -1
				if entryAt >= existingAt then
					snapshot[newKey] = entry
				end
				moved = moved + 1
			end
			if hourly[oldKey] and not hourly[newKey] then
				hourly[newKey] = hourly[oldKey]
			end
			keys[oldKey] = nil
			keys[newKey] = true
		end
	end
	for _, root in ipairs({ snapshot, hourly }) do
		for key in pairs(root) do
			if isBroken(key) then
				root[key] = nil
			end
		end
	end
	return moved
end

local function encodeLuaValue(value, depth)
	depth = (depth or 0) + 1
	if depth > 24 then
		return "nil"
	end
	local valueType = type(value)
	if valueType == "nil" then
		return "nil"
	elseif valueType == "boolean" then
		return value and "true" or "false"
	elseif valueType == "number" then
		if value ~= value or value == math.huge or value == -math.huge then
			return "nil"
		end
		return tostring(value)
	elseif valueType == "string" then
		return string.format("%q", value)
	elseif valueType ~= "table" then
		return string.format("%q", tostring(value))
	end

	local parts = {}
	local n = #value
	local isArray = n > 0
	if isArray then
		for i = 1, n do
			if value[i] == nil then
				isArray = false
				break
			end
		end
	end
	if isArray then
		for i = 1, n do
			parts[#parts + 1] = encodeLuaValue(value[i], depth)
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end

	local keys = {}
	for key in pairs(value) do
		keys[#keys + 1] = key
	end
	table.sort(keys, function(left, right)
		return tostring(left) < tostring(right)
	end)
	for _, key in ipairs(keys) do
		local keyLiteral
		if type(key) == "string" and key:match("^[%a_][%w_]*$") then
			keyLiteral = key
		elseif type(key) == "number" then
			keyLiteral = "[" .. tostring(key) .. "]"
		else
			keyLiteral = "[" .. string.format("%q", tostring(key)) .. "]"
		end
		parts[#parts + 1] = keyLiteral .. "=" .. encodeLuaValue(value[key], depth)
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

ForeverLogic.EncodeLuaValue = encodeLuaValue

--- Build AHLUA1 plain-text export package body (including prefix).
function ForeverLogic.BuildPlainLuaExportPayload(exportData)
	if type(exportData) ~= "table" then
		return nil, L["invalid export data"]
	end
	local ok, body = pcall(encodeLuaValue, exportData, 0)
	if not ok or type(body) ~= "string" or body == "" then
		return nil, body or L["Lua encode failed"]
	end
	return "AHLUA1:return " .. body, nil
end

return ForeverLogic
