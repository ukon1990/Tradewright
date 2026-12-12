-- Run with: lua5.1 tests/test_craft_opportunities.lua (from Tradewright root)
-- Loads the craft evaluation with stubbed recipes: after its caches are invalidated, the Crafts table keeps
-- showing the earlier rows while the new ones are worked out, instead of emptying out.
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

local timers = {}
rawset(_G, "C_Timer", { After = function(_, callback) timers[#timers + 1] = callback end })

local state = {}
local pe = {
	CraftQuality = { schematicMaxQuality = function() return 1 end },
	CraftReagentPlan = { enchantCastOnGear = function() return false end },
	db = { characters = { ["Me-Realm"] = { professions = { ["171"] = {} } } } },
}
function pe:InitDB() end
function pe:GetState() return state end
function pe:GetSetting(_, default) return default end
function pe:GetAuctionCut() return 0.05 end
function pe:GetCharacterKey() return "Me-Realm" end
function pe:InvalidateLevelingRoute() end
function pe:DebugLog() end
function pe:IsDebugEnabled() return false end
function pe:GetProfessionRecipes() return { [1] = {} } end
function pe:RecipeDataInfo() return {} end
function pe:IsReplacedRecipeRank() return false end

for _, path in ipairs({ "/Tradewright/src/util/Tradewright_CoreHelpers.lua",
	"/Tradewright_Professions/src/modules/Tradewright_CraftOpportunities.lua" }) do
	assert(loadfile(addons .. path))("Tradewright", pe)
end

local shownRows = { { rowKey = "1:2:Q1", profit = 100 } }
state.craftOpportunityRows = shownRows
pe:InvalidateCraftOpportunityCaches()
check("Invalidating drops the cached rows", state.craftOpportunityRows == nil)
check("Rows shown while the new ones are worked out are the earlier ones", pe:BuildCraftOpportunityRows() == shownRows)
check("The new rows are worked out in the background", state.craftEvalInProgress == true and #timers == 1)

pe:InvalidateCraftOpportunityCaches()
check("A second invalidation before the first finished still shows the earlier rows", pe:BuildCraftOpportunityRows() == shownRows)

-- The profession window asks for one recipe's row on every redraw: only that recipe is evaluated,
-- on the characters that know it, and the best of them is the row's crafter.
local evaluated = {}
pe.db.characters = {
	["Me-Realm"] = { professions = { ["171"] = { recipes = { ["10"] = { profit = 50 }, ["11"] = { profit = 5 } } } } },
	["Alt-Realm"] = { professions = { ["171"] = { recipes = { ["10"] = { profit = 80 } } } } },
	["Other-Realm"] = { professions = { ["171"] = { recipes = { ["12"] = { profit = 900 } } } } },
}
function pe:GetProfessionRecipes(professionData) return professionData.recipes or {} end
function pe:FindStoredRecipe(professionData, recipeID)
	local key = tostring(recipeID)
	return professionData.recipes[key] and key, professionData.recipes[key]
end
function pe:EvaluateCraftScenario(characterKey, _, recipeID, recipeData)
	evaluated[#evaluated + 1] = characterKey .. ":" .. recipeID
	return { recipeID = recipeID, outputItemID = 500, qualityIndex = 1, profit = recipeData.profit, saleGross = 100 }
end
function pe:GetItemDisplayName() return "Flask" end
function pe:GetItemHistoryStatsMemo() return { count = 5 } end
function pe:ResolveCraftConfidenceState() return "ok" end

state.craftEvalInProgress = false
pe:InvalidateCraftOpportunityCaches()
local row = pe:FindCraftOpportunityRowForRecipe(10, 500)
table.sort(evaluated)
check("Only the asked recipe is evaluated, once per character that knows it",
	table.concat(evaluated, ",") == "Alt-Realm:10,Me-Realm:10", table.concat(evaluated, ","))
check("The row names the character with the best profit", row and row.bestCharacterKey == "Alt-Realm" and row.profit == 80)
check("No row for an output the recipe does not make", pe:FindCraftOpportunityRowForRecipe(10, 501) == nil)

evaluated = {}
state.craftOpportunityRows = { { recipeID = 10, outputItemID = 500, bestCharacterKey = "Cached-Realm" } }
state.craftOpportunityRowsCacheKey = "0|default|owned_first|auto|auto|0.05|30d|1"
row = pe:FindCraftOpportunityRowForRecipe(10, 500)
check("Crafts rows that are up to date are used as they are", row and row.bestCharacterKey == "Cached-Realm" and #evaluated == 0)

-- The background evaluation: one recipe per frame here, since each takes longer than a frame's budget.
do
	local clock = 0
	rawset(_G, "debugprofilestop", function()
		clock = clock + 5
		return clock
	end)
	local function nextFrame()
		local callback = table.remove(timers, 1)
		callback()
	end
	local redraws = 0
	function pe:RefreshCraftsTabIfVisible() redraws = redraws + 1 end
	timers, evaluated = {}, {}
	pe:InvalidateCraftOpportunityCaches()
	pe:BuildCraftOpportunityRows()
	nextFrame()
	nextFrame()
	check("Background: recipes are worked out over several frames", #evaluated == 1 and #timers == 1 and state.craftEvalIdx == 2)
	pe:InvalidateCraftOpportunityCaches()
	pe:BuildCraftOpportunityRows()
	nextFrame()
	check("Background: a newer evaluation stops the older one", #evaluated == 1 and #timers == 1)
	while #timers > 0 do
		nextFrame()
	end
	local rows = state.craftOpportunityRows
	check("Background: the finished rows are stored", rows and #rows == 3 and state.craftEvalInProgress == false, rows and #rows)
	check("Background: the Crafts tab is redrawn as it goes and at the end", redraws >= 2, redraws)
	check("Background: the newer run evaluates all four recipes", #evaluated == 5, #evaluated)
	rawset(_G, "debugprofilestop", nil)
end

if failed > 0 then
	print(failed .. " test(s) failed")
	os.exit(1)
end
print("All craft opportunity tests passed")
