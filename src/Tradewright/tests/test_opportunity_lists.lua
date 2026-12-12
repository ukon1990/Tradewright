-- Run with: lua5.1 tests/test_opportunity_lists.lua (from Tradewright root)
-- The Flips and Price gaps lists go through every scanned item. They read the usual price, the
-- early one, sales a day and price steps from the market insights rows, where the build put them,
-- and look nothing up again per item.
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

local pe = { state = {}, GiveWay = function() end }
for _, path in ipairs({ "Tradewright/src/util/Tradewright_AuctionLogic.lua", "Tradewright/src/util/Tradewright_MarketSignals.lua",
	"Tradewright/src/util/Tradewright_FlipLogic.lua", "Tradewright_AuctionData/src/modules/Tradewright_Opportunities.lua" }) do
	local chunk, err = loadfile(repo .. "/" .. path)
	assert(chunk, err)
	chunk("Tradewright", pe)
end

local settings = { ["opportunities.fitBudget"] = false }
function pe:GetSetting(path, default)
	if settings[path] == nil then
		return default
	end
	return settings[path]
end
function pe:GetState() return self.state end
function pe:GetAuctionCut() return 0.05 end
function pe:InitAuctionDB() return { itemDepositPerUnit = {} } end
local lookups = 0
for _, name in ipairs({ "GetUsualPriceWithServer", "GetEarlyUsualPrice", "GetSellsPerDay", "GetPriceSteps" }) do
	pe[name] = function()
		lookups = lookups + 1
	end
end

local GOLD = 10000
local SELLS = { perDay = 30, confidence = "good", pairs = 8, source = "scans" }
local STEPS = { 2 * GOLD, 3, 2.1 * GOLD, 2, 5 * GOLD, 40 }
local insights = { builtAt = 1, byItemID = {
	-- Full usual price, listed at half of it: a flip.
	[1] = { storageKey = "k1", price = 5 * GOLD, usualPrice = { usual = 10 * GOLD, low = 9 * GOLD, high = 11 * GOLD, days = 7 },
		earlyUsualPrice = { usual = 10 * GOLD, days = 7 }, sells = SELLS },
	-- Only 3 days of prices: in the lists only with early rows allowed.
	[2] = { storageKey = "k2", price = 5 * GOLD, earlyUsualPrice = { usual = 10 * GOLD, low = 9 * GOLD, high = 11 * GOLD, days = 3 },
		sells = SELLS },
	-- One day is too few even for an early row.
	[3] = { storageKey = "k3", price = 5 * GOLD, earlyUsualPrice = { usual = 10 * GOLD, days = 1 }, sells = SELLS },
	-- A cheap price step under a big gap.
	[4] = { storageKey = "k4", price = 2 * GOLD, usualPrice = { usual = 5 * GOLD, low = 4.5 * GOLD, high = 5 * GOLD, days = 9 },
		sells = SELLS, steps = STEPS },
} }
function pe:GetMarketInsights() return insights end

local function funnelCount(funnel, key)
	for _, step in ipairs(funnel or {}) do
		if step.key == key then
			return step.count
		end
	end
end

local function ofItem(list, itemID)
	for _, entry in ipairs(list or {}) do
		if entry.itemID == itemID then
			return entry
		end
	end
end

local rows, _, funnel = pe:GetFlipRows()
check("Flips: items with a usual price", funnelCount(funnel, "usual") == 2, funnelCount(funnel, "usual"))
check("Flips: both cheap items are flips", #rows == 2 and ofItem(rows, 1) and ofItem(rows, 4))
check("Flips: price steps come from the row", ofItem(pe.state.flipCandidates, 4).steps == STEPS
	and ofItem(rows, 4).buyQty == 5)

local gapRows, _, gapFunnel = pe:GetGapRows()
check("Gaps: steps come from the row", funnelCount(gapFunnel, "steps") == 1 and funnelCount(gapFunnel, "known") == 1)
check("Gaps: the gap is found", gapRows[1] and gapRows[1].itemID == 4)

settings["opportunities.allowEarly"] = true
_, _, funnel = pe:GetFlipRows()
check("Early rows allowed: 2 to 4 days count", funnelCount(funnel, "usual") == 3, funnelCount(funnel, "usual"))
check("Early rows allowed: the item on 3 days is marked early", ofItem(pe.state.flipCandidates, 2).early == true)
check("Nothing was looked up again per item", lookups == 0, lookups)

check("One item: the usual price for the lists follows the same rule", pe:GetOpportunityUsual("k") == nil and lookups == 2)

-- With "Fit my gold" on, every refresh asks for each list: the fit is kept until the rows, the gold
-- the list may spend or the cart change.
settings["opportunities.fitBudget"] = true
_G.GetMoney = function() return 1000 * GOLD end
function pe:GetAuctionCartEffectiveHave() return 0 end
local fitted = pe:GetGapRows()
check("Fit: the price gap fits the gold", fitted[1] and fitted[1].itemID == 4 and pe:GetWholePlan("gaps") ~= nil)
check("Fit: kept while nothing changed", pe:GetGapRows() == fitted)
pe.state.auctionCartExtras = { [4] = { quantity = 3, unitPrice = 2 * GOLD } }
check("Fit: an item put in the cart is fitted again, left out", #pe:GetGapRows() == 0)
pe.state.auctionCartExtras, _G.GetMoney = nil, nil

if failed > 0 then
	print(failed .. " test(s) failed")
	os.exit(1)
end
print("All opportunity list checks passed")
