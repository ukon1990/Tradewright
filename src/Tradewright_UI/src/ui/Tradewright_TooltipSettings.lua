local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The Tooltips settings: whether item tooltips get the Tradewright block at all, and which of its
-- groups (TooltipLogic.GROUP_KEYS) and the price charts it shows. Read by Tradewright_ItemTooltip.lua
-- and Tradewright_TooltipChart.lua at every tooltip, so a change shows on the next one.

local GROUP_LABELS = {
	market = L["Price, usual price and listed"],
	selling = L["Selling: vendor price and your sales"],
	crafting = L["Crafting it: recipe, reagents, craft cost and profit"],
	uses = L["Crafting with it: recipes that use it and the most profitable ones"],
	salvage = L["Salvage: disenchant, prospect and mill values"],
	yours = L["Yours: what you own, on which character, supplies and protection"],
}

--- The settings section of the Tooltips category.
function Tradewright:TooltipSettingsSection()
	local items = {
		{ kind = "check", label = L["Show prices and what you own on item tooltips (hold Shift for more)"], path = "auction.tooltipEnabled",
			default = true },
		{ kind = "note", text = L["What the tooltips show, when they are on:"] },
	}
	for _, key in ipairs(self.TooltipLogic.GROUP_KEYS) do
		items[#items + 1] = { kind = "check", label = GROUP_LABELS[key] or key, path = "tooltip." .. key, default = true }
	end
	items[#items + 1] = { kind = "check", label = L["Price charts of the last 24 and 48 hours and 30 days (with Shift)"], path = "tooltip.charts",
		default = true }
	return { title = L["Item tooltips"], items = items }
end
