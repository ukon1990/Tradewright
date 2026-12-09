local _, Tradewright = ...

--- Pure helpers for the steps of leveling a profession that are no crafts: the trainer, book or
--- quest that lifts a skill cap. No WoW API.
---
--- A shipped step (Tradewright_ProfessionStepData.lua) is
--- `{ cap, kind, name, skillRequired, level, cost, itemID, questID, items, npcs }`: `kind` is "trainer",
--- "book" or "quest"; `items = { { itemID, quantity } }` is what a quest asks for;
--- `npcs = { { name, faction, mapID, x, y } }` with x and y from 0 to 1, and no `faction` for an NPC
--- that deals with both. One whose spot is not known has a `zone` (a dungeon) instead. A step with a
--- `faction` of its own is for that faction only.
local ProfessionStepLogic = {}
Tradewright.ProfessionStepLogic = ProfessionStepLogic

local function isFor(entry, faction)
	return not (entry.faction and faction) or entry.faction == faction
end

-- `{ [npcName] = { mapID, x, y } }`, new tables: callers add a zone to them.
local function placesFor(step, faction)
	local places = {}
	for _, npc in ipairs(step.npcs or {}) do
		if isFor(npc, faction) then
			places[npc.name] = { zone = npc.zone, mapID = npc.mapID, x = npc.x, y = npc.y }
		end
	end
	return places
end

-- A trainer met in game is sure to teach the rank at that price, so it wins over the shipped step.
local function addSeenTrainer(training, seen)
	training.name, training.skillRequired, training.cost = seen.name, seen.skillRequired, seen.cost
	for name, place in pairs(seen.trainers or {}) do
		training.trainers[name] = place
	end
end

--- How one rank is gained: the step's fields, with `trainers = { [npcName] = { mapID, x, y } }` the
--- NPCs to go to (also those who sell the book or give the quest). `seen` is the training offered
--- by trainers met in game (LevelingRouteLogic.NextRankTraining); it says nothing about a book or quest.
function ProfessionStepLogic.RankTraining(step, faction, seen)
	local training = {}
	for key, value in pairs(step or { kind = "trainer" }) do
		training[key] = value
	end
	training.trainers = placesFor(training, faction)
	if seen and training.kind == "trainer" then
		addSeenTrainer(training, seen)
	end
	return training
end

--- The ranks of a profession still to gain: `{ { cap, training } }`, lowest cap first.
--- `options = { faction, rankCap, seenTraining }`: ranks below `rankCap` are behind the player, and
--- `seenTraining(cap)` gives what trainers met in game offer, or nil. A cap no shipped step covers
--- is listed only when it is the current one and a trainer has been met.
function ProfessionStepLogic.RankSteps(steps, options)
	local rankCap, ranks, covered = options.rankCap or 0, {}, false
	for _, step in ipairs(steps or {}) do
		if step.cap >= rankCap and isFor(step, options.faction) then
			covered = covered or step.cap == rankCap
			ranks[#ranks + 1] = {
				cap = step.cap, training = ProfessionStepLogic.RankTraining(step, options.faction, options.seenTraining(step.cap)),
			}
		end
	end
	local seen = not covered and options.seenTraining(rankCap)
	if seen then
		ranks[#ranks + 1] = { cap = rankCap, training = ProfessionStepLogic.RankTraining(nil, options.faction, seen) }
	end
	table.sort(ranks, function(a, b) return a.cap < b.cap end)
	return ranks
end

return ProfessionStepLogic
