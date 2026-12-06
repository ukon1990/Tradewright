-- Run with: lua5.1 tests/test_item_recipes.lua (from Tradewright root); npm test runs it too.
-- An item's "Made by" and "Used in": the scanned recipes of the player's characters, plus the
-- website's recipe catalogue (Tradewright_Data) for recipes no character has learned. Tooltips read
-- the scanned recipes only, and without the data addon nothing changes.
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

local function load(pe, path)
	local chunk, err = loadfile(root .. path)
	assert(chunk, err)
	chunk("Tradewright", pe)
end

local LINEN, BOLT, SHIRT = 2589, 2996, 2576
local SCANNED_BOLT, CATALOGUE_SHIRT, CATALOGUE_ENCHANT, NO_PROFESSION = 2963, 3001, 3002, 3003
local BOLT_SPELL = 2964

-- The data addon with a catalogue: the bolt (also scanned), a shirt and an enchant using linen.
local function loadCatalogue()
	_G.TradewrightData, _G.TradewrightDataDB = nil, nil
	local chunk = assert(loadfile(root .. "/../Tradewright_Data/Tradewright_Data.lua"))
	chunk("Tradewright_Data", {})
	TradewrightData.Load("recipes", "retail", 1700000000, {
		p = "197\tTailoring\n333\tEnchanting",
		r = table.concat({
			SCANNED_BOLT .. "\t197\t" .. BOLT .. "\t1\t" .. LINEN .. ":2\tBolt of Linen Cloth",
			CATALOGUE_SHIRT .. "\t197\t" .. SHIRT .. "\t1\t" .. LINEN .. ":4\tLinen Shirt",
			CATALOGUE_ENCHANT .. "\t333\t0\t1\t" .. LINEN .. ":1\tEnchant Bracer",
			NO_PROFESSION .. "\t0\t0\t1\t" .. LINEN .. ":1\tUse Linen",
		}, "\n"),
	})
end

local professionLookups = {}

-- The pack with one character who scanned Tailoring with the bolt recipe, saved under `recipeKey`
-- (its skillLineAbilityID, or its spell id on a client without one).
local function newPack(recipeKey)
	professionLookups = {}
	_G.C_TradeSkillUI = { GetProfessionInfoBySkillLineID = function(id)
		professionLookups[#professionLookups + 1] = id
		return id == 197 and { professionName = "Schneiderei" } or {}
	end }
	_G.C_Item = { GetItemNameByID = function(itemID) return itemID == SHIRT and "Leinenhemd" or nil end }
	-- Like WoW Forever: no global GetItemInfo, and C_Item knows only the shirt's name.
	_G.GetItemInfo = nil
	local pe = { L = setmetatable({}, { __index = function(_, text) return text end }) }
	pe.ItemHistory = { isCharacterSelected = function() return true end }
	pe.db = { characters = { ["Ann-Realm"] = { meta = { name = "Ann", realm = "Realm" }, professions = { ["197"] = {
		professionName = "Schneiderei",
		recipes = { [tostring(recipeKey or SCANNED_BOLT)] = { name = "Leinenstoffballen", outputs = { BOLT },
			slots = { { quantityRequired = 2, reagents = { { itemID = LINEN } } } } } },
	} } } } }
	function pe:InitDB() end
	function pe:GetProfessionRecipes(professionData) return professionData.recipes end
	function pe:RecipeDataInfo(recipeData) return { name = recipeData.name } end
	function pe:RecipeOutputsPrimaryItemId(outputs) return outputs[1] end
	function pe:RecipeDataSlots(recipeData) return recipeData.slots end
	load(pe, "/src/util/Tradewright_ItemInfo.lua")
	load(pe, "/src/util/Tradewright_ServerDataLogic.lua")
	load(pe, "/src/modules/Tradewright_ServerData.lua")
	load(pe, "/../Tradewright_Inventory/src/modules/Tradewright_ItemDetail.lua")
	return pe
end

local function ids(rows)
	local out = {}
	for index, row in ipairs(rows) do
		out[index] = tostring(row.recipeID)
	end
	return table.concat(out, ",")
end

-- Without the data addon: only the scanned recipes, and no catalogue.
do
	_G.TradewrightData = nil
	local pe = newPack()
	local relationships, hasCatalogue = pe:GetItemRecipesWithCatalogue(LINEN)
	check("Absent: scanned rows only", ids(relationships.usedBy) == tostring(SCANNED_BOLT) and not hasCatalogue)
end

-- With it: the scanned recipe once, the player's first, the others in the game's language where it has one.
do
	loadCatalogue()
	local pe = newPack()
	local relationships, hasCatalogue = pe:GetItemRecipesWithCatalogue(LINEN)
	local used = relationships.usedBy
	check("Catalogue: present", hasCatalogue)
	check("Catalogue: a scanned recipe is not added twice, learned first", ids(used) ==
		table.concat({ SCANNED_BOLT, NO_PROFESSION, CATALOGUE_ENCHANT, CATALOGUE_SHIRT }, ","), ids(used))
	check("Catalogue: the scanned row keeps its character", used[1].characterLabel == "Ann - Realm" and used[1].learned == nil)
	local noProfession, enchant, shirt = used[2], used[3], used[4]
	check("Catalogue: a recipe of no profession has no profession name", noProfession.professionName == nil)
	for _, id in ipairs(professionLookups) do
		check("Catalogue: profession 0 is not looked up", id ~= 0)
	end
	check("Catalogue: not learned, no character", enchant.learned == false and enchant.characterLabel == nil)
	check("Catalogue: the game's profession name, else the catalogue's", shirt.professionName == "Schneiderei"
		and enchant.professionName == "Enchanting")
	check("Catalogue: the crafted item's name, else the catalogue's", shirt.recipeName == "Leinenhemd"
		and enchant.recipeName == "Enchant Bracer")
	check("Catalogue: quantity from the reagent", shirt.quantityRequired == 4 and enchant.quantityRequired == 1)
	local made = pe:GetItemRecipesWithCatalogue(SHIRT).producedBy
	check("Catalogue: made by a recipe no one learned", #made == 1 and made[1].recipeID == CATALOGUE_SHIRT and made[1].learned == false)
	check("Catalogue: made by lists the reagents", made[1].reagents[1].itemId == LINEN and made[1].reagents[1].quantity == 4)
	local boltMakers = pe:GetItemRecipesWithCatalogue(BOLT).producedBy
	check("Catalogue: a scanned maker is not added twice", #boltMakers == 1)
	check("Scanned: made by lists the reagents", boltMakers[1].reagents[1].itemId == LINEN and boltMakers[1].reagents[1].quantity == 2)
	check("Tooltips read the scanned recipes only", ids(pe:GetItemRecipeRelationships(LINEN).usedBy) == tostring(SCANNED_BOLT))
end

-- A client without skillLineAbilityID saves the bolt under its spell id: the catalogue's bolt is the
-- same recipe, matched by what it crafts, and is not listed again as not learned.
do
	loadCatalogue()
	local pe = newPack(BOLT_SPELL)
	local used = pe:GetItemRecipesWithCatalogue(LINEN).usedBy
	check("Spell id scan: the catalogue's bolt is not added", ids(used) ==
		table.concat({ BOLT_SPELL, NO_PROFESSION, CATALOGUE_ENCHANT, CATALOGUE_SHIRT }, ","), ids(used))
	check("Spell id scan: made by the scanned recipe only", ids(pe:GetItemRecipesWithCatalogue(BOLT).producedBy) == tostring(BOLT_SPELL))
end

if failed > 0 then
	print(failed .. " item recipe check(s) failed")
	os.exit(1)
end
print("All item recipe checks passed")
