-- Run with: lua5.1 tests/test_flip_results.lua (from Tradewright root)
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

local pe = {}
local chunk, err = loadfile(root .. "/src/util/Tradewright_FlipResultLogic.lua")
assert(chunk, err)
chunk("Tradewright", pe)
local Results = pe.FlipResultLogic

local DAY = 86400
local ORE, CLOTH, HERB = 1, 2, 3

-- Purchases waiting for their mail
local NOW = 100 * DAY
local flipBought = {}
Results.NoteBought(flipBought, ORE, 5, 500, NOW)
Results.NoteBought(flipBought, ORE, 5, 700, NOW)
check("Gold paid for flips still in the mailbox is known", Results.WaitingCost(flipBought, NOW) == 1200)
check("A collected purchase of a flipped item is a flip",
	Results.TakeBought(flipBought, ORE, 5, NOW) == true and flipBought[ORE].units == 5 and flipBought[ORE].copper == 600)
check("The last waiting units are cleared", Results.TakeBought(flipBought, ORE, 5, NOW) == true and flipBought[ORE] == nil)
check("A purchase nobody noted is not a flip", Results.TakeBought(flipBought, ORE, 5, NOW) == false)
check("No list of waiting purchases, no flip", Results.TakeBought(nil, ORE, 5, NOW) == false)
Results.NoteBought(flipBought, ORE, 1, 100, NOW)
check("A stack larger than what was noted is not a flip", Results.TakeBought(flipBought, ORE, 20, NOW) == false and flipBought[ORE].units == 1)
check("A note older than the mail lasts marks nothing and costs nothing",
	Results.TakeBought(flipBought, ORE, 1, NOW + 31 * DAY) == false and Results.WaitingCost(flipBought, NOW + 31 * DAY) == 0)
Results.NoteBought(flipBought, ORE, 2, 300, NOW + 31 * DAY)
check("A new note replaces one that is too old", flipBought[ORE].units == 2 and flipBought[ORE].copper == 300)
Results.NoteBought(flipBought, CLOTH, 1, nil, NOW)
check("A purchase without a known price waits at no cost", flipBought[CLOTH].copper == 0)

-- Results
local events = {
	{ kind = "buy", flip = true, itemID = ORE, quantity = 10, totalCopper = 1000, ts = 1 * DAY },
	-- Bought for crafting: not a flip, so its cost and its units stay out.
	{ kind = "buy", itemID = ORE, quantity = 100, totalCopper = 50000, ts = 1 * DAY },
	{ kind = "sell", itemID = ORE, quantity = 4, totalCopper = 800, netCopper = 760, ts = 2 * DAY },
	{ kind = "expired", itemID = ORE, quantity = 6, ts = 3 * DAY },
	{ kind = "buy", flip = true, itemID = CLOTH, quantity = 2, totalCopper = 600, ts = 5 * DAY },
	-- Sold before the flip was bought: these units came from elsewhere.
	{ kind = "sell", itemID = CLOTH, quantity = 2, totalCopper = 2000, netCopper = 1900, ts = 4 * DAY },
	{ kind = "sell", itemID = HERB, quantity = 1, totalCopper = 500, netCopper = 475, ts = 4 * DAY },
}
local rows, totals = Results.Summarize(events)
local ore, cloth = rows[1], rows[2]
check("Only flipped items get a row", #rows == 2 and ore.itemID == ORE and cloth.itemID == CLOTH)
check("Only flip purchases count as bought", ore.boughtUnits == 10 and ore.spent == 1000)
check("Profit is the sale after the cut minus what the sold units cost",
	ore.soldUnits == 4 and ore.earned == 760 and ore.costOfSold == 400 and ore.profit == 360, ore.profit)
check("The rest is still to sell, at its cost", ore.heldUnits == 6 and ore.heldCost == 600)
check("An auction that came back is counted", ore.cameBack == 1)
check("A sale from before the purchase is not matched", cloth.soldUnits == 0 and cloth.profit == 0 and cloth.heldUnits == 2)
check("Totals add the rows up",
	totals.profit == 360 and totals.unsoldCost == 1200 and totals.heldUnits == 8 and totals.boughtUnits == 12 and totals.soldUnits == 4)
local unpriced = Results.Summarize({
	{ kind = "buy", flip = true, itemID = ORE, quantity = 1, totalCopper = 100, ts = 1 * DAY },
	{ kind = "sell", itemName = "Sold by name only", quantity = 1, totalCopper = 900, ts = 2 * DAY },
	{ kind = "sell", itemID = ORE, quantity = 1, totalCopper = 300, ts = 2 * DAY },
})[1]
check("A sale without a net amount counts in full, one without an item id is skipped", unpriced.earned == 300 and unpriced.soldUnits == 1)

-- A sale larger than the flip purchases: the extra units are not the flip's.
local oversold = Results.Summarize({
	{ kind = "buy", flip = true, itemID = ORE, quantity = 2, totalCopper = 200, ts = 1 * DAY },
	{ kind = "sell", itemID = ORE, quantity = 5, totalCopper = 1000, netCopper = 950, ts = 1 * DAY },
})[1]
check("Units sold beyond the flip are left out", oversold.soldUnits == 2 and oversold.earned == 380 and oversold.heldUnits == 0)

-- Lots are used oldest first.
local twoLots = Results.Summarize({
	{ kind = "buy", flip = true, itemID = ORE, quantity = 1, totalCopper = 300, ts = 2 * DAY },
	{ kind = "buy", flip = true, itemID = ORE, quantity = 1, totalCopper = 100, ts = 1 * DAY },
	{ kind = "sell", itemID = ORE, quantity = 1, totalCopper = 400, netCopper = 380, ts = 3 * DAY },
})[1]
check("The oldest purchase is sold first", twoLots.costOfSold == 100 and twoLots.heldCost == 300)

-- A loss
local loss = Results.Summarize({
	{ kind = "buy", flip = true, itemID = ORE, quantity = 1, totalCopper = 1000, ts = 1 * DAY },
	{ kind = "sell", itemID = ORE, quantity = 1, totalCopper = 800, netCopper = 760, ts = 2 * DAY },
})[1]
check("A flip sold under its cost is a loss", loss.profit == -240)

-- Writing off what will not be sold
check("Writing off saves the units left on the item's flip purchases",
	Results.CloseUnsold(events, ORE) == 6 and events[1].flipWrittenOff == 6 and events[2].flipWrittenOff == nil)
check("Writing off twice changes nothing", Results.CloseUnsold(events, ORE) == 0 and events[1].flipWrittenOff == 6)
local afterClose, closedTotals = Results.Summarize(events)
check("Written-off units no longer count as still to sell, the sold ones keep their profit",
	afterClose[1].heldUnits == 0 and afterClose[1].profit == 360 and closedTotals.unsoldCost == 600 and closedTotals.heldUnits == 2)
events[#events + 1] = { kind = "buy", flip = true, itemID = ORE, quantity = 3, totalCopper = 600, ts = 6 * DAY }
events[#events + 1] = { kind = "sell", itemID = ORE, quantity = 3, totalCopper = 1200, netCopper = 1140, ts = 7 * DAY }
local rebought = Results.Summarize(events)[1]
check("A flip bought and sold after a write-off is matched to its own purchase",
	rebought.heldUnits == 0 and rebought.soldUnits == 7 and rebought.costOfSold == 400 + 600 and rebought.profit == 360 + 540, rebought.profit)

if failed > 0 then
	print(failed .. " flip result check(s) failed")
	os.exit(1)
end
print("All flip result checks passed")
