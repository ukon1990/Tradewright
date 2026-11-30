local _, Tradewright = ...

--- The shape profession recipes are saved in, and the steps that bring a saved professions file
--- (`TradewrightProfessionsDB`) up to it. No WoW API: the scan, the migration step and the storage
--- report tool use the same rules.
---
--- A saved recipe keeps only the fields the addon reads (RECIPE_LAYOUT). Item details (type, icon,
--- equip slot, …) are not copied into recipes: the game gives them at once through
--- `ResolveItemDescriptor`. Specialisation is saved once per profession (`specializationTrees`,
--- `specNodeRanksByTier`); what it adds to a recipe is worked out when read (`GetRecipeSpecBreakdown`).
local RecipeFormatLogic = {}
Tradewright.RecipeFormatLogic = RecipeFormatLogic

-- Per saved table: `fields` readers read (a field holding a table, such as `qualityThresholds`, is
-- kept whole), `tables` and `lists` of tables laid out as given, and `formerNames` that early
-- versions saved a table under. Keep in step with "Fields the readers use" in the issue on smaller
-- profession recipes (docs/specifications).
local REAGENT = { fields = { "itemID", "currencyID", "quality", "reagentIndex" } }

local SLOT = {
	fields = { "slotIndex", "quantityRequired", "reagentType", "required", "optional", "salvage" },
	tables = { slotInfo = { fields = { "slotText", "label", "name" } } },
	lists = { reagents = REAGENT },
}

local OUTPUTS = {
	-- `raw` is there only when the player asks for detailed recipe results (for export).
	fields = { "itemID", "outputItemID", "quantityMin", "quantityMax", "recipeType", "raw" },
	lists = { qualityVariants = { fields = { "itemID", "qualityIndex" } } },
}

local INFO = {
	fields = {
		"recipeID", "skillLineAbilityID", "name", "icon", "categoryID", "recipeCategoryID", "categoryName",
		"recipeCategoryName", "category", "learned", "relativeDifficulty", "maxTrivialLevel", "numSkillUps",
		"nextRecipeID", "sourceType", "recipeSource", "isSalvageRecipe",
	},
}

local CRAFTING = {
	fields = {
		"baseSkill", "bonusSkill", "baseDifficulty", "guaranteedCraftingQualityID", "qualityThresholds",
		"requiredReagentSkillDelta", "concentrationCost",
	},
}

local RECIPE_LAYOUT = {
	fields = { "recipeSpellID", "skillLineAbilityID", "learned", "relativeDifficulty" },
	tables = { info = INFO, schematic = { fields = { "maxQuality", "quantityMax" } }, outputs = OUTPUTS, crafting = CRAFTING },
	lists = { slots = SLOT },
	formerNames = { info = "recipeInfo", slots = "reagentSlots" },
}

-- The table `name` of `source`, under its current name or the one early versions used.
local function tableOf(source, layout, name)
	local value = source[name]
	if value == nil and layout.formerNames then
		value = source[layout.formerNames[name]]
	end
	return type(value) == "table" and value or nil
end

local function copyValue(value)
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, inner in pairs(value) do
		copy[key] = inner
	end
	return copy
end

local slimTable

local function slimList(list, layout)
	local slim = {}
	for _, entry in ipairs(list) do
		if type(entry) == "table" then
			slim[#slim + 1] = slimTable(entry, layout)
		end
	end
	return slim
end

-- A new table with only the fields of `layout`; nested tables are new tables as well.
slimTable = function(source, layout)
	local slim = {}
	for _, name in ipairs(layout.fields) do
		slim[name] = copyValue(source[name])
	end
	for name, inner in pairs(layout.tables or {}) do
		local value = tableOf(source, layout, name)
		slim[name] = value and slimTable(value, inner)
	end
	for name, inner in pairs(layout.lists or {}) do
		local value = tableOf(source, layout, name)
		slim[name] = value and slimList(value, inner)
	end
	return slim
end

--- A recipe as it is saved: only the fields readers use, in new tables. Also takes a recipe already
--- saved this way, which it gives back unchanged.
function RecipeFormatLogic.SavedRecipe(recipeData)
	return slimTable(recipeData, RECIPE_LAYOUT)
end

-- `parent[key]` when both are tables, else nil: a saved file may hold anything.
local function tableField(parent, key)
	local value = type(parent) == "table" and parent[key]
	return type(value) == "table" and value or nil
end

-- Calls `visit(professionData, characterKey, skillLineKey)` for every saved profession that has recipes.
local function eachProfessionWithRecipes(saved, visit)
	for characterKey, characterData in pairs(tableField(saved, "characters") or {}) do
		for skillLineKey, professionData in pairs(tableField(characterData, "professions") or {}) do
			if tableField(professionData, "recipes") then
				visit(professionData, characterKey, skillLineKey)
			end
		end
	end
end

-- Every saved recipe keeps only what readers use: no item details in each reagent and output, no
-- copy of the character's specialisation in each recipe.
local function slimSavedRecipes(saved)
	eachProfessionWithRecipes(saved, function(professionData)
		-- Replacing the value of a key during `pairs` is allowed; only new keys are not.
		for recipeKey, recipeData in pairs(professionData.recipes) do
			if type(recipeData) == "table" then
				professionData.recipes[recipeKey] = RecipeFormatLogic.SavedRecipe(recipeData)
			end
		end
	end)
end

RecipeFormatLogic.STEPS = { slimSavedRecipes }
Tradewright.SavedFormatLogic.STEPS.TradewrightProfessionsDB = RecipeFormatLogic.STEPS

local function sameValue(before, after)
	if type(before) ~= "table" or type(after) ~= "table" then
		return before == after
	end
	for key, value in pairs(before) do
		if after[key] ~= value then
			return false
		end
	end
	for key in pairs(after) do
		if before[key] == nil then
			return false
		end
	end
	return true
end

local compareTables

-- `report(path, before, after)` gets each difference; `path` names the field, as "slots[2].reagents[1].quality".
local function compareLists(before, after, layout, path, report)
	if #before ~= #after then
		report(path .. "#", #before, #after)
	end
	for index = 1, math.max(#before, #after) do
		local entryPath = string.format("%s[%d]", path, index)
		if type(before[index]) == "table" and type(after[index]) == "table" then
			compareTables(before[index], after[index], layout, entryPath .. ".", report)
		end
	end
end

-- Whether both sides have the table at `path`; a table only one side has is a difference.
local function bothHave(before, after, path, report)
	if (before == nil) ~= (after == nil) then
		report(path, before and "table", after and "table")
	end
	return before ~= nil and after ~= nil
end

compareTables = function(before, after, layout, path, report)
	for _, name in ipairs(layout.fields) do
		if not sameValue(before[name], after[name]) then
			report(path .. name, before[name], after[name])
		end
	end
	for name, inner in pairs(layout.tables or {}) do
		local beforeTable, afterTable = tableOf(before, layout, name), tableOf(after, layout, name)
		if bothHave(beforeTable, afterTable, path .. name, report) then
			compareTables(beforeTable, afterTable, inner, path .. name .. ".", report)
		end
	end
	for name, inner in pairs(layout.lists or {}) do
		local beforeList, afterList = tableOf(before, layout, name), tableOf(after, layout, name)
		if bothHave(beforeList, afterList, path .. name, report) then
			compareLists(beforeList, afterList, inner, path .. name, report)
		end
	end
end

local function recipesOf(saved, characterKey, skillLineKey)
	local professions = tableField(tableField(tableField(saved, "characters"), characterKey), "professions")
	return tableField(tableField(professions, skillLineKey), "recipes") or {}
end

-- Compares the recipes of one profession; `report(recipeKey, path, before, after)`.
local function compareProfessionRecipes(beforeRecipes, afterRecipes, report)
	for recipeKey, beforeRecipe in pairs(beforeRecipes) do
		local afterRecipe = afterRecipes[recipeKey]
		if type(afterRecipe) ~= "table" then
			report(recipeKey, "", "recipe", nil)
		elseif type(beforeRecipe) == "table" then
			compareTables(beforeRecipe, afterRecipe, RECIPE_LAYOUT, "", function(path, beforeValue, afterValue)
				report(recipeKey, path, beforeValue, afterValue)
			end)
		end
	end
	for recipeKey in pairs(afterRecipes) do
		if beforeRecipes[recipeKey] == nil then
			report(recipeKey, "", nil, "recipe")
		end
	end
end

--- The differences, per character and recipe, in the fields readers use between two saved
--- professions files (`TradewrightProfessionsDB` tables): a recipe gone or added, or a field whose
--- value changed. Each is `{ characterKey, skillLineKey, recipeKey, path, before, after }`, `path`
--- naming the field ("" for the whole recipe, "slots[2].reagents[1].quality"); an empty list means
--- every reader sees the same. Professions only `after` has are not compared. `before` must not
--- share tables with `after` (load the file twice, or copy it before the step).
function RecipeFormatLogic.CompareForReaders(before, after)
	local differences = {}
	eachProfessionWithRecipes(before, function(professionData, characterKey, skillLineKey)
		compareProfessionRecipes(professionData.recipes, recipesOf(after, characterKey, skillLineKey),
			function(recipeKey, path, beforeValue, afterValue)
				differences[#differences + 1] = {
					characterKey = characterKey, skillLineKey = skillLineKey, recipeKey = recipeKey,
					path = path, before = beforeValue, after = afterValue,
				}
			end)
	end)
	return differences
end

return RecipeFormatLogic
