-- Run with: lua5.1 tests/test_item_tooltip_names.lua (from Tradewright root)
-- Reagent names on the item tooltip: one the client has not loaded yet shows as "#id", the next
-- draw shows the name once it is known (the recipe lines are kept a minute, the names are not),
-- and an open tooltip is drawn again when the name arrives.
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

local HELM, ARCANITE = 12640, 12360

-- Game stubs: frames keep their event script, timers run at once, the chat link popup counts redraws.
local eventScripts = {}
_G.time = os.time
_G.CreateFrame = function()
	local frame = {}
	function frame:RegisterEvent(event) self.event = event end
	function frame:SetScript(_, script) eventScripts[self.event] = script end
	return frame
end
_G.C_Timer = { After = function(_, callback) callback() end }
_G.Enum = { TooltipDataType = { Item = 0 } }
_G.TooltipDataProcessor = { AddTooltipPostCall = function() end }
_G.GameTooltip = { IsShown = function() return false end, GetOwner = function() return nil end }
local redraws = 0
_G.ItemRefTooltip = { IsShown = function() return true end, RefreshData = function() redraws = redraws + 1 end }

local loadedNames = {}
local pe = {}
function pe:GetItemDisplayName(itemID) return loadedNames[itemID] or self:ItemNamePlaceholder(itemID) end
function pe:ItemNamePlaceholder(itemID) return "#" .. itemID end
function pe:GetItemMarketPrice() return nil end
function pe:ApplyAhCutToSaleCopper() return nil end
function pe:GetItemProtectionKeep() return nil end
function pe:GetReagentUnitPrice() return nil end
function pe:GetState() return {} end
function pe:GetSetting(_, default) return default end
function pe:GetItemRecipeRelationships(itemID)
	if itemID ~= HELM then
		return {}
	end
	return { producedBy = { { recipeName = "Lionheart Helm", professionName = "Blacksmithing",
		reagents = { { itemId = ARCANITE, quantity = 12 } } } } }
end

for _, path in ipairs({ "/src/util/Tradewright_TooltipLogic.lua", "/../Tradewright_Professions/src/modules/Tradewright_ItemTooltip.lua" }) do
	local chunk, err = loadfile(root .. path)
	assert(chunk, err)
	chunk("Tradewright", pe)
end
pe:InitItemTooltipPricingHooks()

local function reagentName()
	local summary = pe:BuildItemGoldSummary(HELM, true)
	return summary.madeBy and summary.madeBy.reagents[1].name
end

check("A reagent the client has not loaded shows as its ID", reagentName() == "#" .. ARCANITE, reagentName())
loadedNames[ARCANITE] = "Arcanite Bar"
check("The next draw shows the name, though the recipe lines are kept a minute", reagentName() == "Arcanite Bar", reagentName())

loadedNames[ARCANITE] = nil
reagentName()
eventScripts.GET_ITEM_INFO_RECEIVED(nil, "GET_ITEM_INFO_RECEIVED", 2589)
check("Another item's name arriving draws nothing again", redraws == 0, redraws)
eventScripts.GET_ITEM_INFO_RECEIVED(nil, "GET_ITEM_INFO_RECEIVED", ARCANITE)
check("The awaited name arriving draws the chat link popup again", redraws == 1, redraws)
eventScripts.GET_ITEM_INFO_RECEIVED(nil, "GET_ITEM_INFO_RECEIVED", ARCANITE)
check("The same name arriving twice draws it once", redraws == 1, redraws)

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All item tooltip name checks passed")
