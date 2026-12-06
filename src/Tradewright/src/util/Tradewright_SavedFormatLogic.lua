local _, Tradewright = ...

--- Format versions of the saved files, the steps that bring older saved data up to date, and how
--- many constants a saved table costs when the game loads it. No WoW API.
---
--- Each saved global (`TradewrightAuctionDB`, …) keeps `formatVersion`, the last step it went
--- through. `STEPS[globalName]` lists that file's steps in order; step n turns version n - 1 into n.
--- A released step is never changed or reordered: a new shape is a new step at the end, so data
--- from any earlier version goes through every step in between.
local SavedFormatLogic = {}
Tradewright.SavedFormatLogic = SavedFormatLogic

-- The game compiles a saved file as one chunk, and a chunk holds at most this many different
-- constants, the global's own name included. One more and the game refuses the whole file
-- ("constant table overflow"), so the addon starts empty.
SavedFormatLogic.CONSTANT_LIMIT = 262143

-- Filled by the Logic file that owns each saved shape (this file, AuctionFormatLogic, …).
SavedFormatLogic.STEPS = {}

local function noChange()
end

-- The profit floor moved from whole gold to copper; keep a floor the player already picked.
local function moveMinProfitToCopper(saved)
	local opportunities = type(saved.settings) == "table" and saved.settings.opportunities
	if type(opportunities) == "table" and opportunities.minProfitCopper == nil and tonumber(opportunities.minProfitGold) then
		opportunities.minProfitCopper = tonumber(opportunities.minProfitGold) * 10000
	end
end

-- Hourly prices could be kept up to 90 days; they now go up to HOURLY_RETENTION_MAX_DAYS, and
-- the days before live on as daily prices.
local function capHourlyRetention(saved)
	local auction = type(saved.settings) == "table" and saved.settings.auction
	local maxDays = Tradewright.HOURLY_RETENTION_MAX_DAYS or 14
	if type(auction) == "table" and (tonumber(auction.historyRetentionDays) or 0) > maxDays then
		auction.historyRetentionDays = maxDays
	end
end

-- A supply row's count used to be how many more the character wanted than it held when the row
-- was added (`heldBefore`); it is now how many it wants to hold in all. Each open row's `stocked`
-- is set to what its character holds the next time that character is played.
local function dropSupplyHeldBefore(saved)
	local supplyList = type(saved.settings) == "table" and saved.settings.supplyList
	for _, row in ipairs(type(supplyList) == "table" and supplyList.rows or {}) do
		row.heldBefore = nil
	end
end

-- The global cooldown right after a craft was saved as a cooldown on every recipe of the
-- profession, unlearned ones included. Which entries were real cannot be told apart, so all go; opening a profession
-- window reads the real ones again.
local function dropRecipeCooldowns(saved)
	for _, character in pairs(type(saved.characters) == "table" and saved.characters or {}) do
		if type(character) == "table" then
			character.recipeCooldowns = nil
		end
	end
end

SavedFormatLogic.STEPS.TradewrightDB = {
	moveMinProfitToCopper, capHourlyRetention, dropSupplyHeldBefore, dropRecipeCooldowns,
}
-- Quest objects were kept as sources although they give only quest items, which are not counted.
local function dropQuestObjects(saved)
	Tradewright.SourceLogic.DropEmptyObjects(saved)
end

-- Kill loot was also counted as gathered from the corpse.
local function separateGathering(saved)
	Tradewright.SourceLogic.SeparateGathering(saved)
end

SavedFormatLogic.STEPS.TradewrightSourcesDB = { noChange, dropQuestObjects, separateGathering }

--- The version a saved table is at: 0 for data from before versions were kept.
function SavedFormatLogic.VersionOf(saved)
	return tonumber(type(saved) == "table" and saved.formatVersion) or 0
end

--- Marks new, empty saved data as already at the newest version: there is nothing to bring up to date.
function SavedFormatLogic.Stamp(saved, steps)
	saved.formatVersion = #steps
end

--- Runs every step after the saved version, in order, recording the version after each one.
--- `context` is handed to each step (the addon object in game). Returns `{ ran = { versions } }`,
--- plus `newer = true` when the data was saved by a newer version (left untouched), or
--- `failed = version, err = message` when a step raised an error (the version stays before it).
function SavedFormatLogic.Migrate(saved, steps, context)
	local result = { ran = {} }
	local from = SavedFormatLogic.VersionOf(saved)
	if from > #steps then
		result.newer = true
		return result
	end
	for version = from + 1, #steps do
		local ok, err = pcall(steps[version], saved, context)
		if not ok then
			result.failed, result.err = version, err
			return result
		end
		saved.formatVersion = version
		result.ran[#result.ran + 1] = version
	end
	return result
end

local PROGRESS_EVERY = 2000

local function noteValue(seen, value)
	local set = seen[type(value)]
	if set then
		set[value] = true
	end
end

-- Entries of the array part (1 .. #t) are written without a key, so their positions cost nothing.
local function isArrayPosition(key, arrayLength)
	return type(key) == "number" and key >= 1 and key <= arrayLength and key % 1 == 0
end

-- One key and its value: the key unless it is an array position, the value unless it is a table
-- (queued in `pending`, unless it is in `skip`: then its key goes too).
local function noteEntry(key, value, arrayLength, walk)
	local skipped = type(value) == "table" and walk.skip[value]
	if not skipped and not isArrayPosition(key, arrayLength) then
		noteValue(walk.seen, key)
	end
	if type(value) ~= "table" then
		noteValue(walk.seen, value)
	elseif not skipped then
		walk.pending[#walk.pending + 1] = value
	end
end

-- Walks every value under `root` once, noting each string and number, keys included. Tables in
-- `skip` (by identity) are left out with what they hold.
local function noteConstants(root, seen, onProgress, skip)
	local walk = { seen = seen, skip = skip, pending = { root } }
	local visited = 0
	while #walk.pending > 0 do
		local t = table.remove(walk.pending)
		local arrayLength = #t
		for key, value in pairs(t) do
			noteEntry(key, value, arrayLength, walk)
			visited = visited + 1
			if onProgress and visited % PROGRESS_EVERY == 0 then
				onProgress()
			end
		end
	end
end

local function countKeys(set)
	local count = 0
	for _ in pairs(set) do
		count = count + 1
	end
	return count
end

--- How many constants the saved global `name` holding `root` costs when its file is loaded: every
--- different string and number in it (a number and a string with the same digits count twice), and
--- the name. `onProgress`, when given, is called every few thousand values, so a caller can spread
--- the count over several frames (by yielding a coroutine). `skip` is a set of tables that are not
--- saved (kept in memory only), left out with their keys.
function SavedFormatLogic.CountConstants(root, name, onProgress, skip)
	local seen = { string = {}, number = {} }
	if name then
		seen.string[name] = true
	end
	if type(root) == "table" then
		noteConstants(root, seen, onProgress, skip or {})
	else
		noteValue(seen, root)
	end
	return countKeys(seen.string) + countKeys(seen.number)
end

--- Share of the game's limit `count` constants take, from 0 to 1 (or above, for a file the game refuses).
function SavedFormatLogic.ShareOfLimit(count)
	return (tonumber(count) or 0) / SavedFormatLogic.CONSTANT_LIMIT
end

return SavedFormatLogic
