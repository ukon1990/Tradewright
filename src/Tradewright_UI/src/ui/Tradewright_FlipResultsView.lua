local Tradewright = select(2, ...)

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- "My flips": what the flips the player bought really made, as one more list of the Opportunities tab
-- (see Tradewright_OpportunityViews.lua for what a view supplies). Its rows come from the ledger, not
-- from the last scan.

local MONEY_WIDTH = 104
local UNITS_WIDTH = 56

local function unitsColumn(pe, id, label)
	return pe:NumberColumn({ id = id, label = label, width = UNITS_WIDTH, format = function(units) return pe:FormatNumberGrouped(units) end })
end

-- Second line of a row: what is still to sell, or that all of it is sold.
local function resultDetail(pe, row)
	if row.heldUnits > 0 then
		return string.format(L["%s still to sell · cost %s"], pe:FormatNumberGrouped(row.heldUnits), pe:FormatCopperShort(row.heldCost))
	elseif row.soldUnits >= row.boughtUnits then
		return L["All sold"]
	end
	return L["The rest is not for sale"]
end

local function resultColumns(pe)
	return {
		pe:ItemColumn({ label = L["Item"], defaultSort = "asc", getDetail = function(row) return resultDetail(pe, row) end }),
		unitsColumn(pe, "boughtUnits", L["Bought"]),
		pe:MoneyColumn({ id = "spent", label = L["Spent"], width = MONEY_WIDTH, minWidth = 76 }),
		unitsColumn(pe, "soldUnits", L["Sold"]),
		pe:MoneyColumn({ id = "earned", label = L["Earned"], width = MONEY_WIDTH, minWidth = 76 }),
		{
			id = "profit", label = L["Profit"], justifyH = "RIGHT", width = MONEY_WIDTH + 8, minWidth = 84, fitContent = true,
			sortable = true, defaultSort = "desc",
			sortValue = function(row) return row.profit end,
			getText = function(row) return row.soldUnits > 0 and pe:FormatSignedMoney(row.profit) or "-" end,
		},
	}
end

local function resultDetailRows(pe, row)
	return {
		{ L["Bought as flips"], pe:FormatNumberGrouped(row.boughtUnits) },
		{ L["Spent"], pe:FormatCopperFull(row.spent) },
		{ L["Paid each, on average"], pe:FormatCopperFull(math.floor(row.spent / row.boughtUnits + 0.5)) },
		{ "", "" },
		{ L["Sold"], pe:FormatNumberGrouped(row.soldUnits) },
		{ L["Earned after the auction cut"], pe:FormatCopperFull(row.earned) },
		{ L["What the sold ones cost"], pe:FormatCopperFull(row.costOfSold) },
		{ L["Profit so far"], pe:FormatSignedMoney(row.profit), row.profit < 0 and "danger" or "success" },
		{ "", "" },
		{ L["Still to sell"], pe:FormatNumberGrouped(row.heldUnits) },
		{ L["Gold in them"], pe:FormatCopperFull(row.heldCost) },
		{ L["Auctions that came back unsold"], pe:FormatNumberGrouped(row.cameBack) },
	}
end

local function resultRiskText(_, row)
	local text = L["Counts what you bought while the item was on the Flips or Price gaps list, once its mail is collected."]
		.. L[" Your sales of the item are matched to those purchases, oldest first."]
	if row.cameBack > 0 then
		text = text .. L[" Deposits lost on auctions that came back are not known, so the real profit is a little lower."]
	end
	if row.heldUnits > 0 then
		text = text .. L[" If you used the rest or sold it another way, \"Not selling the rest\" stops counting it against your spending limit."]
	end
	return text
end

-- What the gold in unsold flips is made of: units to sell, and purchases not collected yet.
local function unsoldNote(pe, totals)
	local toSell = string.format(L["%s still to sell"], pe:FormatNumberGrouped(totals.heldUnits))
	if totals.waitingCost > 0 then
		return string.format(L["%s · %s in the mailbox"], toSell, pe:FormatCopperShort(totals.waitingCost))
	end
	return toSell
end

local function resultStats(pe, stats, rows)
	local profitTile, unsoldTile, limitTile, soldTile = unpack(stats)
	local _, totals = pe:GetFlipResults()
	local budget = pe:GetFlipBudget()
	profitTile:SetValues(L["Profit made"], pe:FormatSignedMoney(totals.profit), L["On what is sold, after the auction cut"],
		totals.profit < 0 and "danger" or "success")
	unsoldTile:SetValues(L["Gold in unsold flips"], pe:FormatCopperShort(totals.unsoldCost + totals.waitingCost), unsoldNote(pe, totals))
	limitTile:SetValues(L["Spending limit"], budget.limit and pe:FormatCopperShort(budget.limit) or L["All my gold"],
		string.format(L["You have %s"], pe:FormatCopperShort(budget.gold)))
	soldTile:SetValues(L["Sold"], string.format(L["%s of %s"], pe:FormatNumberGrouped(totals.soldUnits), pe:FormatNumberGrouped(totals.boughtUnits)),
		string.format(L["%d different items"], #rows))
end

local results = {
	id = "results", label = L["My flips"],
	emptyTitle = L["No flips bought yet"],
	emptyHint = L["Buy something from the Flips or Price gaps list and collect it from the mailbox. It then shows here with what it cost,"]
		.. L[" and with its profit once it is sold and the gold collected."],
	-- No scan is read, so the insights the other lists return are an empty table here.
	getRows = function(pe) return (pe:GetFlipResults()), {} end,
	columns = resultColumns,
	detailRows = resultDetailRows,
	riskText = resultRiskText,
	riskHeading = L["How this is counted"],
	setStats = resultStats,
	subtitle = function(pe, row)
		return string.format(L["%s bought · %s sold"], pe:FormatNumberGrouped(row.boughtUnits), pe:FormatNumberGrouped(row.soldUnits))
	end,
	tooltipPairs = function(pe, row) return { { L["Profit so far"], pe:FormatSignedMoney(row and row.profit) } } end,
	footer = function(_, rows)
		return string.format(L["%d flipped items"], #rows), L["From your auction mail · deposits on unsold auctions not counted"]
	end,
	rowAction = {
		label = L["Not selling the rest"],
		isShown = function(row) return row.heldUnits > 0 end,
		run = function(pe, row) pe:CloseUnsoldFlips(row.itemID) end,
	},
}

table.insert(Tradewright.OpportunityViews, results)
