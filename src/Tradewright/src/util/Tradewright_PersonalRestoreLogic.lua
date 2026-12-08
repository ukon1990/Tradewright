local _, Tradewright = ...

--- Pure helpers for merging a restore from the website (Tradewright_Data's personal data) into the
--- saved files. No WoW API.
---
--- The restore and the saved files are combined; what was seen last wins:
---   holdings     a character's copy with the later `seenAt`, and apart from it the bank with the later
---                `bankSeenAt`. A restore without that time (older uploads) counts as seen with the
---                character, and its empty bank (perhaps never opened) replaces nothing
---   warbandBank  the same way; without a time, as seen with the latest character of the restore
---   ledger       all events of both; income per character, day and source: the larger amounts, as they
---                only grow during a day
---   salvageLog   all entries of both
---   characters   those this account lacks
--- An event is the same by (characterKey, ts, kind, itemID, quantity), a salvage entry by (t, id, who);
--- several alike on one side are real (stacks sold at once), so the larger number of them is kept.
--- A vendor event grows all day (IncomeLogic.MergeIntoDayEvent): it is the same by (characterKey, ts,
--- itemID), and its largest copy is kept; the website also holds the smaller ones of earlier uploads.
--- Times count to the millisecond: mail events have fractional seconds, the website keeps milliseconds.
---
--- `mode = "replace"` or `"merge"` (syncing between computers) also takes the restore's holdings and warband bank when
--- neither side has a time, and the restore's details of a character. The professions saved here stay, as
--- the website only knows which ones a character has, not their recipes.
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

local function dayEventIdentity(event)
	return table.concat({ tostring(event.characterKey), millis(event.ts), tostring(event.itemID) }, "|")
end

local function isDayEvent(event)
	return type(event) == "table" and event.kind == "vendor" and tonumber(event.ts) ~= nil
end

-- The largest vendor event of each identity in `events`.
local function largestDayEvents(events)
	local largest = {}
	for _, event in ipairs(type(events) == "table" and events or {}) do
		if isDayEvent(event) then
			local key = dayEventIdentity(event)
			if not largest[key] or (tonumber(event.quantity) or 0) > (tonumber(largest[key].quantity) or 0) then
				largest[key] = event
			end
		end
	end
	return largest
end

-- Adds the restored vendor events `events` lacks, raises those that grew; returns how many.
local function addDayEvents(events, restored)
	local saved, count = largestDayEvents(events), 0
	for key, event in pairs(largestDayEvents(restored)) do
		local own = saved[key]
		if not own then
			events[#events + 1] = copy(event)
			count = count + 1
		elseif (tonumber(event.quantity) or 0) > (tonumber(own.quantity) or 0) then
			own.quantity, own.totalCopper, own.unitCopper = event.quantity, event.totalCopper, event.unitCopper
			count = count + 1
		end
	end
	return count
end

local function withoutDayEvents(events)
	local out = {}
	for _, event in ipairs(type(events) == "table" and events or {}) do
		if not isDayEvent(event) then
			out[#out + 1] = event
		end
	end
	return out
end

local function salvageIdentity(entry)
	return table.concat({ millis(entry.t), tostring(entry.id), tostring(entry.who) }, "|")
end

local function identityCounts(list, identity)
	local counts = {}
	for _, entry in ipairs(list) do
		local key = identity(entry)
		counts[key] = (counts[key] or 0) + 1
	end
	return counts
end

local function sortByTime(list, timeField)
	table.sort(list, function(a, b) return (tonumber(a[timeField]) or 0) < (tonumber(b[timeField]) or 0) end)
end

-- Appends the entries of `restored` that `list` lacks by `identity` (of several alike, those beyond as
-- many as `list` has), keeps `list` in time order (`timeField`) and returns how many were added.
local function addMissingEntries(list, restored, identity, timeField, convert)
	local unmatched, added = identityCounts(list, identity), 0
	for _, entry in ipairs(type(restored) == "table" and restored or {}) do
		if type(entry) == "table" and tonumber(entry[timeField]) then
			local key = identity(entry)
			if unmatched[key] and unmatched[key] > 0 then
				unmatched[key] = unmatched[key] - 1
			else
				list[#list + 1] = convert and convert(entry) or entry
				added = added + 1
			end
		end
	end
	sortByTime(list, timeField)
	return added
end

local function salvageWithNumberKeys(entry)
	local out = copy(entry)
	out.r, out.p = numberKeys(entry.r), numberKeys(entry.p)
	return out
end

-- Raises the amounts of one saved income day to the restored ones where those are larger; true when any was.
local function raiseIncomeDay(saved, restored)
	local raised = false
	for source, amounts in pairs(restored) do
		saved[source] = saved[source] or {}
		for field, amount in pairs(type(amounts) == "table" and amounts or {}) do
			if tonumber(amount) and tonumber(amount) > (tonumber(saved[source][field]) or 0) then
				saved[source][field], raised = amount, true
			end
		end
	end
	return raised
end

-- Returns how many of one character's saved income days were raised or added.
local function raiseIncomeDays(saved, restored)
	local count = 0
	for day, sources in pairs(type(restored) == "table" and restored or {}) do
		saved[day] = saved[day] or {}
		if type(sources) == "table" and raiseIncomeDay(saved[day], sources) then
			count = count + 1
		end
	end
	return count
end

local function addIncomeDays(income, restored)
	local added = 0
	for characterKey, days in pairs(type(restored) == "table" and restored or {}) do
		income[characterKey] = income[characterKey] or {}
		added = added + raiseIncomeDays(income[characterKey], numberKeys(days))
	end
	return added
end

-- True when something seen at `restoredAt` is newer than the saved one; `unknown` when neither has a time.
local function isNewer(restoredAt, savedAt, unknown)
	restoredAt, savedAt = tonumber(restoredAt), tonumber(savedAt)
	if not restoredAt and not savedAt then
		return unknown
	end
	return (restoredAt or 0) > (savedAt or 0)
end

-- The bank fields of `from` written into `to`.
local function takeBank(to, from)
	to.bank, to.boundInBank, to.bankSeenAt = from.bank, from.boundInBank, from.bankSeenAt
end

local function isEmpty(counts)
	return type(counts) ~= "table" or next(counts) == nil
end

-- True when the bank of a restored holding should replace the saved one; `restoredAt` is when it was
-- seen at the latest, for a restore that does not say.
local function takesRestoredBank(restored, saved, restoredAt)
	if isEmpty(restored.bank) and not restored.bankSeenAt then
		return false
	end
	if isEmpty(saved.bank) and not saved.bankSeenAt then
		return true
	end
	return isNewer(restored.bankSeenAt or restoredAt, saved.bankSeenAt, true)
end

-- Both copies of one character's holdings combined, or nil when the saved one stays as it is.
-- `fromSync` marks a copy this computer did not count itself.
local function newestHolding(restored, saved, replace)
	if type(saved) ~= "table" then
		restored.fromSync = true
		return restored
	end
	local bankIsRestored = takesRestoredBank(restored, saved, restored.seenAt)
	if isNewer(restored.seenAt, saved.seenAt, replace) then
		local out = overlay(saved, restored)
		takeBank(out, bankIsRestored and restored or saved)
		out.fromSync = true
		return out
	end
	local bankNeverSeenHere = isEmpty(saved.bank) and not saved.bankSeenAt
	if bankIsRestored and (restored.bankSeenAt or (bankNeverSeenHere and restored.seenAt)) then
		local out = copy(saved)
		takeBank(out, restored)
		return out
	end
	return nil
end

local function addHoldings(holdings, restored, replace)
	local added = 0
	for characterKey, value in pairs(type(restored) == "table" and restored or {}) do
		local newest = type(value) == "table" and newestHolding(holdingWithNumberKeys(value), holdings[characterKey], replace)
		if newest then
			holdings[characterKey] = newest
			added = added + 1
		end
	end
	return added
end

-- The latest time a character in the restore was seen; nil when none has one.
local function lastSeenAt(holdings)
	local latest
	for _, holding in pairs(type(holdings) == "table" and holdings or {}) do
		local seenAt = type(holding) == "table" and tonumber(holding.seenAt)
		if seenAt and seenAt > (latest or 0) then
			latest = seenAt
		end
	end
	return latest
end

-- Returns how many warband banks were taken from the restore: 0 or 1.
local function addWarbandBank(inventory, restore, replace)
	local saved = inventory.warbandBank
	if type(restore.warbandBank) ~= "table" then
		return 0
	end
	local restored = holdingWithNumberKeys(restore.warbandBank)
	if saved ~= nil and not ((replace or restored.bankSeenAt) and takesRestoredBank(restored, saved, lastSeenAt(restore.holdings))) then
		return 0
	end
	local warbandBank = overlay(saved, restored)
	takeBank(warbandBank, restored)
	inventory.warbandBank = warbandBank
	return 1
end

--- Merges `restore` (the personal table: characters, holdings, warbandBank, ledger, salvageLog) into
--- `saved = { characters, inventory, ledger }`: the professions characters table, the inventory
--- saved table (holdings, warbandBank, salvageLog) and the ledger (events, income). Returns how much
--- was added (or replaced): `{ characters, holdings, events, incomeDays, salvage }`.
function PersonalRestoreLogic.Merge(saved, restore)
	local inventory, ledger = saved.inventory, saved.ledger
	local restoredLedger = type(restore.ledger) == "table" and restore.ledger or {}
	local replace = restore.mode == "replace" or restore.mode == "merge"
	inventory.holdings = inventory.holdings or {}
	inventory.salvageLog = inventory.salvageLog or {}
	ledger.events, ledger.income = ledger.events or {}, ledger.income or {}
	local added = {
		characters = addMissing(saved.characters, restore.characters, characterOverSaved, replace),
		holdings = addHoldings(inventory.holdings, restore.holdings, replace),
		events = addDayEvents(ledger.events, restoredLedger.events)
			+ addMissingEntries(ledger.events, withoutDayEvents(restoredLedger.events), eventIdentity, "ts"),
		incomeDays = addIncomeDays(ledger.income, restoredLedger.income),
		salvage = addMissingEntries(inventory.salvageLog, restore.salvageLog, salvageIdentity, "t", salvageWithNumberKeys),
	}
	added.holdings = added.holdings + addWarbandBank(inventory, restore, replace)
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
