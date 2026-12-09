-- Run with: lua5.1 tests/test_profession_steps.lua (from Tradewright root)
-- The steps that lift a skill cap: which apply to the player, and that the shipped ones are whole.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."

local failed = 0
local function check(name, cond, detail)
	if cond then
		print("OK  " .. name)
	else
		failed = failed + 1
		print("FAIL " .. name .. (detail and (" — " .. tostring(detail)) or ""))
	end
end

local pe = {}
for _, file in ipairs({ "util/Tradewright_ProfessionStepLogic", "data/Tradewright_ProfessionStepData",
	"data/Tradewright_ProfessionStepDataRetail", "data/Tradewright_VendorRecipeData" }) do
	assert(loadfile(root .. "/src/" .. file .. ".lua"))("Tradewright", pe)
end

local COOKING, FIRST_AID = 185, 129
local function ranks(skillLineID, faction, rankCap, seen)
	return pe.ProfessionStepLogic.RankSteps(pe.PROFESSION_STEPS.forever[skillLineID],
		{ faction = faction, rankCap = rankCap, seenTraining = function(cap) return seen and seen[cap] end })
end

-- Cooking: a book sold by one vendor per faction, then a quest
do
	local horde = ranks(COOKING, "Horde", 150)
	check("Ranks behind the player are left out", #horde == 2 and horde[1].cap == 150 and horde[2].cap == 225)
	check("Horde is sent to Desolace for the book", horde[1].training.kind == "book" and horde[1].training.trainers.Wulan.mapID == 1443
		and horde[1].training.trainers.Shandrina == nil)
	local alliance = ranks(COOKING, "Alliance", 150)
	check("Alliance is sent to Ashenvale", alliance[1].training.trainers.Shandrina and not alliance[1].training.trainers.Wulan)
	check("The quest is for both", horde[2].training.questID == 6610 and alliance[2].training.trainers["Dirge Quikcleave"] ~= nil)
end

-- A quest of its own per faction
do
	local function questAt225(faction)
		local found = ranks(FIRST_AID, faction, 225)
		return #found == 1 and found[1].training.questID
	end
	check("Each faction has its own Triage", questAt225("Horde") == 6622 and questAt225("Alliance") == 6624)
end

-- Trainers met in game
do
	local met = { name = "Expert Leatherworking", skillRequired = 125, cost = 4500, trainers = { Nobody = { mapID = 1 } } }
	local training = ranks(165, "Horde", 150, { [150] = met })[1].training
	check("A trainer met in game sets the price and is added", training.cost == 4500 and training.trainers.Nobody and training.trainers.Una)
	local book = ranks(COOKING, "Horde", 150, { [150] = met })[1].training
	check("... but does not turn a book into training", book.kind == "book" and book.trainers.Nobody == nil)
	local uncharted = pe.ProfessionStepLogic.RankSteps(nil, { rankCap = 150, seenTraining = function() return met end })
	check("A profession with no shipped steps still knows the trainers met", #uncharted == 1 and uncharted[1].training.trainers.Nobody)
end

-- Shipped data
local function placeIsWhole(mapID, x, y)
	return type(mapID) == "number" and x and y and x > 0 and x < 1 and y > 0 and y < 1
end

for client, professions in pairs(pe.PROFESSION_STEPS) do
	for skillLineID, steps in pairs(professions) do
		for _, step in ipairs(steps) do
			local whole = step.name and step.cap and #step.npcs > 0
			for _, npc in ipairs(step.npcs) do
				whole = whole and npc.name and (npc.zone or placeIsWhole(npc.mapID, npc.x, npc.y))
			end
			if not whole then
				check("Shipped step is whole", false, client .. " " .. skillLineID .. " at " .. tostring(step.cap))
			end
		end
	end
end
for skillLineID in pairs(pe.PROFESSION_STEPS.forever) do
	for _, faction in ipairs({ "Horde", "Alliance" }) do
		local found = ranks(skillLineID, faction, 75)
		local complete = #found == 3
		for _, rank in ipairs(found) do
			complete = complete and next(rank.training.trainers) ~= nil
		end
		check("Forever " .. skillLineID .. ": somewhere to go at 75, 150 and 225 for " .. faction, complete)
	end
end
for _, npc in pairs(pe.VENDOR_DATA.npcs) do
	if not placeIsWhole(unpack(npc.places[1])) then
		check("Shipped vendor has a place", false, npc.name)
	end
end
for _, itemID in pairs(pe.VENDOR_DATA.recipeItemBySpell) do
	if not pe.VENDOR_DATA.sold[itemID] then
		check("Every shipped recipe has a vendor", false, itemID)
	end
end

if failed > 0 then
	os.exit(1)
end
