local _, Tradewright = ...

-- Loot sightings: every loot window the player opens is written to the sightings store, so the pack
-- learns which creatures, nodes and fishing waters yield which items, how many and how much coin.
-- Items that sell count, quest items do not (see SourceLogic.IsTalliedItem). Reads the window only.
-- Only loots the player opens count, never kills: what a group member loots is not seen.

local SourceLogic = Tradewright.SourceLogic

-- Skinning, Mining and Herb Gathering, and Pick Pocket. Every rank of a profession's gathering spell
-- carries the same name as these, and names are what the cast event can be matched on across clients.
local CAST_KIND_BY_SPELL_ID = { [8613] = "gather", [2575] = "gather", [2366] = "gather", [921] = "pickpocket" }
-- A loot window that opens this soon after such a cast holds what it gathered or picked.
local CAST_WINDOW_SEC = 3
-- Sources already counted this session. The game reports a window more than once, and a corpse can
-- be opened again; neither is a new loot.
local MAX_REMEMBERED_SOURCES = 5000

-- The player's last cast: when it went off, the name of its target (a node's or chest's name, which
-- the loot window does not give; opening a chest is a cast too) and its kind when it gathered or
-- picked a pocket.
local lastCast = { kind = nil, at = 0, target = nil }
local sentTarget
local countedSources, countedTotal = {}, 0
local castKindBySpellName

local function spellName(spellID)
	if C_Spell and C_Spell.GetSpellName then
		return C_Spell.GetSpellName(spellID)
	end
	return GetSpellInfo and (GetSpellInfo(spellID)) or nil
end

-- "gather", "pickpocket" or nil for the spell the player cast.
local function castKind(spellID)
	if not castKindBySpellName then
		castKindBySpellName = {}
		for id, kind in pairs(CAST_KIND_BY_SPELL_ID) do
			local name = spellName(id)
			if name then
				castKindBySpellName[name] = kind
			end
		end
	end
	local name = spellName(spellID)
	return name and castKindBySpellName[name]
end

-- The kind of the cast that the loot window now open follows, or nil when none came just before it.
local function recentCastKind(pe)
	return (pe:Now() - lastCast.at) <= CAST_WINDOW_SEC and lastCast.kind or nil
end

-- The sources one loot slot came from. GetLootSourceInfo returns guid, quantity pairs; for a coin
-- slot the quantity is copper.
local function slotSources(slot)
	local sources, info = {}, { GetLootSourceInfo(slot) }
	for index = 1, #info, 2 do
		sources[#sources + 1] = { guid = info[index], quantity = info[index + 1] }
	end
	return sources
end

-- LOOT_SLOT_MONEY where the client has the global, Enum.LootSlotType where it has that.
local function isCoinSlot(slot)
	local coinType = (Enum and Enum.LootSlotType and Enum.LootSlotType.Money) or LOOT_SLOT_MONEY or 2
	return GetLootSlotType ~= nil and GetLootSlotType(slot) == coinType
end

local function isTallied(pe, itemID)
	return SourceLogic.IsTalliedItem({
		classID = pe:GetItemClassID(itemID), sellPrice = pe:GetItemVendorSellCopper(itemID),
		hasAuctionPrice = pe.GetItemPriceSignals ~= nil and pe:GetItemPriceSignals(itemID) ~= nil,
	})
end

-- The open loot window as SourceLogic.LootBySource reads it. Recipe items found are recorded on the way.
local function readLootSlots(pe)
	local slots = {}
	for slot = 1, GetNumLootItems() or 0 do
		local link = GetLootSlotLink and GetLootSlotLink(slot)
		local itemID = link and tonumber(link:match("item:(%d+)"))
		if itemID and GetLootSlotInfo then
			pe:RecordRecipeItem(itemID, (select(2, GetLootSlotInfo(slot))), pe:GetItemClassID(itemID))
		end
		slots[#slots + 1] = {
			itemID = itemID, coin = isCoinSlot(slot), tallied = itemID ~= nil and isTallied(pe, itemID), sources = slotSources(slot),
		}
	end
	return slots
end

-- The creature's name, when the player has it targeted or under the cursor. The loot window does not
-- name what it came from; a later vendor-style sighting of the same creature fills the name in.
-- In instances the unit's guid and name are secret; the loot is then recorded without a name.
local function nameOfCreature(guid)
	for _, unit in ipairs({ "target", "mouseover" }) do
		local unitGUID = UnitGUID(unit)
		if not Tradewright:IsSecret(unitGUID) and unitGUID == guid then
			local name = UnitName(unit)
			return not Tradewright:IsSecret(name) and name or nil
		end
	end
	return nil
end

-- True the first time a source is seen this session under `kind`.
local function countOnce(kind, guid)
	local key = kind .. guid
	if countedSources[key] then
		return false
	end
	if countedTotal >= MAX_REMEMBERED_SOURCES then
		countedSources, countedTotal = {}, 0
	end
	countedSources[key], countedTotal = true, countedTotal + 1
	return true
end

-- "kill" for a corpse's own loot; "gather" when it follows a gathering cast. A corpse seen before is
-- no sign of gathering: the game reports each window more than once. "pickpocket" when it follows Pick Pocket (the creature is still alive);
-- "object" for a node or chest. nil for anything else (an item being opened).
local function lootKind(guid, recentCast)
	local sourceKind = SourceLogic.SourceOfGUID(guid)
	if sourceKind == "object" then
		return "object"
	elseif sourceKind ~= "npc" then
		return nil
	elseif recentCast == "pickpocket" then
		return "pickpocket"
	end
	return recentCast == "gather" and "gather" or "kill"
end

local function recordFishing(pe, bySource)
	local guid, loot = next(bySource)
	local mapID = pe:GetPlayerPlace().mapID
	if guid and mapID and countOnce("fishing", guid) then
		pe:RecordLootSighting({ kind = "fishing", id = mapID, loot = loot })
	end
end

-- What a source is called: a creature's name from its unit, a node's from the cast that opened it.
local function nameOfSource(pe, kind, guid)
	if kind == "object" then
		return (pe:Now() - lastCast.at) <= CAST_WINDOW_SEC and lastCast.target or nil
	end
	return nameOfCreature(guid)
end

-- The loot window gives a creature's guid in the clear where its unit's is secret: the one place
-- a dungeon run learns which creature (and which copy of the dungeon) was met.
local function noteCreatureLooted(pe, kind, guid)
	if kind == "pickpocket" then
		pe:MarkPocketPicked(guid)
	end
	if kind and kind ~= "object" then
		pe:NoteDungeonMet(guid, (select(2, SourceLogic.SourceOfGUID(guid))))
	end
end

local function recordLootWindow(pe)
	local bySource = SourceLogic.LootBySource(readLootSlots(pe))
	if IsFishingLoot and IsFishingLoot() then
		recordFishing(pe, bySource)
		return
	end
	local recentCast = recentCastKind(pe)
	for guid, loot in pairs(bySource) do
		local kind = lootKind(guid, recentCast)
		noteCreatureLooted(pe, kind, guid)
		-- A quest object gives nothing that sells or crafts: it is no source worth keeping.
		local worthKeeping = kind ~= "object" or SourceLogic.HoldsAnything(loot)
		if kind and worthKeeping and countOnce(kind, guid) then
			local _, id = SourceLogic.SourceOfGUID(guid)
			pe:RecordLootSighting({ kind = kind, id = id, guid = guid, name = nameOfSource(pe, kind, guid), loot = loot })
		end
	end
end

-- UNIT_SPELLCAST_SENT names the cast's target (unit, target, castGUID, spellID); SUCCEEDED does not
-- (unit, castGUID, spellID).
local function onCastSent(unit, target)
	if unit == "player" then
		-- Secret in instances on retail, and a secret may not even be compared: check that first.
		sentTarget = not Tradewright:IsSecret(target) and type(target) == "string" and target ~= "" and target or nil
	end
end

local function onCastSucceeded(unit, _, spellID)
	if unit == "player" then
		lastCast.kind, lastCast.at, lastCast.target = castKind(spellID), Tradewright:Now(), sentTarget
	end
end

local function onLootWindow()
	if Tradewright.db and GetNumLootItems and GetLootSourceInfo then
		recordLootWindow(Tradewright)
	end
end

-- A cast belongs to the one loot window that follows it: a corpse looted right after its pocket
-- was picked, or a chest opened right after a vein, is loot of its own.
local function onLootClosed()
	lastCast.kind, lastCast.target = nil, nil
end

-- ---------- Boss fights ----------

-- The game names the creatures of a boss fight as the units boss1 to boss5 (an encounter can have
-- several). Those met during the fight are marked as the encounter's bosses once it is won, so trash
-- looted after a boss is never taken for it. Units with a secret guid are not read.
local MAX_BOSS_UNITS = 5
local bossesInFight = {}

local function noteBossUnits()
	for index = 1, MAX_BOSS_UNITS do
		local guid = UnitGUID("boss" .. index)
		if guid and not Tradewright:IsSecret(guid) then
			local kind, npcID = SourceLogic.SourceOfGUID(guid)
			if kind == "npc" then
				bossesInFight[npcID] = true
			end
		end
	end
end

local function onEncounterStart()
	bossesInFight = {}
	noteBossUnits()
end

-- ENCOUNTER_END: encounterID, encounterName, difficultyID, groupSize, success (1 when won).
local function onEncounterEnd(encounterID, encounterName, _, _, success)
	local fought = bossesInFight
	bossesInFight = {}
	if Tradewright:IsSecret(encounterID) or Tradewright:IsSecret(success) or success ~= 1
		or type(encounterID) ~= "number" or not (Tradewright.db and next(fought)) then
		return
	end
	local name = not Tradewright:IsSecret(encounterName) and encounterName or nil
	Tradewright:RecordBosses(encounterID, name, fought)
end

-- LOOT_READY comes before auto-loot empties the window; LOOT_OPENED stands in where it is missing.
local HANDLERS = {
	LOOT_READY = onLootWindow, LOOT_OPENED = onLootWindow, LOOT_CLOSED = onLootClosed,
	UNIT_SPELLCAST_SENT = onCastSent, UNIT_SPELLCAST_SUCCEEDED = onCastSucceeded,
	ENCOUNTER_START = onEncounterStart, INSTANCE_ENCOUNTER_ENGAGE_UNIT = noteBossUnits, ENCOUNTER_END = onEncounterEnd,
}

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
	Tradewright:RunQuietly("Loot", HANDLERS[event], ...)
end)
-- pcall: an event name the client does not know raises an error.
for event in pairs(HANDLERS) do
	pcall(frame.RegisterEvent, frame, event)
end
