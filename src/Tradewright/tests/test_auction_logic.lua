-- Run with: lua5.1 tests/test_auction_logic.lua (from Tradewright root)
-- Pins the craft cart rows (queue and order merge, have / buy split, cost, source text) and the live
-- search aggregate (commodity fold, per item key variants, narrowing by item key).
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."
local repo = root .. "/.."

local failed = 0
local function check(name, cond, detail)
	if cond then
		print("OK  " .. name)
	else
		failed = failed + 1
		print("FAIL " .. name .. (detail and (" — " .. tostring(detail)) or ""))
	end
end

_G.C_Timer = { After = function() end }
_G.GetBuildInfo = function() return "1.16.1", "1", "", 16001 end
_G.CreateFrame = function() return {} end
_G.GetServerTime = function() return 1700000000 end

local pe = {}
local function load(path)
	local chunk, err = loadfile(repo .. "/" .. path)
	assert(chunk, err)
	chunk("Tradewright", pe)
end
load("Tradewright/src/core/Tradewright.lua")
load("Tradewright/src/util/Tradewright_ForeverLogic.lua")
load("Tradewright/src/util/Tradewright_AuctionLogic.lua")
load("Tradewright/src/util/Tradewright_CoreHelpers.lua")
load("Tradewright/src/util/Tradewright_Util.lua")
load("Tradewright/src/util/Tradewright_JsonCodec.lua")
load("Tradewright/src/util/Tradewright_ItemInfo.lua")
load("Tradewright/src/core/Tradewright_Data.lua")
load("Tradewright/src/core/Tradewright_ProfessionSpecTree.lua")
load("Tradewright/src/core/Tradewright_ProfessionScan.lua")
load("Tradewright/src/core/Tradewright_ExportBuild.lua")
load("Tradewright/src/core/Tradewright_CopyBox.lua")
load("Tradewright/src/core/Tradewright_SlashCommands.lua")
for _, path in ipairs(dofile(root .. "/tests/auction_data_files.lua")(repo)) do
	load(path)
end
local AL = pe.AuctionLogic

pe.DebugLog = function() end

-- Craft cart rows
local queueRows = { { orderID = 7 }, { recipeID = 1 } }
local summary = {
	reagentLines = {
		{ itemID = 2589, name = "Linen Cloth", quantityNeeded = 4, estimatedUnitPrice = 100, estimatedPriceSource = "snapshot",
			sources = { { recipeName = "Bandage" } } },
		{ itemID = 2592, quantity = 2, sources = { { recipeName = "Bolt" }, { recipeName = "Bandage" }, { recipeName = "Bolt" } } },
	},
}
local orderSources = { { orderID = 7, quantity = 3 }, { orderID = 8, quantity = 2 } }
local orderSummary = {
	reagentLines = {
		{ itemID = 2589, name = "Linen Cloth", estimatedUnitPrice = 90, priceSource = "scan", sources = orderSources },
		{ itemID = 3000, name = "Mirrored Only", estimatedUnitPrice = 5, sources = { { orderID = 7, quantity = 4 } } },
		{ itemID = 4000, name = "Zinc", sources = { { quantity = 1, outputName = "Ring" } } },
	},
}
local have = { [2589] = 1, [2592] = 5 }
pe.BuildCraftQueueSummary = function() return summary end
pe.BuildCraftingOrderQueueSummary = function() return orderSummary end
pe.GetCraftQueueRows = function() return queueRows end
pe.GetCharacterKey = function() return "Me-Realm" end
pe.GetCharacterItemTotal = function(_, _, itemID) return have[itemID] or 0 end
pe.GetItemDisplayName = function(_, itemID) return "Item " .. itemID end
pe.ResolveItemDescriptor = function(_, itemID)
	if itemID == 2589 then
		return { icon = 132889, itemType = "Tradeskill", itemSubType = "Cloth" }
	end
end
pe.BuildAuctionPanelPriceState = function(_, itemID)
	return { currentPrice = itemID == 2589 and 95 or nil, currentPriceSource = "native", currentPriceSeenAt = 1699990000,
		currentPriceIsNative = itemID == 2589, nativePrice = 95, fallbackPrice = "120" }
end
pe.BuildReagentMailAllocations = function(_, itemID, sources) return { itemID = itemID, count = #sources } end
pe.FormatMailAllocationsShort = function(_, allocations) return allocations.itemID == 2589 and "Alt x2" or nil end

local rows, gotSummary, gotOrderSummary = pe:BuildAuctionCraftCartRows()
local byItem = {}
for _, row in ipairs(rows) do
	byItem[row.itemID] = row
end
check("Cart returns both summaries", gotSummary == summary and gotOrderSummary == orderSummary)
check("Cart has one row per item, mirrored-only order items dropped", #rows == 3 and not byItem[3000], #rows)
check("Cart rows sort by name", rows[1].itemName == "Item 2592" and rows[2].itemName == "Linen Cloth" and rows[3].itemName == "Zinc")

local linen = byItem[2589]
check("Queue and unmirrored order need add up", linen.quantityNeeded == 6, linen.quantityNeeded)
check("Have is what the character holds", linen.quantityHave == 1 and linen.quantityOnCharacter == 1)
check("Buy is need minus have", linen.quantityToBuy == 5, linen.quantityToBuy)
check("Cheaper order price wins with its source", linen.estimatedUnitPrice == 90 and linen.estimatedPriceSource == "scan",
	tostring(linen.estimatedUnitPrice) .. " " .. tostring(linen.estimatedPriceSource))
check("Buy cost is price times buy", linen.estimatedBuyCost == 450, linen.estimatedBuyCost)
check("Order sources are prefixed", linen.sourceText == "Bandage, WO: Order #8", linen.sourceText)
check("Mirrored order source is left out", #linen.sources == 2 and linen.sources[2].orderID == 8, #linen.sources)
check("Order sources are copied, not renamed in place", orderSources[2].recipeName == nil)
check("Descriptor fills icon and class", linen.itemIcon == 132889 and linen.itemClassLabel == "Tradeskill"
	and linen.itemSubclassLabel == "Cloth")
check("Price state fills current price", linen.currentPrice == 95 and linen.currentPriceIsNative == true
	and linen.currentPriceSource == "native" and linen.currentPriceSeenAt == 1699990000 and linen.nativePrice == 95
	and linen.fallbackPrice == 120)
check("Mail text comes from the allocations", linen.mailToText == "Alt x2" and linen.mailAllocations.count == 2)

local bolt = byItem[2592]
check("Plain quantity counts as need", bolt.quantityNeeded == 2)
check("Have is capped at need", bolt.quantityHave == 2 and bolt.quantityOnCharacter == 5)
check("Covered item buys nothing and has no cost", bolt.quantityToBuy == 0 and bolt.estimatedBuyCost == nil)
check("Unpriced item has no price", bolt.estimatedUnitPrice == nil and bolt.currentPrice == nil
	and bolt.currentPriceIsNative == false)
check("Source names are unique and sorted", bolt.sourceText == "Bandage, Bolt" and bolt.sourceCount == 2, bolt.sourceText)
check("Missing name falls back to the item name", bolt.itemName == "Item 2592")
check("Missing descriptor uses the default icon", bolt.itemIcon == 134400 and bolt.itemClassLabel == ""
	and bolt.itemSubclassLabel == "")
check("Missing mail text shows a dash", bolt.mailToText == "—")

local zinc = byItem[4000]
check("Order without an order ID is kept", zinc.quantityNeeded == 1 and zinc.quantityToBuy == 1)
check("Output name labels a source", zinc.sourceText == "Ring", zinc.sourceText)

pe.BuildCraftingOrderQueueSummary = nil
pe.BuildReagentMailAllocations = nil
local plainRows = pe:BuildAuctionCraftCartRows()
check("Without orders only the queue is merged", #plainRows == 2 and plainRows[2].quantityNeeded == 4,
	plainRows[2] and plainRows[2].quantityNeeded)
check("Without mail allocations the mail text is a dash", plainRows[2].mailToText == "—" and plainRows[2].mailAllocations == nil)

pe:GetState().auctionCartPurchaseCredits = { [2589] = { baseline = 1, credit = 2 } }
local creditRows = pe:BuildAuctionCraftCartRows()
check("Pending purchase credit counts as have", creditRows[2].quantityOnCharacter == 3 and creditRows[2].quantityToBuy == 1,
	creditRows[2].quantityOnCharacter)
pe:GetState().auctionCartPurchaseCredits = nil

-- Live search aggregate
local commodityResults, itemResults = {}, {}
_G.C_AuctionHouse = {
	GetNumCommoditySearchResults = function() return #commodityResults end,
	GetCommoditySearchResultInfo = function(_, index) return commodityResults[index] end,
	MakeItemKey = function(itemID, itemLevel, itemSuffix, petID)
		return { itemID = itemID, itemLevel = itemLevel, itemSuffix = itemSuffix, battlePetSpeciesID = petID }
	end,
	GetNumItemSearchResults = function() return #itemResults end,
	GetItemSearchResultInfo = function(_, index) return itemResults[index] end,
}

commodityResults = { { quantity = 5, unitPrice = 100 }, { quantity = 10, unitPrice = 80 }, { unitPrice = 0 }, false }
local commodity = pe:GetLiveAuctionSearchAggregate(2589)
check("Commodity aggregate kind", commodity and commodity.kind == "commodity" and commodity.itemID == 2589)
check("Commodity min and max unit", commodity.minUnitPrice == 80 and commodity.maxUnitPrice == 100)
check("Commodity quantity sums listed rows", commodity.totalQuantity == 15, commodity.totalQuantity)
check("Commodity listing count is the result count", commodity.listingCount == 4, commodity.listingCount)
commodityResults = { { quantity = 5, unitPrice = 80, numOwnerItems = 5 }, { quantity = 10, unitPrice = 100, numOwnerItems = 4 } }
local ownTiers = pe:GetLiveAuctionSearchAggregate(2589).tiers
check("Commodity tiers leave out the player's own units", #ownTiers == 1 and ownTiers[1].unitPrice == 100 and ownTiers[1].quantity == 6)

commodityResults = { { quantity = 0, unitPrice = 7 } }
check("Commodity quantity is at least one", pe:GetLiveAuctionSearchAggregate(2589).totalQuantity == 1)

local function itemRow(itemLevel, quantity, buyout)
	return { itemKey = { itemID = 19019, itemLevel = itemLevel, itemSuffix = 0, battlePetSpeciesID = 0 },
		quantity = quantity, buyoutAmount = buyout }
end
commodityResults = { { quantity = 3 } }
itemResults = {
	itemRow(71, 1, 1000),
	itemRow(60, 1, 500),
	itemRow(60, 2, 901),
	itemRow(60, nil, nil),
	itemRow(80, 4, 0),
	{ quantity = 1, buyoutAmount = 1 },
}
local item = pe:GetLiveAuctionSearchAggregate(19019)
check("Unpriced commodity falls back to the item search", item and item.kind == "item" and item.itemID == 19019)
check("Unpriced variants are dropped", #item.variants == 2, #item.variants)
local v60, v71 = item.variants[1], item.variants[2]
check("Variants sort by item key", v60.key == "19019:60:0:0" and v71.key == "19019:71:0:0")
check("Variant unit price floors buyout per unit", v60.minUnitPrice == 450 and v60.maxUnitPrice == 500,
	tostring(v60.minUnitPrice) .. " " .. tostring(v60.maxUnitPrice))
check("Variant counts unpriced listings in its quantity", v60.totalQuantity == 4 and v60.listingCount == 3,
	v60.totalQuantity .. " " .. v60.listingCount)
check("Variant keeps its item key", v60.itemKey.itemLevel == 60)
check("Item aggregate cheapest and highest", item.cheapestUnitPrice == 450 and item.highestUnitPrice == 1000)
check("Item aggregate totals priced variants", item.totalQuantityAll == 5 and item.listingCountAll == 4,
	item.totalQuantityAll .. " " .. item.listingCountAll)

local narrowed = pe:GetLiveAuctionSearchAggregate(19019, { itemLevel = 71 })
check("Item key narrows to its variant", #narrowed.variants == 1 and narrowed.variants[1].key == "19019:71:0:0"
	and narrowed.cheapestUnitPrice == 1000 and narrowed.listingCountAll == 1)
local zero = pe:GetLiveAuctionSearchAggregate(19019, { itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
check("All-zero item key narrows nothing", #zero.variants == 2)
check("Item key without listings gives nothing", pe:GetLiveAuctionSearchAggregate(19019, { itemLevel = 80 }) == nil)

itemResults = {}
check("No results give nothing", pe:GetLiveAuctionSearchAggregate(19019) == nil)
check("Bad item ID gives nothing", pe:GetLiveAuctionSearchAggregate(0) == nil)

-- Pure parts
if AL then
	local merged = {}
	AL.MergeCartReagentLine(merged, { itemID = "5", quantityNeeded = 2,
		sources = { { orderID = 3 } } }, "WO: ", function(itemID) return "N" .. itemID end)
	AL.MergeCartReagentLine(merged, { itemID = 5, quantity = 1, estimatedUnitPrice = 40, priceSource = "p" }, nil)
	AL.MergeCartReagentLine(merged, { itemID = 5, quantity = 1, estimatedUnitPrice = 60 }, nil)
	AL.MergeCartReagentLine(merged, { quantity = 9 }, nil)
	local row = merged[5]
	check("Merge adds need per item", row.quantityNeeded == 4 and row.name == "N5")
	check("Merge keeps the lowest positive price", row.estimatedUnitPrice == 40 and row.estimatedPriceSource == "p")
	check("Merge names an order source", row.sources[1].recipeName == "WO: Order #3")
	check("Merge skips lines without an item", next(merged, next(merged)) == nil)

	local filtered = AL.FilterCartOrderReagentLine({ itemID = 9, estimatedUnitPrice = 3, priceSource = "x",
		sources = { { orderID = 1, quantity = 2 }, { orderID = 2, quantity = 5 } } }, { [1] = true })
	check("Order line keeps unmirrored need", filtered.quantityNeeded == 5 and filtered.quantity == 5
		and #filtered.sources == 1 and filtered.estimatedPriceSource == "x")
	check("Fully mirrored order line is dropped",
		AL.FilterCartOrderReagentLine({ itemID = 9, sources = { { orderID = 1, quantity = 2 } } }, { [1] = true }) == nil)

	local text, count = AL.CartSourceText({ { recipeName = "B" }, { orderID = 4 }, { recipeName = "B" }, {} })
	check("Source text is unique and sorted", text == "B, Order #4" and count == 2, text)
	check("No sources give a dash", select(1, AL.CartSourceText(nil)) == "—")

	local acc = { totalQuantity = 0 }
	AL.AddCommodityResult(acc, { quantity = 2, unitPrice = 30 })
	AL.AddCommodityResult(acc, { quantity = -1, unitPrice = 10 })
	check("Commodity fold", acc.totalQuantity == 2 and acc.minUnitPrice == 10 and acc.maxUnitPrice == 30)

	local groups = {}
	AL.AddItemResult(groups, "k", { itemKey = {}, quantity = 3, buyoutAmount = 10 })
	check("Item fold floors the unit price", groups.k.minUnitPrice == 3 and groups.k.totalQuantity == 3)
	local summaryOfGroups = AL.SummarizeItemVariants(groups)
	check("Variant summary", summaryOfGroups.totalQuantityAll == 3 and summaryOfGroups.cheapestUnitPrice == 3
		and #summaryOfGroups.variants == 1)
	check("Variant summary without prices is nothing", AL.SummarizeItemVariants({ x = { key = "x", totalQuantity = 1,
		listingCount = 1 } }) == nil)
end

-- Buyouts in the classic auction house
do
	local WON = "You won an auction for %s"
	check("Won message: the item name", AL.WonAuctionItemName("You won an auction for Heavy Leather", WON) == "Heavy Leather")
	check("Won message: another system message", AL.WonAuctionItemName("Your auction of Heavy Leather sold.", WON) == nil)
	check("Won message: text with pattern characters", AL.WonAuctionItemName("Won (auction): Fine Thread.", "Won (auction): %s.") == "Fine Thread")
	check("Won message: client without the text", AL.WonAuctionItemName("You won an auction for Heavy Leather", nil) == nil)

	local pending = {
		{ itemID = 1, name = "Refused", quantity = 5 },
		{ itemID = 2, name = "Heavy Leather", quantity = 20 },
		{ itemID = 2, name = "Heavy Leather", quantity = 7 },
	}
	local first = AL.TakeConfirmedBuyout(pending, "Heavy Leather")
	check("Confirmed buyout: the oldest of that item, with its stack size", first and first.quantity == 20)
	check("Confirmed buyout: an older one still waiting was refused and is dropped", #pending == 1 and pending[1].quantity == 7)
	check("Confirmed buyout: no bid of that item is waiting", AL.TakeConfirmedBuyout(pending, "Fine Thread") == nil and #pending == 1)
end

-- The row the buy key buys
do
	local pick = AL.PickBuyoutRow
	local listed = {
		{ buyout = 200, count = 1 }, { buyout = 288, count = 1 }, { buyout = 288, count = 1, own = true },
		{ buyout = 900, count = 1 }, { buyout = 0, count = 1 }, { buyout = 1000, count = 5 },
	}
	check("Buy row: the first row by default", pick(listed, nil) == 1)
	check("Buy row: the row the player picked", pick(listed, 2) == 2)
	check("Buy row: a picked row past the end takes the last one", pick({ listed[1], listed[2] }, 9) == 2)
	check("Buy row: the player's own auction is skipped for the nearest", pick(listed, 3) == 2)
	check("Buy row: a bid-only auction is skipped", pick(listed, 5, 300) == 6)
	check("Buy row: a stack is judged by its price per item", pick(listed, 6, 200) == 6)
	check("Buy row: over the max moves to the nearest row under it", pick(listed, 4, 300) == 2)
	local _, reason = pick(listed, 4, 100)
	check("Buy row: nothing under the max", reason == "over_max")
	local _, empty = pick({}, 1)
	check("Buy row: an empty list", empty == "empty")
end

-- Typed prices
do
	local parse = AL.ParseMoneyText
	check("Money text: silver", parse("6s") == 600)
	check("Money text: gold, silver and copper with spaces", parse("1g 20s 5c") == 12005)
	check("Money text: a bare number is gold", parse("2.5") == 25000)
	check("Money text: empty and unreadable", parse("") == nil and parse("six silver") == nil)
	check("Money text: written back", AL.MoneyText(25001) == "2g 50s 1c" and parse(AL.MoneyText(25001)) == 25001)
end

-- Cart items added by hand
do
	local merged = { [2772] = { name = "Iron Bar", quantityNeeded = 4, sources = {} } }
	AL.MergeCartExtras(merged, { [2772] = { quantity = 10, unitPrice = 90, reason = "Flips" }, [2840] = { quantity = 3, reason = "Price gaps" } },
		function(itemID) return "Item " .. itemID end)
	check("Cart extras: need adds to the queue's and the reason is a source", merged[2772].quantityNeeded == 14
		and merged[2772].estimatedUnitPrice == 90 and AL.CartSourceText(merged[2772].sources) == "Flips")
	check("Cart extras: an item only added by hand gets its own row", merged[2840].quantityNeeded == 3 and merged[2840].name == "Item 2840")
end

-- Auction cut accessor
do
	local cutSetting, measuredCut = "measured", { sales = 2 }
	pe.GetSetting = function(_, path, default) if path == "fees.auctionCut" then return cutSetting end return default end
	pe.LedgerMeasuredAuctionCut = function() return measuredCut end
	check("Cut: default until enough sales are collected", pe:GetAuctionCut() == 0.05 and pe:DescribeAuctionCut() == "5%, not measured yet")
	measuredCut = { cut = 0.048, sales = 9 }
	check("Cut: measured share is used and named", pe:GetAuctionCut() == 0.048 and pe:DescribeAuctionCut() == "4.8%, measured")
	cutSetting = 10
	check("Cut: a fixed setting wins over the measurement", pe:GetAuctionCut() == 0.1 and pe:DescribeAuctionCut() == "10%")
	pe.LedgerMeasuredAuctionCut, cutSetting = nil, "measured"
	check("Cut: works without the ledger module", pe:GetAuctionCut() == 0.05)
end

-- Which scan runs when the auction house opens
do
	local limit = AL.FULL_SCAN_SUGGESTION_MIN_STALE
	local function plan(fullScanReady, suggestFullScan, staleBulkCount)
		return AL.PlanScanOnOpen({ fullScanReady = fullScanReady, suggestFullScan = suggestFullScan, staleBulkCount = staleBulkCount })
	end
	local many, few = plan(true, true, limit + 1), plan(true, true, limit)
	check("Scan on open: many stale prices wait for the ready full scan", many.queueBulk == false and many.highlightFullScan == true)
	check("Scan on open: a few stale prices are checked one by one", few.queueBulk == true and few.highlightFullScan == false)
	local onCooldown, switchedOff = plan(false, true, limit + 1), plan(true, false, limit + 1)
	check("Scan on open: on cooldown everything is checked one by one", onCooldown.queueBulk == true and onCooldown.highlightFullScan == false)
	check("Scan on open: with the suggestion off everything is checked one by one",
		switchedOff.queueBulk == true and switchedOff.highlightFullScan == false)
end

do
	local NOW, FRESH = 100000, AL.FULL_SCAN_PRICE_FRESH_SEC
	local function standsOut(status)
		status.now = NOW
		return AL.FullScanStandsOut(status)
	end
	check("Full scan stands out: before the first full scan", standsOut({ cooldown = 0 }) == true)
	check("Full scan stands out: prices older than an hour", standsOut({ cooldown = 0, lastFullScanAt = NOW - FRESH - 1 }) == true)
	check("Full scan stands out: prices left waiting for it",
		standsOut({ cooldown = 0, lastFullScanAt = NOW - 60, waiting = 3 }) == true)
	check("Full scan is plain: fresh prices, none waiting", standsOut({ cooldown = 0, lastFullScanAt = NOW - 60, waiting = 0 }) == false)
	check("Full scan is plain: on cooldown", standsOut({ cooldown = 30 }) == false)
	check("Full scan is plain: already running", standsOut({ active = true, cooldown = 0 }) == false)
end

do
	local function profitable(listing, cut)
		return AL.IsProfitablePost(listing, cut or 0.05)
	end
	check("Profitable post: no price is never profitable", profitable({ vendorSell = 10 }) == false)
	check("Profitable post: no other value, any price", profitable({ price = 100 }) == true)
	check("Profitable post: beats the vendor after the cut", profitable({ price = 100, vendorSell = 94 }) == true)
	check("Profitable post: the cut drops it under the vendor", profitable({ price = 100, vendorSell = 96 }) == false)
	check("Profitable post: below what was paid", profitable({ price = 100, paid = 98 }) == false)
	check("Profitable post: below the craft cost", profitable({ price = 100, vendorSell = 5, craftCost = 120 }) == false)
	check("Profitable post: a bigger cut counts", profitable({ price = 100, vendorSell = 90 }, 0.15) == false)
	local gain = AL.PostGain({ price = 1000, vendorSell = 50, paid = 400 }, 0.05)
	check("Post gain: price minus cut minus what was paid",
		gain.cut == 50 and gain.net == 950 and gain.basis == "paid" and gain.baseline == 400 and gain.gain == 550)
	local loss = AL.PostGain({ price = 100, craftCost = 200, vendorSell = 10 }, 0.05)
	check("Post gain: a loss against the craft cost", loss.basis == "craftCost" and loss.gain == -105)
	local plain = AL.PostGain({ price = 100 }, 0.05)
	check("Post gain: nothing to compare, only the cut", plain.basis == nil and plain.gain == 95)
	check("Post gain: no price, no gain", AL.PostGain({ vendorSell = 10 }, 0.05) == nil)
	check("Low price: at the share is low", AL.LowPriceRatio(35, 100, 0.35) == 0.35)
	check("Low price: above the share is fine", AL.LowPriceRatio(36, 100, 0.35) == nil)
	check("Low price: off at 0", AL.LowPriceRatio(1, 100, 0) == nil)
	check("Low price: no usual price, no warning", AL.LowPriceRatio(1, nil, 0.35) == nil)
	local market = AL.MarketPriceFromSteps
	check("Market price: a 1c bait under one 1g auction", market({ 1, 1, 10000, 1 }) == 10000)
	check("Market price: a 1c bait under 25s and 1g", market({ 1, 1, 2500, 1, 10000, 1 }) == 2500)
	check("Market price: several baits stay under the quarter mark",
		market({ 1, 1, 2, 1, 3, 1, 10000, 10 }) == 10000)
	check("Market price: a quarter up the units", market({ 90, 5, 100, 4, 110, 4, 200, 4 }) == 100)
	check("Market price: one step is not enough", market({ 100, 20 }) == nil)
	check("Market price: no steps", market(nil) == nil)
	local cluster = { 900, 1, 1000, 10, 10000, 20 } -- 10 at 10s, then 20 at 1g, above one cheapest
	check("Market price: a big cheap group is the market at a quarter", market(cluster, 0.25) == 1000)
	check("Market price: at half, the cheap group is too small", market(cluster, 0.5) == 10000)
end

-- Cart quantities: the bags count toward reagents, not toward shopping cart lines.
do
	local covered, toBuy, cost = AL.CartQuantities(10, 4, 100)
	check("Cart: buy what the bags lack", covered == 4 and toBuy == 6 and cost == 600)
	covered, toBuy, cost = AL.CartQuantities(2, 4, 100, 5)
	check("Cart: cart lines are bought on top of what is held", covered == 2 and toBuy == 5 and cost == 500)
end

check("AfterCut: the cut comes off", AL.AfterCut(1000, 0.05) == 950)
check("AfterCut: the default cut without a measured one", AL.AfterCut(1000) == 1000 * (1 - pe.DEFAULT_AUCTION_CUT))
check("AfterCut: no price gives nil", AL.AfterCut(nil, 0.05) == nil and AL.AfterCut(0, 0.05) == nil)

if failed > 0 then
	print(failed .. " test(s) failed")
	os.exit(1)
end
print("All auction logic tests passed")
