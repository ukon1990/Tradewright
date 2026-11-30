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

local chunk = assert(loadfile(addons .. "/Tradewright_Professions/src/modules/Tradewright_CraftOpportunities.lua"))
chunk("Tradewright", pe)

local shownRows = { { rowKey = "1:2:Q1", profit = 100 } }
state.craftOpportunityRows = shownRows
pe:InvalidateCraftOpportunityCaches()
check("Invalidating drops the cached rows", state.craftOpportunityRows == nil)
check("Rows shown while the new ones are worked out are the earlier ones", pe:BuildCraftOpportunityRows() == shownRows)
check("The new rows are worked out in the background", state.craftEvalInProgress == true and #timers == 1)

pe:InvalidateCraftOpportunityCaches()
check("A second invalidation before the first finished still shows the earlier rows", pe:BuildCraftOpportunityRows() == shownRows)

if failed > 0 then
	print(failed .. " test(s) failed")
	os.exit(1)
end
print("All craft opportunity tests passed")
