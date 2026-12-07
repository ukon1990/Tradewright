local _, Tradewright = ...

--- Pure helpers for merging a restore from the website (Tradewright_Data's personal data) into the
--- saved files. No WoW API.
---
--- Without a mode, a restore only adds what the saved files lack and never replaces anything saved here, which is
--- as new as the restore or newer:
---   characters   a character's professions entry, when this account has none for it
---   holdings     a character's bags and bank, when this account has none saved for it
---   warbandBank  when none is saved
---   ledger       events not saved yet, the same event being (characterKey, ts, kind, itemID, quantity);
---                income days not saved yet for a character
---   salvageLog   entries not saved yet, the same entry being (t, id, who)
--- Times count to the millisecond: mail events have fractional seconds, the website keeps milliseconds.
---
--- A restore with `mode = "replace"` (the website's data was chosen as the newer one, when syncing
--- between computers) replaces the holdings of every character it holds, and the warband bank when it
--- has one; characters it lacks stay as they are. A character's professions saved here stay, as the
--- website only knows which ones it has, not their recipes; its other details become the restore's.
--- Ledger, income and salvage log are added to as above in both modes.
---
--- The restore comes through JSON, which only has text keys, and the desktop app turns keys that are
--- whole numbers into numbers. Tables keyed by item ID or day get number keys here; profession and
--- recipe keys are text in the saved files, so they get text keys.
local PersonalRestoreLogic = {}
Tradewright.PersonalRestoreLogic = PersonalRestoreLogic

-- A copy of `map` with every key that is a whole number written as text turned back into a number.
local function numberKeys(map)
	if type(map) ~= "table" then
		return map
	end
	local out = {}
	for key, value in pairs(map) do
		out[type(key) == "string" and key:match("^%-?%d+$") and tonumber(key) or key] = value
	end
	return out
end

-- A copy of `map` with every key written as text.
local function textKeys(map)
	if type(map) ~= "table" then
		return map
	end
	local out = {}
	for key, value in pairs(map) do
		out[tostring(key)] = value
	end
	return out
end

local function copy(map)
	local out = {}
	for key, value in pairs(map) do
		out[key] = value
	end
	return out
end

-- A character's professions entry keyed by skill line as text, each profession's recipes too.
local function characterWithTextKeys(character)
	local out = copy(character)
	out.professions = textKeys(character.professions)
	for key, profession in pairs(type(out.professions) == "table" and out.professions or {}) do
		if type(profession) == "table" and type(profession.recipes) == "table" then
			out.professions[key] = copy(profession)
			out.professions[key].recipes = textKeys(profession.recipes)
		end
	end
	return out
end

-- A copy of `base` with every entry of `over` on top; either may be missing.
local function overlay(base, over)
	local out = copy(type(base) == "table" and base or {})
	for key, value in pairs(type(over) == "table" and over or {}) do
		out[key] = value
	end
	return out
end

-- The restored character, keeping what only the one saved here (if any) has: its professions with
-- their recipes, and details such as the game build.
local function characterOverSaved(character, saved)
	local restored = characterWithTextKeys(character)
	if type(saved) ~= "table" then
		return restored
	end
	local out = overlay(saved, restored)
	out.meta = overlay(saved.meta, restored.meta)
	out.professions = overlay(restored.professions, saved.professions)
	return out
end

local ITEM_COUNT_FIELDS = { "bags", "bank", "boundInBank" }

local function holdingWithNumberKeys(holding)
	local out = copy(holding)
	for _, field in ipairs(ITEM_COUNT_FIELDS) do
		out[field] = numberKeys(holding[field])
	end
	return out
end

-- Adds every entry of `restored` whose key `saved` lacks, or every entry when `replace`; returns how many.
local function addMissing(saved, restored, convert, replace)
	local added = 0
	for key, value in pairs(type(restored) == "table" and restored or {}) do
		if (replace or saved[key] == nil) and type(value) == "table" then
			saved[key] = convert and convert(value, saved[key]) or value
			added = added + 1
		end
	end
	return added
end

-- A time in whole milliseconds, as text: 1764851234.5671234 and 1764851234.567 are the same.
local function millis(seconds)
	local value = tonumber(seconds)
	return value and string.format("%.0f", math.floor(value * 1000 + 0.5)) or tostring(seconds)
end

local function eventIdentity(event)
	return table.concat({
		tostring(event.characterKey), millis(event.ts), tostring(event.kind), tostring(event.itemID), tostring(event.quantity),
	}, "|")
end

local function salvageIdentity(entry)
	return table.concat({ millis(entry.t), tostring(entry.id), tostring(entry.who) }, "|")
end

local function identities(list, identity)
	local known = {}
	for _, entry in ipairs(list) do
		known[identity(entry)] = true
	end
	return known
end

-- Appends the entries of `restored` that `list` lacks by `identity`, keeps `list` in time order
-- (`timeField`) and returns how many were added.
local function addMissingEntries(list, restored, identity, timeField, convert)
	local known, added = identities(list, identity), 0
	for _, entry in ipairs(type(restored) == "table" and restored or {}) do
		if type(entry) == "table" and tonumber(entry[timeField]) and not known[identity(entry)] then
			known[identity(entry)] = true
			list[#list + 1] = convert and convert(entry) or entry
			added = added + 1
		end
	end
	if added > 0 then
		table.sort(list, function(a, b) return (tonumber(a[timeField]) or 0) < (tonumber(b[timeField]) or 0) end)
	end
	return added
end

local function salvageWithNumberKeys(entry)
	local out = copy(entry)
	out.r, out.p = numberKeys(entry.r), numberKeys(entry.p)
	return out
end

local function addIncomeDays(income, restored)
	local added = 0
	for characterKey, days in pairs(type(restored) == "table" and restored or {}) do
		if type(days) == "table" then
			income[characterKey] = income[characterKey] or {}
			added = added + addMissing(income[characterKey], numberKeys(days))
		end
	end
	return added
end

--- Merges `restore` (the personal table: characters, holdings, warbandBank, ledger, salvageLog) into
--- `saved = { characters, inventory, ledger }`: the professions characters table, the inventory
--- saved table (holdings, warbandBank, salvageLog) and the ledger (events, income). Returns how much
--- was added (or replaced): `{ characters, holdings, events, incomeDays, salvage }`.
function PersonalRestoreLogic.Merge(saved, restore)
	local inventory, ledger = saved.inventory, saved.ledger
	local restoredLedger = type(restore.ledger) == "table" and restore.ledger or {}
	local replace = restore.mode == "replace"
	inventory.holdings = inventory.holdings or {}
	inventory.salvageLog = inventory.salvageLog or {}
	ledger.events, ledger.income = ledger.events or {}, ledger.income or {}
	local added = {
		characters = addMissing(saved.characters, restore.characters, characterOverSaved, replace),
		holdings = addMissing(inventory.holdings, restore.holdings, holdingWithNumberKeys, replace),
		events = addMissingEntries(ledger.events, restoredLedger.events, eventIdentity, "ts"),
		incomeDays = addIncomeDays(ledger.income, restoredLedger.income),
		salvage = addMissingEntries(inventory.salvageLog, restore.salvageLog, salvageIdentity, "t", salvageWithNumberKeys),
	}
	if (replace or inventory.warbandBank == nil) and type(restore.warbandBank) == "table" then
		inventory.warbandBank = holdingWithNumberKeys(restore.warbandBank)
		added.holdings = added.holdings + 1
	end
	return added
end

--- True when the restore holds (professions entry or holdings) one of `characterKeys` ("Name-Realm"):
--- the logged-in character and those this WoW account has saved data for. Then it belongs to this
--- account, a new alt included: the data addon is shared by every account of the game install.
function PersonalRestoreLogic.HoldsAnyCharacter(restore, characterKeys)
	for _, characterKey in ipairs(characterKeys) do
		for _, map in ipairs({ restore.characters, restore.holdings }) do
			if type(map) == "table" and type(map[characterKey]) == "table" then
				return true
			end
		end
	end
	return false
end

--- True when a merge added anything.
function PersonalRestoreLogic.AddedAnything(added)
	for _, count in pairs(added) do
		if count > 0 then
			return true
		end
	end
	return false
end
