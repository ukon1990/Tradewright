local _, Tradewright = ...

--- Pure helpers for the profession leveling route: which recipe to craft over which skill range, about
--- how many times, and what it costs. No WoW API. Needs `SkillUpLogic` loaded first.
---
--- A candidate is one priced recipe:
--- `{ recipeID, name, bounds, learned, learnSkill, learnCost, materialCost, vendorGiveBack,
---    auctionGiveBack, disenchantGiveBack, disenchantBasis, skillUpsPerCraft, outputItemID, outputQuantity, reagents }`, costs in copper for
--- one craft. `auctionCraftLimit` is how many crafts the auction house can be counted on to take
--- (nil for no limit); crafts beyond it sell to a vendor. `bounds` comes from `SkillUpLogic.DifficultyBounds`. `learnSkill` and `learnCost` only
--- matter for a recipe not learned; `source` then says where it comes from once that is known:
--- "trainer" (with `trainers`), "vendor" (with `vendors`) or "drop" (with `dropSource`). `reagents = { { itemID, quantity, unitPrice } }` per craft.
---
--- A recipe that makes a material for another recipe (Heavy Leather from Medium Leather) gives skill
--- and saves buying that material later. Its output then counts for what the material would cost,
--- for as many as the route uses: see `materialDemand` and `creditReusedOutput`.
---
--- Each skill point is won on its own, so the cheapest route is the cheapest recipe at every point.
--- The one thing that spans points is the price of learning a recipe, handled by `dropCostlyLearns`.
local LevelingRouteLogic = {}
Tradewright.LevelingRouteLogic = LevelingRouteLogic

local SkillUpLogic = Tradewright.SkillUpLogic

-- Expected crafts are fractions; this keeps 6.0000001 from rounding up to 7.
local ROUNDING_SLACK = 1e-6

--- What one craft gives back, by the player's choice of `giveBackMode`: "vendor", "auction",
--- "disenchant" or "none". An item without an auction price, or one that cannot be disenchanted
--- (bags, ammo pouches, kits), counts for its vendor price in the "auction" and "disenchant" modes.
function LevelingRouteLogic.GiveBack(candidate, giveBackMode)
	if giveBackMode == "vendor" then
		return candidate.vendorGiveBack or 0
	elseif giveBackMode == "auction" then
		return candidate.auctionGiveBack or candidate.vendorGiveBack or 0
	elseif giveBackMode == "disenchant" then
		return candidate.disenchantGiveBack or candidate.vendorGiveBack or 0
	end
	return 0
end

-- Expected crafts for one skill point at `skill`, or nil when the recipe cannot give one there.
local function craftsPerPoint(candidate, skill)
	local chance = SkillUpLogic.SkillUpChance(candidate.bounds, skill)
	if chance <= 0 then
		return nil
	end
	return 1 / (chance * math.max(1, candidate.skillUpsPerCraft or 1))
end

local function usableAt(candidate, skill, excluded)
	if excluded[candidate] then
		return false
	end
	return candidate.learned or not candidate.learnSkill or skill >= candidate.learnSkill
end

--- Whether the player can count on having the recipe: it is known, or a trainer has been seen to
--- teach it or a vendor to sell it. Any other recipe may be a rare drop.
function LevelingRouteLogic.IsWithinReach(candidate)
	return candidate.learned == true or candidate.source == "trainer" or candidate.source == "vendor"
end

-- The route so far is kept as a tally: `{ crafts = { [candidate] = crafts picked }, demandLeft =
-- { [itemID] = quantity of a crafted material the route still has to buy } }` (see `materialDemand`;
-- nil while crafted materials are not counted).

-- What one craft of a recipe saves when its item is a material the route still has to buy: the price
-- of that material. 0 once the route has crafted all it uses.
local function reuseWorth(search, candidate, tally)
	local itemID = candidate.outputItemID
	local demand = itemID and tally.demandLeft and search.materialDemand[itemID]
	if not demand or (tally.demandLeft[itemID] or 0) <= 0 then
		return 0
	end
	return demand.unitPrice * (candidate.outputQuantity or 1)
end

-- How many of `crafts` more crafts of a recipe still sell at auction after `craftedBefore` of them.
local function auctionCrafts(candidate, craftedBefore, crafts)
	if not candidate.auctionCraftLimit then
		return crafts
	end
	return math.min(crafts, math.max(0, candidate.auctionCraftLimit - craftedBefore))
end

-- What the next craft of a recipe sells for: to a vendor once the auction house has taken all it
-- can be counted on to take.
local function soldWorth(search, candidate, tally)
	if search.giveBackMode == "auction" and auctionCrafts(candidate, tally.crafts[candidate] or 0, 1) < 1 then
		return candidate.vendorGiveBack or 0
	end
	return LevelingRouteLogic.GiveBack(candidate, search.giveBackMode)
end

-- What the point at `skill` costs with this candidate: `cost, crafts, netPerCraft`, or nil when it
-- cannot give that point. A craft that gives back more than its materials cost counts as free, not
-- as income: otherwise a nearly grey recipe would win for needing the most crafts, and nobody buys
-- that many at the listed price.
local function pointCost(search, candidate, skill, tally)
	local crafts = usableAt(candidate, skill, search.excluded) and craftsPerPoint(candidate, skill)
	if not crafts then
		return nil
	end
	local worth = math.max(soldWorth(search, candidate, tally), reuseWorth(search, candidate, tally))
	local netPerCraft = candidate.materialCost - worth
	return crafts * math.max(0, netPerCraft), crafts, netPerCraft
end

-- Cheapest point first; among equally cheap ones (free crafts) the fewest crafts, then the craft
-- that gives back most.
local function isCheaper(offer, cheapest)
	if not cheapest.cost or offer.cost ~= cheapest.cost then
		return not cheapest.cost or offer.cost < cheapest.cost
	elseif offer.crafts ~= cheapest.crafts then
		return offer.crafts < cheapest.crafts
	end
	return offer.netPerCraft < cheapest.netPerCraft
end

-- The candidate for the point at `skill`: `{ candidate, cost, crafts, netPerCraft }`, empty when no
-- recipe gives the point. The cheapest one; with `search.withinReachFirst`, the cheapest recipe
-- within reach, and another only when none of those can give the point.
local function cheapestAt(search, skill, tally)
	local withinReach, others = {}, {}
	for _, candidate in ipairs(search.candidates) do
		local cost, crafts, netPerCraft = pointCost(search, candidate, skill, tally)
		if cost then
			local preferred = not search.withinReachFirst or LevelingRouteLogic.IsWithinReach(candidate)
			local offer = { candidate = candidate, cost = cost, crafts = crafts, netPerCraft = netPerCraft }
			if preferred and isCheaper(offer, withinReach) then
				withinReach = offer
			elseif not preferred and isCheaper(offer, others) then
				others = offer
			end
		end
	end
	return withinReach.candidate and withinReach or others
end

local function copyOf(source)
	local copy = {}
	for key, value in pairs(source) do
		copy[key] = value
	end
	return copy
end

-- The tally after the picked crafts: a new one, since earlier picks keep the tally they saw.
local function tallyAfter(tally, picked)
	local candidate = picked.candidate
	local after = { crafts = copyOf(tally.crafts), demandLeft = tally.demandLeft }
	after.crafts[candidate] = (after.crafts[candidate] or 0) + picked.crafts
	local itemID = candidate.outputItemID
	if itemID and tally.demandLeft and tally.demandLeft[itemID] then
		after.demandLeft = copyOf(tally.demandLeft)
		after.demandLeft[itemID] = after.demandLeft[itemID] - picked.crafts * (candidate.outputQuantity or 1)
	end
	return after
end

-- One pick per skill point from `fromSkill` until no recipe can give the next point, or the
-- profession's highest skill is reached. Recipes often stay orange past that skill.
local function pickPerPoint(search, fromSkill)
	local picks = {}
	local skill, tally = fromSkill, { crafts = {}, demandLeft = search.materialDemand and {} or nil }
	for itemID, demand in pairs(search.materialDemand or {}) do
		tally.demandLeft[itemID] = demand.quantity
	end
	while not search.maxSkill or skill < search.maxSkill do
		local picked = cheapestAt(search, skill, tally)
		if not picked.candidate then
			break
		end
		picks[#picks + 1] = { skill = skill, candidate = picked.candidate, cost = picked.cost, tally = tally }
		tally = tallyAfter(tally, picked)
		skill = skill + 1
	end
	return picks
end

-- How much cheaper the route is with `candidate` than without it, over the points it won.
-- nil when a point has no other recipe: the route would end without it, so it stays.
local function savingFrom(search, picks, candidate)
	local saving = 0
	search.excluded[candidate] = true
	for _, pick in ipairs(picks) do
		if pick.candidate == candidate then
			local otherCost = cheapestAt(search, pick.skill, pick.tally).cost
			if not otherCost then
				saving = nil
				break
			end
			saving = saving + (otherCost - pick.cost)
		end
	end
	search.excluded[candidate] = nil
	return saving
end

-- A picked recipe whose price to learn is more than it saves, or nil.
local function costlyLearn(search, picks)
	local checked = {}
	for _, pick in ipairs(picks) do
		local candidate = pick.candidate
		if not checked[candidate] and not candidate.learned and (candidate.learnCost or 0) > 0 then
			checked[candidate] = true
			local saving = savingFrom(search, picks, candidate)
			if saving and saving < candidate.learnCost then
				return candidate
			end
		end
	end
	return nil
end

-- Picks again without each recipe that costs more to learn than it saves.
local function dropCostlyLearns(search, fromSkill)
	local picks = pickPerPoint(search, fromSkill)
	local costly = costlyLearn(search, picks)
	while costly do
		search.excluded[costly] = true
		picks = pickPerPoint(search, fromSkill)
		costly = costlyLearn(search, picks)
	end
	return picks
end

-- Adds what the crafts for one skill point use of each material in `crafted`.
local function addDemand(demand, pick, crafted)
	local crafts = craftsPerPoint(pick.candidate, pick.skill)
	for _, reagent in ipairs(pick.candidate.reagents or {}) do
		if crafted[reagent.itemID] then
			local entry = demand[reagent.itemID] or { quantity = 0 }
			entry.quantity = entry.quantity + crafts * (reagent.quantity or 1)
			entry.unitPrice = reagent.unitPrice or 0
			demand[reagent.itemID] = entry
		end
	end
end

-- What the route's recipes use of each material that one of the candidates can craft:
-- `{ [itemID] = { quantity, unitPrice } }`, nil when there is none. Crafting more of a material
-- than this saves nothing.
local function materialDemand(candidates, picks)
	local crafted = {}
	for _, candidate in ipairs(candidates) do
		if candidate.outputItemID then
			crafted[candidate.outputItemID] = true
		end
	end
	local demand = {}
	for _, pick in ipairs(picks) do
		addDemand(demand, pick, crafted)
	end
	return next(demand) and demand or nil
end

-- What a step still needs of each material: `{ [itemID] = { quantity, unitPrice } }`.
local function materialNeeds(step)
	local needs = {}
	for _, reagent in ipairs(step.candidate.reagents or {}) do
		needs[reagent.itemID] = { quantity = step.crafts * (reagent.quantity or 1), unitPrice = reagent.unitPrice or 0 }
	end
	return needs
end

-- Hands up to `available` of the producer's item to a later step that uses it. Returns the amount taken.
local function reuseInStep(producer, consumer, available)
	if consumer.kind ~= "craft" or available <= 0 then
		return 0
	end
	consumer.unmetMaterials = consumer.unmetMaterials or materialNeeds(consumer)
	local need = consumer.unmetMaterials[producer.candidate.outputItemID]
	if not need then
		return 0
	end
	local taken = math.min(available, need.quantity)
	need.quantity = need.quantity - taken
	producer.reusedQuantity = producer.reusedQuantity + taken
	producer.reuseValue = producer.reuseValue + taken * need.unitPrice
	return taken
end

-- The step's give-back with its reused items counted for what they save and the rest sold as usual.
local function settleReuse(producer)
	local perCraft = producer.candidate.outputQuantity or 1
	-- What the step's items sell for on average: past the auction limit some go to a vendor.
	local soldPerItem = producer.giveBack / (producer.crafts * perCraft)
	local leftOver = producer.crafts * perCraft - producer.reusedQuantity
	producer.giveBack = math.max(producer.giveBack, producer.reuseValue + leftOver * soldPerItem)
	producer.net = producer.materials - producer.giveBack
end

-- Items a step makes that later steps use as a material count for the price of that material.
-- Only later steps: what is crafted after it was needed saves nothing.
local function creditReusedOutput(steps)
	for index, producer in ipairs(steps) do
		if producer.kind == "craft" and producer.candidate.outputItemID then
			producer.reusedQuantity, producer.reuseValue = 0, 0
			local available = producer.crafts * (producer.candidate.outputQuantity or 1)
			for later = index + 1, #steps do
				available = available - reuseInStep(producer, steps[later], available)
			end
			if producer.reusedQuantity > 0 then
				settleReuse(producer)
			end
		end
	end
end

local function newCraftStep(pick)
	local candidate = pick.candidate
	return {
		kind = "craft", recipeID = candidate.recipeID, name = candidate.name, candidate = candidate,
		fromSkill = pick.skill, toSkill = pick.skill, expectedCrafts = 0,
		learned = candidate.learned == true, learnCost = (not candidate.learned) and candidate.learnCost or nil,
		estimated = candidate.bounds.estimated == true,
	}
end

-- Whole crafts and costs for a step whose points have all been added. `craftedBefore` is how many
-- crafts of its recipe earlier steps hold: sold at auction, crafts past the recipe's limit go to a vendor.
local function closeCraftStep(step, giveBackMode, craftedBefore)
	local candidate = step.candidate
	step.crafts = math.ceil(step.expectedCrafts - ROUNDING_SLACK)
	step.materials = step.crafts * candidate.materialCost
	step.giveBack = step.crafts * LevelingRouteLogic.GiveBack(candidate, giveBackMode)
	if giveBackMode == "auction" then
		step.auctionCrafts = auctionCrafts(candidate, craftedBefore, step.crafts)
		step.giveBack = step.auctionCrafts * LevelingRouteLogic.GiveBack(candidate, giveBackMode)
			+ (step.crafts - step.auctionCrafts) * (candidate.vendorGiveBack or 0)
	end
	step.net = step.materials - step.giveBack
end

local function closeCraftSteps(steps, giveBackMode)
	local crafted = {}
	for _, step in ipairs(steps) do
		if step.kind == "craft" then
			closeCraftStep(step, giveBackMode, crafted[step.candidate] or 0)
			crafted[step.candidate] = (crafted[step.candidate] or 0) + step.crafts
		end
	end
end

-- The caps the player has to train past: the current one, then those ahead that `request.rankSteps` knows.
local function rankCapSteps(request)
	local rankCap = request.rankCap
	local current = rankCap and { kind = "rankCap", skill = rankCap }
	local steps = { current }
	for _, rank in ipairs(request.rankSteps or {}) do
		if current and rank.cap == rankCap then
			current.training = rank.training
		elseif not rankCap or rank.cap > rankCap then
			steps[#steps + 1] = { kind = "rankCap", skill = rank.cap, training = rank.training }
		end
	end
	return steps
end

-- Moves the caps reached at `skill` from `waiting` to `steps`. Returns whether there were any.
local function addReachedCaps(steps, waiting, skill, maxSkill)
	local added = false
	while waiting[1] and waiting[1].skill <= skill and (not maxSkill or waiting[1].skill < maxSkill) do
		steps[#steps + 1] = table.remove(waiting, 1)
		added = true
	end
	return added
end

-- Consecutive points on one recipe become one step; a rank-cap step goes where the route reaches a cap.
local function stepsFromPicks(picks, request)
	local steps, current = {}, nil
	local waitingCaps = rankCapSteps(request)
	for _, pick in ipairs(picks) do
		local atRankCap = addReachedCaps(steps, waitingCaps, pick.skill, request.maxSkill)
		if atRankCap or not current or current.candidate ~= pick.candidate then
			current = newCraftStep(pick)
			steps[#steps + 1] = current
		end
		current.expectedCrafts = current.expectedCrafts + craftsPerPoint(pick.candidate, pick.skill)
		current.toSkill = pick.skill + 1
	end
	-- A route that ends at a cap still says how to get past it: the next rank can open more recipes.
	local endSkill = request.fromSkill + #picks
	if not request.maxSkill or endSkill < request.maxSkill then
		addReachedCaps(steps, waitingCaps, endSkill, request.maxSkill)
	end
	closeCraftSteps(steps, request.giveBackMode)
	creditReusedOutput(steps)
	return steps
end

-- Each recipe's price to learn counts once, however many steps use it. A rank costs what its training does.
local function routeTotals(steps)
	local totals, learnPaid = { materials = 0, giveBack = 0, learnCost = 0 }, {}
	for _, step in ipairs(steps) do
		if step.kind == "craft" then
			totals.materials = totals.materials + step.materials
			totals.giveBack = totals.giveBack + step.giveBack
			if step.learnCost and not learnPaid[step.candidate] then
				learnPaid[step.candidate] = true
				totals.learnCost = totals.learnCost + step.learnCost
			end
		elseif step.training then
			totals.learnCost = totals.learnCost + (step.training.cost or 0)
		end
	end
	totals.net = totals.materials - totals.giveBack + totals.learnCost
	return totals
end

-- Whether the player's choice of recipes lets the route use this one. "known" keeps only learned
-- recipes; "all" and "trainer" keep every recipe ("trainer" then ranks them, see `cheapestAt`).
local function inRecipeScope(candidate, recipeScope)
	return candidate.learned or recipeScope ~= "known"
end

-- Candidates the route may use, and how many of those were left out for want of a material price.
local function usableCandidates(request)
	local usable, skippedForPrice = {}, 0
	for _, candidate in ipairs(request.candidates or {}) do
		if inRecipeScope(candidate, request.recipeScope) then
			if candidate.materialCost then
				usable[#usable + 1] = candidate
			else
				skippedForPrice = skippedForPrice + 1
			end
		end
	end
	return usable, skippedForPrice
end

--- The cheapest route. `request = { fromSkill, rankCap, maxSkill, giveBackMode, recipeScope, candidates, rankSteps }`.
--- `rankSteps = { { cap, training } }`, lowest cap first, says how ranks are gained (see ProfessionStepLogic.RankSteps).
--- `rankCap` is where the current rank stops; `maxSkill` is the highest skill the profession can reach.
--- `recipeScope`: "all" (cheapest of every recipe, the default here), "trainer" (known recipes and
--- ones a trainer teaches first; others only for points none of those can give) or "known".
--- Returns `{ steps, totals = { materials, giveBack, learnCost, net }, fromSkill, toSkill, skippedForPrice }`.
--- A step is `{ kind = "craft", recipeID, name, fromSkill, toSkill, crafts, materials, giveBack, net,
--- learned, learnCost, estimated, candidate, reusedQuantity, reuseValue, auctionCrafts }` or `{ kind = "rankCap", skill, training }`.
--- `auctionCrafts` (give-back mode "auction" only) is how many of the step's crafts count as sold at auction.
--- `reusedQuantity` of the step's items are a material of later steps and count for `reuseValue`. `crafts` is an
--- expected count, since a yellow or green recipe does not give a point on every craft.
function LevelingRouteLogic.BuildRoute(request)
	local usable, skippedForPrice = usableCandidates(request)
	local search = {
		candidates = usable, giveBackMode = request.giveBackMode, maxSkill = request.maxSkill, excluded = {},
		withinReachFirst = request.recipeScope == "trainer",
	}
	local picks = dropCostlyLearns(search, request.fromSkill)
	local steps = stepsFromPicks(picks, request)
	local totals = routeTotals(steps)
	-- Picks again with crafted materials counted for what they save, up to what the first route uses
	-- of them. That lets a material recipe win a step it would lose on its vendor price alone. The
	-- recipes that use the material may move in the second route, so it is kept only when cheaper.
	search.materialDemand, search.excluded = materialDemand(usable, picks), {}
	if search.materialDemand then
		local reusePicks = dropCostlyLearns(search, request.fromSkill)
		local reuseSteps = stepsFromPicks(reusePicks, request)
		local reuseTotals = routeTotals(reuseSteps)
		if #reusePicks == #picks and reuseTotals.net < totals.net then
			picks, steps, totals = reusePicks, reuseSteps, reuseTotals
		end
	end
	return {
		steps = steps, totals = totals, skippedForPrice = skippedForPrice,
		fromSkill = request.fromSkill, toSkill = request.fromSkill + #picks,
	}
end

--- The craft-queue entry for a step: `{ recipeID, quantity }`. Only a step for a learned recipe has one.
function LevelingRouteLogic.QueueEntry(step)
	if not step or step.kind ~= "craft" or not step.learned or step.crafts < 1 then
		return nil
	end
	return { recipeID = step.recipeID, quantity = step.crafts }
end

--- Whole crafts of a step for its skill points below `toSkill` (all of them when the step ends there
--- or earlier). 0 for a rank-cap step or a step that starts at or above `toSkill`.
function LevelingRouteLogic.CraftsUpTo(step, toSkill)
	if step.kind ~= "craft" then
		return 0
	end
	local expected = 0
	for skill = step.fromSkill, math.min(step.toSkill, toSkill) - 1 do
		expected = expected + craftsPerPoint(step.candidate, skill)
	end
	return math.ceil(expected - ROUNDING_SLACK)
end

--- What to queue to follow the route up to `toSkill`: `{ { recipeID, quantity, step } }` in route
--- order, one entry per recipe (the craft queue holds one line per recipe) with `step` its first
--- step. Recipes not learned yet are included: their line waits until the recipe is learned.
function LevelingRouteLogic.QueueEntriesUpTo(steps, toSkill)
	local entries, byRecipe = {}, {}
	for _, step in ipairs(steps or {}) do
		local crafts = LevelingRouteLogic.CraftsUpTo(step, toSkill)
		if crafts > 0 then
			local entry = byRecipe[step.recipeID]
			if not entry then
				entry = { recipeID = step.recipeID, quantity = 0, step = step }
				byRecipe[step.recipeID] = entry
				entries[#entries + 1] = entry
			end
			entry.quantity = entry.quantity + crafts
		end
	end
	return entries
end

--- Crafts to add (positive) or remove (negative) so a queued count matches what the recipe's steps
--- still need. `steps` are the route's current steps; a recipe no longer in the route needs none.
function LevelingRouteLogic.QueueAdjustment(queuedQuantity, recipeID, steps)
	local needed = 0
	for _, step in ipairs(steps or {}) do
		if step.kind == "craft" and step.recipeID == recipeID then
			needed = needed + step.crafts
		end
	end
	return needed - (queuedQuantity or 0)
end

--- Fills in what a trainer has been seen to ask for a recipe not learned, and which trainers teach it.
--- `trainerRecipes = { [recipeName] = { skillRequired, cost, trainers } }`.
function LevelingRouteLogic.ApplyTrainerData(candidates, trainerRecipes)
	for _, candidate in ipairs(candidates or {}) do
		local seen = (not candidate.learned) and trainerRecipes and trainerRecipes[candidate.name]
		if seen then
			candidate.learnSkill, candidate.learnCost, candidate.source = seen.skillRequired, seen.cost, "trainer"
			candidate.trainers = seen.trainers
		end
	end
	return candidates
end

-- The cheapest price among `sellers = { [npcName] = { price } }`, or nil when none has one.
local function cheapestPrice(sellers)
	local cheapest
	for _, seller in pairs(sellers) do
		if seller.price and (not cheapest or seller.price < cheapest) then
			cheapest = seller.price
		end
	end
	return cheapest
end

-- A vendor is the surer source, so it wins over a drop.
local function setRecipeSource(candidate, found)
	if found.skillRequired then
		candidate.learnSkill, candidate.learnSkillKnown = found.skillRequired, true
	end
	if next(found.sellers or {}) then
		candidate.source, candidate.vendors, candidate.learnCost = "vendor", found.sellers, cheapestPrice(found.sellers)
	elseif found.drops and found.drops[1] then
		candidate.source, candidate.dropSource = "drop", found.drops[1]
	end
end

--- Fills in where the recipe item of a recipe comes from, for recipes not learned that no trainer
--- teaches. `sourceOf(candidate)` returns `{ sellers = { [npcName] = { price, … } }, drops = { … } }`
--- or nil (see SourceLogic.RecipeSource). A recipe a vendor sells gets `source = "vendor"`, the
--- cheapest price as `learnCost` and the sellers as `vendors`; one only seen in loot gets
--- `source = "drop"` and its likeliest source as `dropSource`. `skillRequired`,
--- when known, is the skill the recipe item asks for; without it `learnSkill` stays the estimate.
function LevelingRouteLogic.ApplyRecipeSources(candidates, sourceOf)
	for _, candidate in ipairs(candidates or {}) do
		local found = (not candidate.learned) and candidate.source ~= "trainer" and sourceOf(candidate)
		if found then
			setRecipeSource(candidate, found)
		end
	end
	return candidates
end

-- One trainer service as a stored entry.
local function trainerEntry(service, now)
	return { skillRequired = tonumber(service.skillRequired) or 0, cost = tonumber(service.cost) or 0, seenAt = now }
end

-- Services that are no scanned recipe, kept as rank training (Expert, Artisan) of the profession the
-- trainer's recipes belong to. Without recipes of exactly one profession there is no telling which
-- profession a service is for, and nothing is kept.
local function rankEntries(otherServices, professionsSeen, now)
	local skillLineKey = next(professionsSeen)
	if not skillLineKey or next(professionsSeen, skillLineKey) then
		return {}
	end
	local ranks = {}
	for _, service in ipairs(otherServices) do
		ranks[service.name] = trainerEntry(service, now)
	end
	return { [skillLineKey] = ranks }
end

--- What to remember from an open trainer window. `services = { { name, cost, skillRequired } }` as
--- the trainer lists them; `skillLineByRecipeName` says which profession each known recipe name
--- belongs to; `now` is when the window was read. Returns two tables of the same shape,
--- `{ [skillLineKey] = { [serviceName] = { skillRequired, cost, seenAt } } }`: the recipes, and the
--- other services of a profession trainer, which are its rank training. A window without scanned
--- recipes (a class trainer) gives nothing. Who was asked is kept by the sightings store.
function LevelingRouteLogic.TrainerEntries(services, skillLineByRecipeName, now)
	local recipes, otherServices, professionsSeen = {}, {}, {}
	for _, service in ipairs(services or {}) do
		local skillLineKey = service.name and skillLineByRecipeName[service.name]
		if skillLineKey then
			professionsSeen[skillLineKey] = true
			recipes[skillLineKey] = recipes[skillLineKey] or {}
			recipes[skillLineKey][service.name] = trainerEntry(service, now)
		elseif service.name then
			otherServices[#otherServices + 1] = service
		end
	end
	return recipes, rankEntries(otherServices, professionsSeen, now)
end

-- How far apart a profession's ranks are in skill: the caps are 75, 150, 225 and 300.
LevelingRouteLogic.RANK_STEP = 75

--- The training that lifts a rank cap of `rankCap`, out of the rank services seen at trainers
--- (`{ [serviceName] = { skillRequired, cost, trainers } }`): `{ name, skillRequired, cost, trainers }`
--- or nil. A rank is trained at a skill below the cap it lifts and above the cap before it, so that
--- is the service looked for; a lower rank's training, seen earlier, asks for less.
function LevelingRouteLogic.NextRankTraining(rankServices, rankCap)
	local best, bestName
	for name, service in pairs(rankServices or {}) do
		local skill = service.skillRequired or 0
		local liftsThisCap = skill <= rankCap and skill > rankCap - LevelingRouteLogic.RANK_STEP
		if liftsThisCap and (not best or skill > best.skillRequired) then
			best, bestName = service, name
		end
	end
	if not best then
		return nil
	end
	return { name = bestName, skillRequired = best.skillRequired, cost = best.cost, trainers = best.trainers }
end
