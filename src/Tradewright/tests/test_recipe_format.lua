-- Run with: lua5.1 tests/test_recipe_format.lua (from Tradewright root)
-- Saved profession recipes keep only what readers use. Covers the migration step on recipes as
-- 1.1.0 saved them (retail and WoW Forever, trimmed from real saved files), the compare the storage
-- report runs, the recipes accessor, the scan writing the same shape, and a new specialisation scan
-- reaching every recipe of that profession on that character only.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."
local addons = root .. "/.."

local failed = 0
local function check(name, cond, detail)
	if cond then
		print("OK  " .. name)
	else
		failed = failed + 1
		print("FAIL " .. name .. (detail and (" — " .. tostring(detail)) or ""))
	end
end

local INSCRIPTION = 13
_G.GetBuildInfo = function() return "12.0.7", "68453", "", 120007 end
_G.C_Timer = { After = function() end }
_G.CreateFrame = function() return {} end
_G.GetServerTime = function() return 1784017143 end
_G.Enum = {
	CraftingReagentType = { Basic = 1, Finishing = 2 },
	Profession = setmetatable({ Inscription = INSCRIPTION }, { __index = function() return 0 end }),
}

local pe = {}
for _, path in ipairs({
	"/Tradewright/src/core/Tradewright.lua", "/Tradewright/src/util/Tradewright_ForeverLogic.lua",
	"/Tradewright/src/util/Tradewright_CoreHelpers.lua", "/Tradewright/src/util/Tradewright_Util.lua",
	"/Tradewright/src/util/Tradewright_JsonCodec.lua",
	"/Tradewright/src/util/Tradewright_ItemInfo.lua", "/Tradewright/src/core/Tradewright_Data.lua",
	"/Tradewright/src/core/Tradewright_ProfessionScan.lua", "/Tradewright/src/core/Tradewright_ExportBuild.lua",
	"/Tradewright/src/util/Tradewright_SavedFormatLogic.lua", "/Tradewright_Professions/src/util/Tradewright_RecipeFormatLogic.lua",
	"/Tradewright_Professions/src/modules/Tradewright_SpecCatalog.lua",
}) do
	assert(loadfile(addons .. path))("Tradewright", pe)
end
local SFL, RFL = pe.SavedFormatLogic, pe.RecipeFormatLogic
pe.GetSetting = function(_, _, default) return default end

local function sameTable(a, b)
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for key, value in pairs(a) do
		if not sameTable(value, b[key]) then
			return false
		end
	end
	for key in pairs(b) do
		if a[key] == nil then
			return false
		end
	end
	return true
end

-- Whether any table under `root` holds one of `keys`.
local function holdsAnyKey(searched, keys)
	for key, value in pairs(searched) do
		if keys[key] ~= nil then
			return true
		end
		if type(value) == "table" and holdsAnyKey(value, keys) then
			return true
		end
	end
	return false
end

local function reagentItem(itemID, subType)
	return {
		bindType = 0, classID = 7, equipLoc = "INVTYPE_NON_EQUIP_IGNORE", expansionID = 11, icon = 960689, instantItemID = itemID,
		isCraftingReagent = true, itemID = itemID, itemLevel = 21, itemSubType = subType, itemType = "Tradeskill",
		link = "|cnIQ3:|Hitem:" .. itemID .. "::::::::82:266:::::::::|h[]|h|r", minLevel = 1, quality = 3, sellPrice = 95660,
		stackCount = 1000, subclassID = 16,
	}
end

local function rodItem()
	return {
		classID = 19, equipLoc = "INVTYPE_PROFESSION_TOOL", icon = 7457494, instantItemID = 245778, itemID = 245778,
		itemSubType = "Alchemy", itemType = "Profession", subclassID = 2,
	}
end

-- Retail: a crafted tool with ranked reagents, operation info, a specialisation breakdown and the
-- detailed output the "for export" setting saves.
local function mixingRod()
	return {
		recipeSpellID = 1230024, skillLineAbilityID = 52508, links = {},
		info = {
			alwaysUsesLowestQuality = false, canCreateMultiple = true, categoryID = 2416, craftable = true,
			hyperlink = "|cnIQ1:|Hitem:245778::::::::82:266::13:1:3524::::::|h[]|h|r", icon = 7457494, isSalvageRecipe = false,
			learned = true, maxQuality = 5, maxTrivialLevel = 100, name = "Sin'dorei Alchemist's Mixing Rod", numSkillUps = 1,
			qualityIDs = { 4, 5, 6, 7, 8 }, recipeID = 1230024, relativeDifficulty = 3, skillLineAbilityID = 52508, sourceType = 0,
			supportsQualities = true,
		},
		schematic = {
			hasCraftingOperationInfo = true, icon = 0, name = "Sin'dorei Alchemist's Mixing Rod", outputItemID = 245778,
			quantityMax = 1, quantityMin = 1, recipeID = 1230024, recipeType = 1,
			reagentSlotSchematics = { { dataSlotIndex = 1, dataSlotType = 2, quantityRequired = 6, reagentType = 1,
				reagents = { { itemID = 245764 }, { itemID = 245765 } }, required = true, slotIndex = 1 } },
		},
		outputs = {
			item = rodItem(), itemID = 245778, quantityMax = 1, quantityMin = 1, recipeType = 1,
			qualityVariants = { { item = rodItem(), itemID = 245778, qualityIndex = 1 } },
			raw = { hyperlink = "|cnIQ1:|Hitem:245778::::::::82:266::13:1:3524:2:40:2871:38:5:::::|h[]|h|r", icon = 7457494, itemID = 245778 },
		},
		crafting = {
			base = { baseDifficulty = 590, baseSkill = 100, bonusSkill = 78, quality = 2.3389830589294429, upperSkillTreshold = 295 },
			baseDifficulty = 590, baseSkill = 100, bonusSkill = 78, bonusSkillFromCatalog = 60, specSkillFromCatalog = 60,
			bonusStats = { { bonusStatName = "Resourcefulness", bonusStatValue = 61, ratingPct = 6.7777776718139648 } },
			concentrationCost = 279, guaranteedCraftingQualityID = 5, qualityThresholds = {}, requiredReagentSkillDelta = 236,
			maxQualityRequiredReagents = { { dataSlotIndex = 1, quantity = 6, reagent = { itemID = 245765 } } },
			withMaxQualityRequiredReagents = { baseSkill = 100, bonusSkill = 314, guaranteedCraftingQualityID = 6 },
		},
		slots = {
			{
				dataSlotIndex = 1, hiddenInCraftingForm = false, quantityRequired = 6, reagentType = 1, required = true, slotIndex = 1,
				slotInfo = { mcrSlotID = 462, requiredSkillRank = 0, slotText = "Codified Azeroot" },
				reagents = {
					{ item = reagentItem(245764, "Inscription"), itemID = 245764, quality = 1, reagentIndex = 1 },
					{ item = reagentItem(245765, "Inscription"), itemID = 245765, quality = 2, reagentIndex = 2 },
				},
			},
			{
				dataSlotIndex = 3, hiddenInCraftingForm = false, quantityRequired = 1, reagentType = 0, required = false, slotIndex = 3,
				slotInfo = { mcrSlotID = 395, requiredSkillRank = 0, slotText = "Customize Crafting Stat" },
				reagents = { { item = reagentItem(245820, "Other"), itemID = 245820, quality = 1, reagentIndex = 1 } },
			},
		},
		specBreakdown = {
			catalogMatched = true, expansionID = 11, profession = INSCRIPTION, recipeID = 52508, recipeSpellID = 1230024,
			tierSkillLineID = 2913, totals = { skill = 60, multicraft = 40, resourcefulness = 40, ingenuity = 65 },
			nodes = { { maxRank = 30, nodeID = 106185, rank = 10, stats = { skill = 15 },
				perks = { { active = true, perkID = 106134, unlockRank = 0, stats = { skill = 5 } } } } },
		},
	}
end

-- Retail: a salvage recipe (its slot holds every item the game accepts) and one paid in currencies.
local function milling()
	return {
		recipeSpellID = 1236005, skillLineAbilityID = 56870, links = {},
		info = { abilityVerb = "Mill", categoryID = 2406, icon = 7466720, isSalvageRecipe = true, learned = true, name = "Midnight Milling",
			recipeID = 1236005, relativeDifficulty = 3, skillLineAbilityID = 56870, sourceType = 0 },
		schematic = { name = "Midnight Milling", quantityMax = 10, quantityMin = 10, recipeID = 1236005, recipeType = 3, reagentSlotSchematics = {} },
		outputs = { quantityMax = 10, quantityMin = 10, recipeType = 3, qualityVariants = {}, raw = { icon = 7466720 } },
		slots = { {
			dataSlotIndex = 1, optional = false, quantityRequired = 10, reagentType = 1, required = true, salvage = true, slotIndex = 1,
			reagents = {
				{ itemID = 236761, quantity = 10, reagentIndex = 1 }, { itemID = 236767, quantity = 10, reagentIndex = 2 },
				{ itemID = 236770, quantity = 10, reagentIndex = 3 },
			},
		} },
	}
end

local function dominion()
	return {
		recipeSpellID = 1230055, skillLineAbilityID = 52555, links = {},
		info = { categoryID = 2412, icon = 7479281, learned = false, name = "Darkmoon Dominion: Rot", recipeID = 1230055,
			relativeDifficulty = 3, skillLineAbilityID = 52555, sourceType = 0 },
		outputs = { itemID = 247765, quantityMax = 1, quantityMin = 1, recipeType = 1, qualityVariants = { { itemID = 247765, qualityIndex = 1 } } },
		slots = { {
			dataSlotIndex = 4, hiddenInCraftingForm = false, quantityRequired = 80, reagentType = 0, required = false, slotIndex = 8,
			reagents = {
				{ currency = { currencyID = 3345, description = "Used to upgrade Hero equipment.", iconFileID = 7639521 }, currencyID = 3345, reagentIndex = 1 },
			},
		} },
	}
end

-- WoW Forever: the classic profession window, no operation info and no specialisation.
local function heavyLinenBandage()
	return {
		recipeSpellID = 3276, skillLineAbilityID = 1839, links = {},
		info = {
			alwaysUsesLowestQuality = true, categoryID = 2530, hyperlink = "|cnIQ1:|Hitem:2581::::::::34:1488:::1:3524::::::|h[Heavy Linen Bandage]|h|r",
			icon = 133688, isSalvageRecipe = false, learned = true, maxTrivialLevel = 100, name = "Heavy Linen Bandage", numSkillUps = 1,
			recipeID = 3276, relativeDifficulty = 3, skillLineAbilityID = 1839, supportsQualities = false,
		},
		schematic = { hasCraftingOperationInfo = false, name = "Heavy Linen Bandage", outputItemID = 2581, quantityMax = 1, quantityMin = 1,
			recipeID = 3276, recipeType = 1, reagentSlotSchematics = { { quantityRequired = 2, reagentType = 1, reagents = { { itemID = 2589 } } } } },
		outputs = {
			item = { classID = 0, icon = 133688, itemID = 2581, itemType = "Consumable", name = "Heavy Linen Bandage", sellPrice = 20 },
			itemID = 2581, quantityMax = 1, quantityMin = 1, recipeType = 1,
			qualityVariants = { { item = { classID = 0, icon = 133688, itemID = 2581 }, itemID = 2581, qualityIndex = 1 } },
		},
		slots = { {
			dataSlotIndex = 1, hiddenInCraftingForm = false, quantityRequired = 2, reagentType = 1, required = true, slotIndex = 1,
			reagents = { { item = { classID = 7, icon = 132889, itemID = 2589, itemSubType = "Cloth", itemType = "Trade Goods" }, itemID = 2589,
				reagentIndex = 1 } },
		} },
	}
end

-- A professions file as 1.1.0 saved it: no format version yet.
local function savedBy110()
	return {
		addonVersion = "1.1.0",
		characters = {
			["Bløder-Draenor"] = { professions = { ["773"] = {
				skillLineID = 773, professionName = "Inscription", recipeCount = 3, specNodeRanksByTier = { ["2913"] = { ["106185"] = 10 } },
				recipes = { ["52508"] = mixingRod(), ["56870"] = milling(), ["52555"] = dominion() },
			} } },
			["Barnicle-Stinson"] = { professions = { ["129"] = {
				skillLineID = 129, professionName = "First Aid", recipeCount = 1, recipes = { ["1839"] = heavyLinenBandage() },
			} } },
		},
		aggregate = { recipes = { ["52508"] = { products = { 245778 } } } },
	}
end

local function recipesOf(saved, characterKey, skillLineKey)
	return saved.characters[characterKey].professions[skillLineKey].recipes
end

-- The migration step on 1.1.0 data
do
	local saved = savedBy110()
	local result = SFL.Migrate(saved, SFL.STEPS.TradewrightProfessionsDB, pe)
	check("Step: a 1.1.0 file goes through the recipe step", #result.ran == 1 and not result.failed and saved.formatVersion == 1,
		result.err)
	local differences = RFL.CompareForReaders(savedBy110(), saved)
	check("Step: every field readers use is the same for every character and recipe", #differences == 0,
		differences[1] and (differences[1].recipeKey .. " " .. differences[1].path))

	local rod = recipesOf(saved, "Bløder-Draenor", "773")["52508"]
	check("Step: no item details in reagents and outputs", not holdsAnyKey(saved.characters, { item = true, currency = true }))
	check("Step: no specialisation copy and no empty links in a recipe", rod.specBreakdown == nil and rod.links == nil
		and rod.crafting.specSkillFromCatalog == nil)
	check("Step: what only the game's own windows read is gone", rod.info.hyperlink == nil and rod.info.qualityIDs == nil
		and rod.crafting.base == nil and rod.crafting.withMaxQualityRequiredReagents == nil and rod.schematic.reagentSlotSchematics == nil
		and rod.slots[1].dataSlotIndex == nil and rod.slots[1].slotInfo.mcrSlotID == nil)
	check("Step: crafting skill and rank facts kept", rod.crafting.baseSkill == 100 and rod.crafting.bonusSkill == 78
		and rod.crafting.baseDifficulty == 590 and rod.crafting.requiredReagentSkillDelta == 236 and rod.crafting.concentrationCost == 279
		and rod.crafting.guaranteedCraftingQualityID == 5 and type(rod.crafting.qualityThresholds) == "table")
	check("Step: reagents keep item, rank and slot facts", rod.slots[1].reagents[2].itemID == 245765 and rod.slots[1].reagents[2].quality == 2
		and rod.slots[1].quantityRequired == 6 and rod.slots[1].slotInfo.slotText == "Codified Azeroot" and rod.slots[2].required == false)
	check("Step: the detailed output asked for (for export) is kept", rod.outputs.raw and rod.outputs.raw.itemID == 245778)
	check("Step: outputs keep item and rank", rod.outputs.itemID == 245778 and rod.outputs.qualityVariants[1].qualityIndex == 1
		and rod.outputs.quantityMin == 1)

	local mill = recipesOf(saved, "Bløder-Draenor", "773")["56870"]
	check("Step: a salvage slot keeps every item it takes", mill.slots[1].salvage == true and #mill.slots[1].reagents == 3
		and mill.slots[1].reagents[3].itemID == 236770 and mill.slots[1].reagents[3].quantity == nil and mill.schematic.quantityMax == 10)
	local currencyReagent = recipesOf(saved, "Bløder-Draenor", "773")["52555"].slots[1].reagents[1]
	check("Step: a currency reagent still says which currency", currencyReagent.currencyID == 3345 and currencyReagent.itemID == nil)
	local bandage = recipesOf(saved, "Barnicle-Stinson", "129")["1839"]
	check("Step: a WoW Forever recipe keeps its reagent and output", bandage.slots[1].reagents[1].itemID == 2589
		and bandage.slots[1].quantityRequired == 2 and bandage.outputs.itemID == 2581 and bandage.info.maxTrivialLevel == 100
		and bandage.crafting == nil)
	check("Step: profession fields and the aggregate stay as they were",
		saved.characters["Bløder-Draenor"].professions["773"].specNodeRanksByTier["2913"]["106185"] == 10
		and saved.aggregate.recipes["52508"].products[1] == 245778)

	local before = savedBy110()
	local exportBefore = pe:BuildCompactRecipeRecord("52508", recipesOf(before, "Bløder-Draenor", "773")["52508"])
	check("Readers: the compact export of a recipe is the same", sameTable(exportBefore, pe:BuildCompactRecipeRecord("52508", rod)))
	check("Readers: recipe ids are the same", pe:GetRecipeSpellID(rod) == 1230024 and pe:GetRecipeExportID(rod) == 52508
		and pe:GetRecipeStorageKey(bandage) == "1839")

	local once = savedBy110()
	SFL.Migrate(once, SFL.STEPS.TradewrightProfessionsDB, pe)
	local twice = savedBy110()
	SFL.Migrate(twice, SFL.STEPS.TradewrightProfessionsDB, pe)
	RFL.STEPS[1](twice)
	check("Step: running the step again changes nothing", sameTable(once, twice))
end

-- The compare the storage report runs finds what a step would lose
do
	local before, after = savedBy110(), savedBy110()
	SFL.Migrate(after, SFL.STEPS.TradewrightProfessionsDB, pe)
	recipesOf(after, "Bløder-Draenor", "773")["52508"].slots[1].reagents[2].quality = 3
	recipesOf(after, "Barnicle-Stinson", "129")["1839"] = nil
	local differences = RFL.CompareForReaders(before, after)
	local byPath = {}
	for _, difference in ipairs(differences) do
		byPath[difference.characterKey .. "|" .. difference.recipeKey .. "|" .. difference.path] = difference
	end
	local quality = byPath["Bløder-Draenor|52508|slots[1].reagents[2].quality"]
	check("Compare: a changed reagent rank is found", quality and quality.before == 2 and quality.after == 3 and quality.skillLineKey == "773")
	check("Compare: a recipe gone after the step is found", byPath["Barnicle-Stinson|1839|"] ~= nil)
	check("Compare: nothing else differs", #differences == 2, #differences)
end

-- Names early versions saved recipe tables under
do
	local old = { characters = { Me = { professions = { ["171"] = { recipes = { ["1"] = {
		recipeSpellID = 7, recipeInfo = { name = "Elixir", learned = true, hyperlink = "x" },
		reagentSlots = { { quantityRequired = 2, reagents = { { itemID = 9, item = { icon = 1 } } } } },
	} } } } } } }
	local migrated = { characters = { Me = { professions = { ["171"] = { recipes = { ["1"] = RFL.SavedRecipe(
		recipesOf(old, "Me", "171")["1"]) } } } } } }
	local recipe = recipesOf(migrated, "Me", "171")["1"]
	check("Former names: read and saved under the current names", recipe.info.name == "Elixir" and recipe.slots[1].reagents[1].itemID == 9
		and recipe.recipeInfo == nil and recipe.info.hyperlink == nil)
	check("Former names: readers see the same", #RFL.CompareForReaders(old, migrated) == 0)
end

-- The recipes accessor
do
	local professionData = savedBy110().characters["Bløder-Draenor"].professions["773"]
	check("Accessor: a profession's saved recipes", pe:GetProfessionRecipes(professionData) == professionData.recipes)
	check("Accessor: none for a missing profession or one without recipes",
		next(pe:GetProfessionRecipes(nil)) == nil and next(pe:GetProfessionRecipes({ skillLineID = 773 })) == nil)
	local key, found = pe:FindStoredRecipe(professionData, 1236005)
	check("Accessor: a recipe is found by its crafting spell", key == "56870" and found == professionData.recipes["56870"])
	check("Accessor: nothing found in a missing profession", pe:FindStoredRecipe(nil, 1236005) == nil)
end

-- The scan, from a fake profession window: the recipe is saved in the new shape, and a new scan of the
-- specialisation reaches every recipe of the profession on that character only.
local game = { bonusSkill = 60 }
local windowRecipes = {
	[1230024] = { recipeID = 1230024, skillLineAbilityID = 52508, name = "Sin'dorei Alchemist's Mixing Rod", learned = true,
		categoryID = 2416, icon = 7457494, hyperlink = "|cnIQ1:|Hitem:245778|h[]|h|r", maxTrivialLevel = 100, relativeDifficulty = 3 },
	[1230025] = { recipeID = 1230025, skillLineAbilityID = 52509, name = "Sin'dorei Quill", learned = true, categoryID = 2416, icon = 1 },
}
_G.C_TradeSkillUI = {
	GetRecipeInfo = function(spellID) return windowRecipes[spellID] end,
	GetRecipeSchematic = function(spellID)
		return { recipeID = spellID, outputItemID = spellID + 1, quantityMin = 1, quantityMax = 1, recipeType = 1, reagentSlotSchematics = {
			{ slotIndex = 1, dataSlotIndex = 1, reagentType = 1, quantityRequired = 6, required = true,
				slotInfo = { slotText = "Codified Azeroot", mcrSlotID = 462 }, reagents = { { itemID = 245764 }, { itemID = 245765 } } },
		} }
	end,
	GetItemReagentQualityByItemInfo = function(itemID) return itemID - 245763 end,
	GetCraftingOperationInfo = function()
		return { baseSkill = 100, bonusSkill = game.bonusSkill, baseDifficulty = 590, concentrationCost = 279, guaranteedCraftingQualityID = 5,
			bonusStats = { { bonusStatName = "Ingenuity", bonusStatValue = 97 } } }
	end,
	GetRecipeQualityItemIDs = function() return {} end,
}
_G.C_Item = {
	GetItemInfo = function(itemID) return "Item " .. itemID, "|Hitem:" .. itemID .. "|h", 1 end,
	GetItemInfoInstant = function(itemID) return itemID, "Tradeskill", "Inscription", "INVTYPE_NON_EQUIP_IGNORE", 960689, 7, 16 end,
}
_G.C_ProfSpecs = { GetUnlockRankForPerk = function(perkID) return perkID == 106133 and 15 or 0 end }
pe:RegisterSpecCatalog(11, INSCRIPTION, {
	recipeMapping = { [1230024] = { 106134, 106133 }, [1230025] = { 106134 } },
	nodeData = {
		[106185] = { maxRank = 30, stats = { skill = 1 } },
		[106134] = { nodeID = 106185, maxRank = 1, stats = { skill = 5 } },
		[106133] = { nodeID = 106185, maxRank = 1, stats = { skill = 5 } },
	},
})

local function specializationTree(activeRank)
	return { skillLineID = 2913, configID = 9, tabs = { { paths = { { nodeID = 106185, nodeInfo = { maxRanks = 30, activeRank = activeRank } } } } } }
end

-- What a scan of the open profession saves: its recipes, then its specialisation at `activeRank`.
local function scanInscription(professionData, activeRank)
	pe:BeginProfessionCollectCaches()
	pe:CollectRecipesIntoProfessionData(professionData, { 1230024, 1230025 })
	pe:EndProfessionCollectCaches()
	local tree = specializationTree(activeRank)
	pe:ApplySpecializationResultToProfessionData(professionData, { primary = tree, bySkillLineID = { ["2913"] = tree }, primarySkillLineID = 2913 })
	pe:FinalizeProfessionDataCollect(professionData, { skillLineID = 773 })
end

local function eachRecipe(professionData, test)
	local count = 0
	for recipeKey, recipeData in pairs(pe:GetProfessionRecipes(professionData)) do
		if not test(recipeKey, recipeData) then
			return false
		end
		count = count + 1
	end
	return count == 2
end

do
	local mine, alt = { skillLineID = 773 }, { skillLineID = 773 }
	scanInscription(mine, 11)
	scanInscription(alt, 11)
	local rod = mine.recipes["52508"]
	check("Scan: saves the recipe in the new shape", rod and not holdsAnyKey(rod, { item = true, links = true, specBreakdown = true, base = true })
		and rod.info.hyperlink == nil and sameTable(RFL.SavedRecipe(rod), rod))
	check("Scan: saves what readers use", rod.slots[1].reagents[2].quality == 2 and rod.slots[1].slotInfo.slotText == "Codified Azeroot"
		and rod.outputs.itemID == 1230025 and rod.crafting.bonusSkill == 60 and rod.info.maxTrivialLevel == 100)
	check("Scan: the specialisation is saved once, for the profession", mine.specNodeRanksByTier["2913"]["106185"] == 10)
	check("Scan: each recipe's share of it is worked out when read",
		pe:GetRecipeSpecBreakdown(mine, "52508", rod).totals.skill == 15 and pe:GetRecipeSpecBreakdown(mine, "52509", mine.recipes["52509"]).totals.skill == 15)

	game.bonusSkill = 80
	scanInscription(mine, 21)
	check("Rescan: every recipe of the profession has the new crafting skill", eachRecipe(mine, function(_, recipeData)
		return recipeData.crafting.bonusSkill == 80
	end))
	check("Rescan: every recipe of the profession has the new specialisation share", eachRecipe(mine, function(recipeKey, recipeData)
		local breakdown = pe:GetRecipeSpecBreakdown(mine, recipeKey, recipeData)
		return breakdown.totals.skill == (recipeKey == "52508" and 30 or 25)
	end))
	check("Rescan: another character's recipes keep their own", eachRecipe(alt, function(recipeKey, recipeData)
		return recipeData.crafting.bonusSkill == 60 and pe:GetRecipeSpecBreakdown(alt, recipeKey, recipeData).totals.skill == 15
	end))
end

if failed > 0 then
	print(string.format("%d check(s) failed", failed))
	os.exit(1)
end
print("All recipe format checks passed")
