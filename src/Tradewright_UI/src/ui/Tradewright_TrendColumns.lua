local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Trend columns: how an item's price and listed quantity, or a craft's reagent cost, moved over the
-- last 3 days against the week before (MarketSignals.Trend), and how fast a crafted item sells. Used by
-- the Market and Crafts tables.

local NO_TREND = -1e15 -- sorts rows without a trend last

local function trendColumn(pe, spec)
	return {
		id = spec.id, label = spec.label, justifyH = "RIGHT", width = 60, sortable = true, defaultSort = "desc", optional = true,
		tooltipTitle = spec.label, tooltipText = spec.help,
		sortValue = function(row) return spec.value(row) or NO_TREND end,
		getText = function(row)
			local value = spec.value(row)
			-- Only a cost trend has a good direction; a price or listed trend is good or bad by plan.
			return spec.costLike and pe:FormatPercentChange(value, true) or pe:FormatSignedPercent(value)
		end,
	}
end

local function itemTrend(pe, row, field)
	local trend = pe.GetItemTrend and pe:GetItemTrend(row.itemID)
	return trend and trend[field]
end

--- The Market table's price trend column.
function Tradewright:PriceTrendColumn()
	local pe = self
	return trendColumn(pe, { id = "priceTrend", label = L["Price trend"],
		help = L["Price over the last 3 days against the week before."],
		value = function(row) return itemTrend(pe, row, "price") end })
end

--- The Market table's listed quantity trend column.
function Tradewright:ListedTrendColumn()
	local pe = self
	return trendColumn(pe, { id = "listedTrend", label = L["Listed trend"],
		help = L["Quantity listed over the last 3 days against the week before. Fewer listed often means the price will rise."],
		value = function(row) return itemTrend(pe, row, "quantity") end })
end

local function outputSales(pe, row)
	if not (pe.GetItemPriceSignals and row.outputItemID) then
		return nil
	end
	local _, sells = pe:GetItemPriceSignals(row.outputItemID)
	return sells and sells.perDay
end

--- The Crafts table's sales a day of the crafted item: how fast it would sell.
function Tradewright:CraftSalesColumn()
	local pe = self
	return {
		id = "sellsPerDay", label = L["Sales a day"], justifyH = "RIGHT", width = 70, sortable = true, defaultSort = "desc", optional = true,
		tooltipTitle = L["Sales a day, estimated"], tooltipText = L["How many of the crafted item sell a day on this auction house."],
		sortValue = function(row) return outputSales(pe, row) or -1 end,
		getText = function(row)
			local perDay = outputSales(pe, row)
			return perDay and pe:FormatSellsPerDay(perDay) or "-"
		end,
	}
end

--- The Crafts table's reagent cost trend column, from the best crafter's reagents.
function Tradewright:CraftCostTrendColumn()
	local pe = self
	return trendColumn(pe, { id = "costTrend", label = L["Cost trend"], costLike = true,
		help = L["Reagent cost over the last 3 days against the week before."],
		value = function(row) return pe.GetReagentCostTrend and pe:GetReagentCostTrend(row.reagentPlan) or nil end })
end

--- A row's sale rate (GetItemSaleRate, by `row.itemID`), looked up once per row: `rate, source` or nil.
function Tradewright:RowSaleRate(row)
	if row.saleRateSource == nil then
		local rate, source = nil, nil
		if self.GetItemSaleRate then
			rate, source = self:GetItemSaleRate(row.itemID)
		end
		row.saleRate, row.saleRateSource = rate, source or false
	end
	return row.saleRate, row.saleRateSource or nil
end

--- "Sale rate" column of the Market and Opportunities tables: how many postings of the item sell,
--- "60% ?" when the rate is the website's, not your own postings'.
function Tradewright:SaleRateColumn()
	local pe = self
	return {
		id = "saleRate", label = L["Sale rate"], justifyH = "RIGHT", width = 64, minWidth = 52, sortable = true, defaultSort = "desc", optional = true,
		tooltipTitle = L["Sale rate, estimated"],
		tooltipText = L["How many postings of the item sell. From your own postings once you have five, else from the website (marked ?)."],
		sortValue = function(row) return (pe:RowSaleRate(row)) or -1 end,
		getText = function(row)
			local rate, source = pe:RowSaleRate(row)
			return rate and (pe:FormatPercent(rate) .. (source == "server" and " ?" or "")) or "-"
		end,
	}
end

local SALE_RATE_FROM = { own = L[" (your postings)"], server = L[" (website)"] }

--- "11% (website)" for an item view: the row's sale rate and where it comes from.
function Tradewright:SaleRateFactText(row)
	local rate, source = self:RowSaleRate(row)
	if not rate then
		return L["Post it a few times, or get the app data"]
	end
	return self:FormatPercent(rate) .. (SALE_RATE_FROM[source] or "")
end
