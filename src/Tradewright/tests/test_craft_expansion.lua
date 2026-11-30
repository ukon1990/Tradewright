-- Run with: lua5.1 tests/test_craft_expansion.lua (from Tradewright root)
-- A craft's expansion comes from its recipe's tier in the stored category tree, not from the
-- profession's open tier: one scan keeps every tier of a profession.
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

local itemTag = {}
local pe = { EXPANSION_DATA = { tierLines = { [2829] = 9, [2879] = 10, [2914] = 11 } } }
function pe:RecipeDataInfo(recipeData) return recipeData.info end
function pe:GetItemExpansionTag(itemID) return itemTag[itemID] end
for _, path in ipairs({ "/src/util/Tradewright_ExpansionLogic.lua", "/../Tradewright_Professions/src/modules/Tradewright_CraftsEngine.lua" }) do
	local chunk = assert(loadfile(root .. path))
	chunk("Tradewright", pe)
end

-- Trimmed from a saved Jewelcrafting scan with the Midnight tier open. Categories under a tier header
-- carry the profession's base line (755).
local jewelcrafting = {
	skillLineID = 755, primarySpecializationSkillLineID = 2914,
	categories = {
		{ categoryID = 1914, info = { skillLineID = 2879, name = "Khaz Algar Designs" },
			subCategories = { { categoryID = 1988, info = { skillLineID = 755 }, subCategoryIDs = { 3001 } } } },
		{ categoryID = 2162, info = { skillLineID = 2914, name = "Midnight Designs" }, subCategoryIDs = { 2173 } },
		{ categoryID = 1593, info = { skillLineID = 2829, name = "Dragon Isles Designs" }, subCategoryIDs = { 1642 } },
		{ categoryID = 9000, info = { skillLineID = 755, name = "Loose" }, subCategoryIDs = { 9001 } },
	},
}
local function recipe(categoryID) return { info = { categoryID = categoryID } } end
local function tag(categoryID, itemID) return pe:GetCraftExpansionTag(jewelcrafting, recipe(categoryID), itemID) end

check("Tier line under a base-line subcategory", pe.ExpansionLogic.RecipeTierLine(jewelcrafting, 1988) == 2879)
check("Category listed only by ID", pe.ExpansionLogic.RecipeTierLine(jewelcrafting, 3001) == 2879)
check("Dragon Isles recipe under an open Midnight tier", tag(1642) == "df", tag(1642))
check("Khaz Algar recipe under an open Midnight tier", tag(1988) == "tww", tag(1988))
check("Midnight recipe", tag(2173) == "midnight")
itemTag[50] = "tww"
check("No tier: the made item's expansion", tag(9001, 50) == "tww")
check("No tier and no item: unknown, not the open tier", tag(9001) == nil)
check("Unknown category", tag(4242) == nil)
check("No profession data", pe:GetCraftExpansionTag(nil, recipe(1642)) == nil)

if failed > 0 then
	print(failed .. " craft expansion check(s) failed")
	os.exit(1)
end
print("All craft expansion checks passed")
