local _, Tradewright = ...

-- What an NPC is: level, health, how it stands to the player, title, creature type, race and
-- whether it can be skinned (Tradewright_NpcInfoLogic.lua). Read from units the client already
-- shows (nameplates, target, mouseover, the NPC whose window is open); it never targets or acts,
-- and the combat log is not read (registering for it is blocked with a popup on Forever).
-- Every NPC is read once a session; its facts (title, type, …) only when the sightings lack them
-- for this game build, so a known NPC costs a lookup and writes nothing.

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
local SourceLogic = Tradewright.SourceLogic
local NpcInfoLogic = Tradewright.NpcInfoLogic

local KEYSTONE_DIFFICULTY = 8
-- Spawns read this session; emptied on a zone change and when it grows large.
local readThisSession, readCount = {}, 0
local MAX_READ_SPAWNS = 5000
-- One table reused for every reading; Merge copies what it keeps.
local reading, facts = {}, {}
local currentBuild, currentVersion
local difficultyHere

local SKIN_TEXTS -- the game's tooltip lines for each way a corpse is gathered, built on first use

local function skinTexts()
	if not SKIN_TEXTS then
		SKIN_TEXTS = {}
		local codes = NpcInfoLogic.SKIN_CODES
		for global, code in pairs({ UNIT_SKINNABLE_LEATHER = codes.leather, UNIT_SKINNABLE_HERB = codes.herb,
			UNIT_SKINNABLE_ROCK = codes.ore, UNIT_SKINNABLE_BOLTS = codes.engineering }) do
			if type(_G[global]) == "string" then
				SKIN_TEXTS[_G[global]] = code
			end
		end
	end
	return SKIN_TEXTS
end

-- The difficulty of the instance the player is in (NpcInfoLogic.DifficultyKey), or nil outside one.
local function readDifficultyKey()
	if not (IsInInstance and GetInstanceInfo and IsInInstance()) then
		return nil
	end
	local _, _, difficultyID = GetInstanceInfo()
	local level
	if difficultyID == KEYSTONE_DIFFICULTY and C_ChallengeMode and C_ChallengeMode.GetActiveKeystoneInfo then
		level = C_ChallengeMode.GetActiveKeystoneInfo()
	end
	return NpcInfoLogic.DifficultyKey(difficultyID, level ~= 0 and level or nil)
end

--- The difficulty key of the instance the player is in, kept from the last zone change; nil outside.
function Tradewright:GetDifficultyKey()
	return difficultyHere
end

local function onZoneChanged()
	readThisSession, readCount = {}, 0
	local ok, key = pcall(readDifficultyKey)
	difficultyHere = ok and key or nil
end

-- Every value from the game is checked before use: a secret value raises an error when compared,
-- added or used as a table key, and a missing or changed call gives nil or another type.

-- One game call: its first two values, or nil when the client lacks the call or it raises.
local function ask(call, ...)
	if type(call) ~= "function" then
		return nil
	end
	local ok, first, second = pcall(call, ...)
	if ok then
		return first, second
	end
	return nil
end

local function plainText(pe, value)
	return type(value) == "string" and not pe:IsSecret(value) and value ~= "" and value or nil
end

local function readNumber(pe, value)
	return type(value) == "number" and not pe:IsSecret(value) and value or nil
end

-- The unit's tooltip lines, or nil when the client has no such call or keeps them secret.
local function tooltipLines(pe, unit)
	local data = C_TooltipInfo and ask(C_TooltipInfo.GetUnit, unit)
	local lines = type(data) == "table" and not pe:IsSecret(data.lines) and data.lines
	return type(lines) == "table" and lines or nil
end

-- The title is the second line unless that is the level line ("Level 12 Beast").
local function titleOf(pe, lines)
	local second = type(lines[2]) == "table" and plainText(pe, lines[2].leftText)
	if second and not (LEVEL and second:find(LEVEL, 1, true)) then
		return second
	end
	return nil
end

local function skinOf(pe, lines)
	for _, line in ipairs(lines) do
		local text = type(line) == "table" and plainText(pe, line.leftText)
		local code = text and skinTexts()[text]
		if code then
			return code
		end
	end
	return nil
end

-- The creature type or family from `call`: the game's id when the client gives one, else its text.
local function idOrText(pe, call, unit)
	local name, id = ask(call, unit)
	id = readNumber(pe, id)
	if id then
		return id, nil
	end
	return nil, plainText(pe, name)
end

-- Humanoid, beast, …, and a beast's family (wolf, spider, …).
local function readKind(pe, unit, into)
	into.type, into.typeText = idOrText(pe, UnitCreatureType, unit)
	into.family, into.familyText = idOrText(pe, UnitCreatureFamily, unit)
end

local function readFacts(pe, unit)
	for key in pairs(facts) do
		facts[key] = nil
	end
	local reaction = readNumber(pe, (ask(UnitReaction, unit, "player")))
	-- 1 hated … 8 exalted; anything else would not fit its digit of the packed reaction.
	facts.reaction = reaction and reaction >= 1 and reaction <= 8 and math.floor(reaction) or nil
	local classification = plainText(pe, (ask(UnitClassification, unit)))
	facts.class = classification and NpcInfoLogic.CLASS_CODES[classification]
	readKind(pe, unit, facts)
	-- The second value is the race's file name, the same in every language.
	facts.race = plainText(pe, select(2, ask(UnitRace, unit)))
	local lines = tooltipLines(pe, unit)
	if lines then
		facts.title, facts.skin = titleOf(pe, lines), skinOf(pe, lines)
	end
	return facts
end

-- Reads `unit` into the shared reading: always level and health, the facts only when the player's
-- own data needs them (other datasets never stop the own data from growing).
local function readUnit(pe, unit, npcID)
	local known = pe:GetOwnNpcDetails(npcID)
	reading.build, reading.version, reading.difficulty = currentBuild, currentVersion, difficultyHere
	local level = readNumber(pe, (ask(UnitLevel, unit)))
	reading.level = level and math.floor(level) or nil
	local health = readNumber(pe, (ask(UnitHealthMax, unit)))
	reading.health = health and health > 0 and math.floor(health + 0.5) or nil
	reading.facts = NpcInfoLogic.NeedsFacts(known, currentBuild, plainText(pe, (ask(UnitFactionGroup, "player"))))
		and readFacts(pe, unit) or nil
	return known
end

-- A creature shown as `unit` that was not read this session yet.
local function onUnitShown(pe, unit)
	if not (UnitExists and UnitExists(unit)) or UnitPlayerControlled(unit) then
		return
	end
	local guid = UnitGUID(unit)
	if pe:IsSecret(guid) or not guid or readThisSession[guid] then
		return
	end
	local kind, npcID = SourceLogic.SourceOfGUID(guid)
	if kind ~= "npc" then
		return
	end
	if readCount >= MAX_READ_SPAWNS then
		readThisSession, readCount = {}, 0
	end
	readThisSession[guid], readCount = true, readCount + 1
	local known = readUnit(pe, unit, npcID)
	pe:RecordNpcReading(npcID, plainText(pe, UnitName(unit)), reading, known)
end

-- A failed read (a call missing on this client, a secret value) skips that unit, never the game.
local function readSafely(pe, unit)
	local ok, err = pcall(onUnitShown, pe, unit)
	if not ok then
		pe:DebugLog("NPC", "read failed: " .. tostring(err))
	end
end

local function rangeText(low, high)
	if not low then
		return "?"
	end
	return (high and high ~= low) and (low .. "-" .. high) or tostring(low)
end

local function healthText(byLevel)
	local parts = {}
	for level, value in pairs(byLevel) do
		local low, high = type(value) == "table" and value[1] or value, type(value) == "table" and value[2] or nil
		parts[#parts + 1] = level .. ": " .. rangeText(low, high)
	end
	table.sort(parts)
	return #parts > 0 and table.concat(parts, ", ") or "?"
end

-- The target's NPC id, or nil.
local function targetNpcID(pe)
	local guid = UnitExists and UnitExists("target") and UnitGUID("target")
	local kind, id = SourceLogic.SourceOfGUID(guid and not pe:IsSecret(guid) and guid or nil)
	return kind == "npc" and id or nil
end

-- The first value that is known, as text; "-" when none is.
local function shown(...)
	for position = 1, select("#", ...) do
		local value = select(position, ...)
		if value ~= nil then
			return tostring(value)
		end
	end
	return "-"
end

local function factsLine(details)
	return string.format(L["Title %s, type %s, family %s, race %s, class %s, skin %s, reaction %s/%s (Alliance/Horde)"],
		shown(details.title), shown(details.type, details.typeText), shown(details.family, details.familyText),
		shown(details.race), shown(details.class), shown(details.skin),
		shown(NpcInfoLogic.ReactionTo(details.reaction, "Alliance")), shown(NpcInfoLogic.ReactionTo(details.reaction, "Horde")))
end

local function printNpcDetails(pe, npcID)
	npcID = npcID or targetNpcID(pe)
	local details = npcID and pe:GetNpcDetails(npcID)
	if not details then
		pe:PrintMessage(L["No details known for that NPC. Target one or give its id."])
		return
	end
	pe:PrintMessage(string.format(L["NPC %d: level %s, health by level %s, build %s"], npcID,
		rangeText(details.levelMin or details.level, details.levelMax), healthText(details.health), shown(details.version)))
	pe:PrintMessage(factsLine(details))
end

--- `/tradewright npc [id]`: what the sightings know of an NPC, the target's when no id is given.
function Tradewright:PrintNpcDetails(npcID)
	local ok, err = pcall(printNpcDetails, self, npcID)
	if not ok then
		self:DebugLog("NPC", "print failed: " .. tostring(err))
		self:PrintMessage(L["No details known for that NPC. Target one or give its id."])
	end
end

local HANDLERS = {
	NAME_PLATE_UNIT_ADDED = readSafely,
	PLAYER_TARGET_CHANGED = function(pe) readSafely(pe, "target") end,
	UPDATE_MOUSEOVER_UNIT = function(pe) readSafely(pe, "mouseover") end,
	MERCHANT_SHOW = function(pe) readSafely(pe, "npc") end,
	TRAINER_SHOW = function(pe) readSafely(pe, "npc") end,
	GOSSIP_SHOW = function(pe) readSafely(pe, "npc") end,
	PLAYER_ENTERING_WORLD = onZoneChanged,
	ZONE_CHANGED_NEW_AREA = onZoneChanged,
}

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
	if Tradewright.db then
		HANDLERS[event](Tradewright, ...)
	end
end)
-- pcall: an event name the client does not know raises an error.
for event in pairs(HANDLERS) do
	pcall(frame.RegisterEvent, frame, event)
end

local version, build = ask(GetBuildInfo)
currentBuild, currentVersion = tonumber(build), type(version) == "string" and version or nil
