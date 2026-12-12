local _, Tradewright = ...

-- What a crafting material costs: the one rule every craft cost uses (GetReagentUnitPrice), so the
-- Crafts tab, the item window, tooltips, the craft queue, crafting orders and the leveling guide agree.
-- Cheapest of: what you paid or the market price, a vendor whose stock does not run out, and crafting
-- it with a recipe one of your characters knows.
--
-- The craft cost comes from the crafts engine's own last finished evaluation, so it already follows the
-- engine's rules (quality, optional reagents). That makes it one evaluation behind: a material that is
-- cheaper to craft is priced that way from the evaluation after the one that first priced its recipe.
-- The index is kept across cache invalidation so a rebuild can read the previous results.

-- A cooldown's output is capped, so its recipe is not a way to get a material in bulk.
local function withoutCooldowns(pe, rows)
	local kept = {}
	for _, row in ipairs(rows) do
		if not (pe:IsCooldownRecipe(row.recipeID) or pe:IsCooldownRecipe(row.recipeSpellID)) then
			kept[#kept + 1] = row
		end
	end
	return kept
end

local function craftUnitCostIndex(pe)
	local state = pe:GetState()
	local rows = state.craftOpportunityRows or state.craftOpportunityRowsStale
	if rows and rows ~= state.craftUnitCostRows then
		state.craftUnitCostRows = rows
		state.craftUnitCostIndex = pe.MaterialLogic.UnitCostIndex(withoutCooldowns(pe, rows))
	end
	return state.craftUnitCostIndex or {}
end

local function partialCostIndex(pe)
	local state = pe:GetState()
	local complete = craftUnitCostIndex(pe)
	if state.craftPartialCostRows ~= state.craftUnitCostRows then
		state.craftPartialCostRows = state.craftUnitCostRows
		state.craftPartialCostIndex = pe.MaterialLogic.PartialCostIndex(withoutCooldowns(pe, state.craftUnitCostRows or {}), complete)
	end
	return state.craftPartialCostIndex or {}
end

--- The cheapest craft of `itemID` on any of your characters: `{ cost, crafter, row, outputQty,
--- missingPrice }` per unit, or nil when none of them knows a recipe for it. With `missingPrice` a
--- material has no price and `cost` counts only the priced ones.
function Tradewright:GetCraftSource(itemID)
	local id = tonumber(itemID)
	return craftUnitCostIndex(self)[id] or partialCostIndex(self)[id]
end

--- Cost per unit of crafting `itemID` yourself and who can: `cost, crafterKey`, or nil.
function Tradewright:GetCraftUnitCost(itemID)
	local entry = craftUnitCostIndex(self)[tonumber(itemID)]
	if not entry then
		return nil
	end
	return entry.cost, entry.crafter
end

--- Queues `count` crafts of a craft row and, for every material its plan prices as crafted, the
--- crafts that make that material, for the character whose recipe is cheapest. One level deep: the
--- materials of those crafts are bought, as the queue's "Cart" shows.
function Tradewright:AddCraftWithMaterialCraftsToQueue(row, count)
	local added, reason = self:AddCraftToQueue(row, count)
	if not added then
		return added, reason
	end
	local evaluation = row.perChar and row.perChar[row.bestCharacterKey]
	local materialCrafts = self.MaterialLogic.MaterialCraftsNeeded(evaluation and evaluation.reagentPlan, count, craftUnitCostIndex(self))
	for _, material in ipairs(materialCrafts) do
		self:AddCraftToQueue(material.row, material.crafts)
	end
	return added
end

-- What buying one unit costs before the vendor and craft choices: what you paid on average unless
-- `costBasis` is "market", else the market estimate.
local function boughtUnitPrice(pe, itemID, costBasis)
	local paid = costBasis ~= "market" and pe.LedgerAverageUnitBuyCopper and pe:LedgerAverageUnitBuyCopper(itemID, nil)
	if paid then
		return paid, "Ledger"
	end
	local market, source = pe:GetMarketEstimateCopper(itemID)
	if market and market > 0 then
		return market, source
	end
	return nil, nil
end

--- The price of one unit of a crafting material and where it comes from ("Vendor", "Ledger", "Craft",
--- or the market price's source). The base is what you paid on average (the ledger) when
--- `opts.costBasis` is "auto" (the default) or "ledger", else the market estimate; a vendor price the
--- recipe itself names (`opts.vendorPrice`) comes before both. CheapestMaterialUnit then picks the
--- vendor or your own recipe when cheaper. nil when nothing prices it.
function Tradewright:GetReagentUnitPrice(itemID, opts)
	opts = opts or {}
	if opts.vendorPrice then
		return self:CheapestMaterialUnit(itemID, opts.vendorPrice, "Vendor")
	end
	return self:CheapestMaterialUnit(itemID, boughtUnitPrice(self, itemID, opts.costBasis))
end

--- The cheapest unit price for a material and where it comes from. `unit, source` is what the engine
--- found by its usual rules (vendor for vendor-sourced reagents, ledger, market); a vendor that sells
--- it for the same or less replaces it (a common supply such as thread; only vendors whose stock does
--- not run out count, see VendorLogic.Lookup), and so does your own recipe when crafting the material
--- is cheaper. The vendor comes first so a tie goes to it: it never runs out.
function Tradewright:CheapestMaterialUnit(itemID, unit, source)
	local vendor = self.GetVendorUnitPrice and self:GetVendorUnitPrice(itemID)
	if not self:GetSetting("crafts.useCheapestSource", true) then
		return self.MaterialLogic.CheapestSource({ { vendor, "Vendor" }, { unit, source } })
	end
	return self.MaterialLogic.CheapestSource({
		{ vendor, "Vendor" },
		{ unit, source },
		{ self:GetCraftUnitCost(itemID), "Craft" },
	})
end
