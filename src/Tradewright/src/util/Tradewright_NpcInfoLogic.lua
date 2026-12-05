local _, Tradewright = ...

--- What the sightings store keeps about an NPC beyond its name and places: level, health, how it
--- stands to each faction, its title, creature type, race, whether it can be skinned, and the game
--- build it was last read in. No WoW API.
---
--- Saved on `store.npcs[npcKey]`, every field left out while unknown:
---   level            one level seen, or `levelMin` + `levelMax` once two differ (-1: a boss, "??")
---   hp               its health while it has one level and one health reading (most mobs)
---   health           `{ [level] = max }` outside instances otherwise; `{ min, max }` once two differ
---   healthIn         `{ [difficultyKey] = { [level] = … } }` inside instances, as `health`
---   profile          index into `store.profiles`: the NPC's facts
---
--- Facts repeat over many NPCs (every wolf is a hostile beast of the wolf family that can be
--- skinned), so each different set is saved once in `store.profiles`, with these fields:
---   reaction         `allianceReaction * 10 + hordeReaction`, each 1–8 as UnitReaction gives it, 0 unseen
---   class            CLASS_CODES (an NPC without one is "normal")
---   type, family     the game's creature type and family ids
---   typeText, familyText, title, race   indexes into `store.texts` (type and family as text only
---                    when the client gave no id; race is the game's file name, e.g. "Tauren")
---   skin             SKIN_CODES: what gathering its corpse takes
---   build            index into `store.builds` (`{ build, version }`) of the build they were read in
---
--- Facts are read once per build; level and health only widen. A reading that tells nothing new
--- writes nothing. Every index is the store's own: shipping re-indexes them.
local NpcInfoLogic = {}
Tradewright.NpcInfoLogic = NpcInfoLogic

NpcInfoLogic.CLASS_CODES = { elite = 1, rare = 2, rareelite = 3, worldboss = 4 }
NpcInfoLogic.SKIN_CODES = { leather = 1, herb = 2, ore = 3, engineering = 4 }
-- Facts held as a number as they are, and those held as an index into `store.texts`.
local NUMBER_FACTS = { "class", "type", "family", "skin" }
local TEXT_FACTS = { "title", "race", "typeText", "familyText" }
-- Every field of a profile, in the order its lookup key is built from.
local PROFILE_FIELDS = { "class", "type", "family", "skin", "title", "race", "typeText", "familyText", "reaction", "build" }
local FACTION_DIGIT = { Alliance = 10, Horde = 1 }

-- ---------- Shared lists: texts, builds and profiles ----------

-- Reverse lookups of a store's lists, built on first use and kept per store table (weak: a dropped
-- store takes its lookups with it).
local lookups = setmetatable({}, { __mode = "k" })

local function lookupOf(store, listName, keyOf)
	lookups[store] = lookups[store] or {}
	local lookup = lookups[store][listName]
	if not lookup then
		lookup = {}
		for position, entry in ipairs(store[listName]) do
			lookup[keyOf(entry)] = position
		end
		lookups[store][listName] = lookup
	end
	return lookup
end

-- The position of `entry` in `store[listName]`, added at the end when new.
local function intern(store, listName, entry, keyOf)
	local lookup, key = lookupOf(store, listName, keyOf), keyOf(entry)
	if not lookup[key] then
		local list = store[listName]
		list[#list + 1] = entry
		lookup[key] = #list
	end
	return lookup[key]
end

local function itself(text)
	return text
end

--- The index of `text` in `store.texts`, added when new. nil for no text.
function NpcInfoLogic.InternText(store, text)
	if type(text) ~= "string" or text == "" then
		return nil
	end
	return intern(store, "texts", text, itself)
end

function NpcInfoLogic.TextOf(store, position)
	local text = position and store.texts[position]
	return type(text) == "string" and text or nil
end

local function buildNumber(known)
	return known[1]
end

--- The index of `build` in `store.builds` (`{ { build, version }, … }`), added when new.
function NpcInfoLogic.InternBuild(store, build, version)
	if not build then
		return nil
	end
	return intern(store, "builds", { build, version }, buildNumber)
end

--- The build number and version string at `position` of `store.builds`, or nil.
function NpcInfoLogic.BuildOf(store, position)
	local known = position and store.builds[position]
	if known then
		return known[1], known[2]
	end
	return nil
end

local function profileKey(profile)
	local parts = {}
	for position, field in ipairs(PROFILE_FIELDS) do
		parts[position] = tostring(profile[field] or "")
	end
	return table.concat(parts, "|")
end

--- The index in `store.profiles` of `facts` (texts as text, `build` and `version` as read), added
--- when new. nil when the facts hold nothing.
function NpcInfoLogic.InternProfile(store, facts)
	local profile = { reaction = facts.reaction ~= 0 and facts.reaction or nil }
	for _, field in ipairs(NUMBER_FACTS) do
		profile[field] = facts[field]
	end
	for _, field in ipairs(TEXT_FACTS) do
		profile[field] = NpcInfoLogic.InternText(store, facts[field])
	end
	profile.build = NpcInfoLogic.InternBuild(store, facts.build, facts.version)
	if next(profile) == nil then
		return nil
	end
	return intern(store, "profiles", profile, profileKey)
end

--- The facts of the profile at `position`, texts as text and `build`, `version` as read; nil when none.
function NpcInfoLogic.ProfileOf(store, position)
	local profile = position and store.profiles[position]
	if type(profile) ~= "table" then
		return nil
	end
	local facts = { reaction = profile.reaction }
	for _, field in ipairs(NUMBER_FACTS) do
		facts[field] = profile[field]
	end
	for _, field in ipairs(TEXT_FACTS) do
		facts[field] = NpcInfoLogic.TextOf(store, profile[field])
	end
	facts.build, facts.version = NpcInfoLogic.BuildOf(store, profile.build)
	return facts
end

--- The key a difficulty is kept under: the game's difficulty id, with the keystone level or delve
--- tier after a colon when there is one ("8:12"). nil outside instances.
function NpcInfoLogic.DifficultyKey(difficultyID, level)
	if not difficultyID or difficultyID == 0 then
		return nil
	end
	return level and (difficultyID .. ":" .. level) or difficultyID
end

-- ---------- Ranges ----------

-- A min and max kept as one number while they are the same.
local function rangeOf(value)
	if type(value) == "table" then
		return value[1], value[2]
	end
	return value, value
end

-- `value` widened to hold `reading`, or nil when it already does (or `reading` is no number).
local function widened(value, reading)
	if type(reading) ~= "number" then
		return nil
	elseif type(rangeOf(value)) ~= "number" then
		return reading
	end
	local low, high = rangeOf(value)
	if reading >= low and reading <= high then
		return nil
	end
	low, high = math.min(low, reading), math.max(high, reading)
	return low == high and low or { low, high }
end

local function widenLevel(npc, level)
	local known = npc.levelMin and { npc.levelMin, npc.levelMax } or npc.level
	local value = level and widened(known, level)
	if value == nil then
		return false
	end
	if type(value) == "table" then
		npc.level, npc.levelMin, npc.levelMax = nil, value[1], value[2]
	else
		npc.level = value
	end
	return true
end

-- Health by level, in `byLevel`. Returns whether it changed.
local function widenHealth(byLevel, level, health)
	local value = widened(byLevel[level], health)
	if value == nil then
		return false
	end
	byLevel[level] = value
	return true
end

local function copyHealth(target, byLevel)
	for level, value in pairs(byLevel or {}) do
		local low, high = rangeOf(value)
		widenHealth(target, level, low)
		widenHealth(target, level, high)
	end
end

--- An NPC's open-world health as `{ [level] = value }`, whether it is saved as `hp` or `health`.
--- A new table when it is `hp`: write it back with StoreHealth.
local function openWorldHealth(npc)
	if npc.hp and npc.level then
		return { [npc.level] = npc.hp }
	end
	return npc.health or {}
end

-- Saves open-world health as `hp` when the NPC has one level and one value, else as `health`.
local function storeOpenWorldHealth(npc, byLevel)
	local level, value = next(byLevel)
	if level ~= nil and next(byLevel, level) == nil and level == npc.level and type(value) == "number" then
		npc.hp, npc.health = value, nil
	else
		npc.hp, npc.health = nil, level ~= nil and byLevel or nil
	end
end

local function instanceHealth(npc, difficultyKey)
	npc.healthIn = npc.healthIn or {}
	npc.healthIn[difficultyKey] = npc.healthIn[difficultyKey] or {}
	return npc.healthIn[difficultyKey]
end

local function knownHealth(known, level, difficultyKey)
	local byLevel = difficultyKey and (known.healthIn or {})[difficultyKey] or known.health
	return byLevel and byLevel[level]
end

-- ---------- Reaction ----------

--- How an NPC stands to a player of `faction` (1 hated … 8 exalted), from a packed reaction; nil unseen.
function NpcInfoLogic.ReactionTo(packed, faction)
	local digit = FACTION_DIGIT[faction]
	local value = digit and packed and math.floor(packed / digit) % 10
	return value ~= 0 and value or nil
end

local function withReaction(packed, faction, reaction)
	local digit = FACTION_DIGIT[faction]
	local current = NpcInfoLogic.ReactionTo(packed, faction) or 0
	return (packed or 0) + (reaction - current) * digit
end

-- `packed` with every faction `other` has seen taken over from it.
local function mergedReaction(packed, other)
	for faction in pairs(FACTION_DIGIT) do
		local reaction = NpcInfoLogic.ReactionTo(other, faction)
		packed = reaction and withReaction(packed, faction, reaction) or packed
	end
	return packed
end

-- ---------- Reading and writing ----------

--- Whether the facts of an NPC are worth reading again: never read, read in another build, or not
--- yet seen by a player of `faction`. `known` is Details over every store.
function NpcInfoLogic.NeedsFacts(known, build, faction)
	if not known or known.build ~= build then
		return true
	end
	return FACTION_DIGIT[faction] ~= nil and NpcInfoLogic.ReactionTo(known.reaction, faction) == nil
end

-- `known`'s facts with every one `facts` gives laid over them; `facts.reaction` merges per faction.
local function overlaidFacts(known, facts)
	local result = { reaction = mergedReaction(known.reaction, facts.reaction) }
	for _, list in ipairs({ NUMBER_FACTS, TEXT_FACTS }) do
		for _, field in ipairs(list) do
			if facts[field] ~= nil then
				result[field] = facts[field]
			else
				result[field] = known[field]
			end
		end
	end
	result.build, result.version = facts.build or known.build, facts.version or known.version
	return result
end

-- Whether two sets of facts say the same.
local function sameFacts(a, b)
	for _, field in ipairs(PROFILE_FIELDS) do
		if a[field] ~= b[field] then
			return false
		end
	end
	return true
end

-- The facts part of a reading: a new profile when anything differs from what is known, the build
-- moving on included.
local function mergeFacts(store, npc, reading, known)
	local read = { build = reading.build, version = reading.version }
	for field, value in pairs(reading.facts) do
		read[field] = value
	end
	read.reaction = FACTION_DIGIT[reading.faction] and reading.facts.reaction
		and withReaction(nil, reading.faction, reading.facts.reaction) or nil
	local facts = overlaidFacts(known, read)
	if sameFacts(facts, known) then
		return false
	end
	npc.profile = NpcInfoLogic.InternProfile(store, facts)
	return true
end

-- Level and health widen against `known`: a range the shipped data already covers is not saved again.
local function mergeRanges(npc, reading, known)
	local level, difficulty = reading.level, reading.difficulty
	if not level then
		return false
	end
	-- Taken out before the level widens: `hp` belongs to the level the NPC had.
	local openWorld = openWorldHealth(npc)
	local changed = widenLevel(known, level) and widenLevel(npc, level)
	if reading.health and widened(knownHealth(known, level, difficulty), reading.health) then
		local byLevel = difficulty and instanceHealth(npc, difficulty) or openWorld
		changed = widenHealth(byLevel, level, reading.health) or changed
	end
	storeOpenWorldHealth(npc, openWorld)
	return changed
end

--- Writes what a reading adds to `npc` (the saved store's record). `reading = { build, version,
--- faction, level, health, difficulty, facts }`: `difficulty` a DifficultyKey, `facts` only when
--- they were read (NeedsFacts) as `{ reaction, class, type, family, typeText, familyText, title,
--- race, skin }` with texts as text. `known` is Details over every store, or nil. Returns whether
--- anything was written.
function NpcInfoLogic.Merge(store, npc, reading, known)
	known = known or { health = {}, healthIn = {} }
	local changed = mergeRanges(npc, reading, known)
	if reading.facts then
		changed = mergeFacts(store, npc, reading, known) or changed
	end
	return changed
end

-- ---------- Reading back ----------

local function addDetails(details, store, npc)
	local facts = NpcInfoLogic.ProfileOf(store, npc.profile)
	if facts then
		local merged = overlaidFacts(details, facts)
		for field, value in pairs(merged) do
			details[field] = value
		end
	end
	widenLevel(details, npc.levelMin or npc.level)
	widenLevel(details, npc.levelMax or npc.level)
	copyHealth(details.health, openWorldHealth(npc))
	for difficultyKey, byLevel in pairs(npc.healthIn or {}) do
		details.healthIn[difficultyKey] = details.healthIn[difficultyKey] or {}
		copyHealth(details.healthIn[difficultyKey], byLevel)
	end
end

local function detailsOf(store, npc)
	local details = { health = {}, healthIn = {} }
	if npc then
		addDetails(details, store, npc)
	end
	return details
end

--- What the store that knows an NPC best (SourceLogic.StrongestNpc; stores are never mixed) knows
--- of it: its facts as InternProfile takes them, `level` or `levelMin` + `levelMax`, `health` and
--- `healthIn` as tables. nil when no store has the NPC.
function NpcInfoLogic.Details(stores, npcKey)
	local npc, store = Tradewright.SourceLogic.StrongestNpc(stores, npcKey)
	if not npc then
		return nil
	end
	local details = { health = {}, healthIn = {} }
	addDetails(details, store, npc)
	return details
end

-- ---------- Shipping and pruning (see Tradewright_SourceShipping.lua) ----------

--- Adds what `npc` of a collector's `store` tells to `target` of the `shipped` store, texts, builds
--- and profiles re-indexed. Ranges widen; facts read in an older build than the shipped ones are
--- left out.
function NpcInfoLogic.Ship(shipped, target, store, npc)
	local known, source = detailsOf(shipped, target), detailsOf(store, npc)
	local byLevel = openWorldHealth(target)
	widenLevel(target, source.levelMin or source.level)
	widenLevel(target, source.levelMax or source.level)
	copyHealth(byLevel, source.health)
	storeOpenWorldHealth(target, byLevel)
	for difficultyKey, sourceByLevel in pairs(source.healthIn) do
		copyHealth(instanceHealth(target, difficultyKey), sourceByLevel)
	end
	if npc.profile and not (source.build and known.build and source.build < known.build) then
		target.profile = NpcInfoLogic.InternProfile(shipped, overlaidFacts(known, source))
	end
end

-- Removes the levels of `byLevel` whose range `knownByLevel` covers.
local function pruneHealth(byLevel, knownByLevel)
	for level, value in pairs(byLevel) do
		local low, high = rangeOf(value)
		local known = knownByLevel and knownByLevel[level]
		if known and not widened(known, low) and not widened(known, high) then
			byLevel[level] = nil
		end
	end
	return byLevel
end

local function pruneLevels(npc, known)
	local low, high = npc.levelMin or npc.level, npc.levelMax or npc.level
	local knownLevels = known.levelMin and { known.levelMin, known.levelMax } or known.level
	if low and knownLevels and not widened(knownLevels, low) and not widened(knownLevels, high) then
		npc.level, npc.levelMin, npc.levelMax = nil, nil, nil
	end
end

local function pruneRanges(npc, known)
	local byLevel = pruneHealth(openWorldHealth(npc), known.health)
	pruneLevels(npc, known)
	storeOpenWorldHealth(npc, byLevel)
	for difficultyKey, instanceByLevel in pairs(npc.healthIn or {}) do
		pruneHealth(instanceByLevel, known.healthIn[difficultyKey])
		npc.healthIn[difficultyKey] = next(instanceByLevel) and instanceByLevel or nil
	end
	npc.healthIn = npc.healthIn and next(npc.healthIn) and npc.healthIn or nil
end

local INFO_FIELDS = { "level", "levelMin", "hp", "health", "healthIn", "profile" }

--- Drops from a saved `npc` what the shipped record `knownNpc` already says. Returns whether the
--- saved record still tells anything of its own here.
function NpcInfoLogic.Prune(store, npc, shipped, knownNpc)
	local known = detailsOf(shipped, knownNpc)
	local own = NpcInfoLogic.ProfileOf(store, npc.profile)
	if own and sameFacts(overlaidFacts(known, own), known) then
		npc.profile = nil
	end
	pruneRanges(npc, known)
	for _, field in ipairs(INFO_FIELDS) do
		if npc[field] ~= nil then
			return true
		end
	end
	return false
end

return NpcInfoLogic
