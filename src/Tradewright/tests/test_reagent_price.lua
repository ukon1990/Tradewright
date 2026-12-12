-- Run with: lua5.1 tests/test_reagent_price.lua (from Tradewright root)
-- GetReagentUnitPrice: the one rule every craft cost prices a reagent by.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."

local failed = 0
local function check(name, cond)
	print((cond and "OK  " or "FAIL ") .. name)
	failed = failed + (cond and 0 or 1)
end

local pe = {}
assert(loadfile(root .. "/src/util/Tradewright_MaterialLogic.lua"))("Tradewright", pe)
assert(loadfile(root .. "/../Tradewright_Professions/src/modules/Tradewright_MaterialSource.lua"))("Tradewright_Professions", pe)

local THREAD, ORE = 14341, 2770
local market, paid, vendor, settings = { [THREAD] = 4300, [ORE] = 100 }, {}, { [THREAD] = 5000 }, {}
local state = {}
function pe:GetState() return state end
function pe:GetSetting(key, default) if settings[key] ~= nil then return settings[key] end return default end
function pe:GetMarketEstimateCopper(itemID) return market[itemID], "AH" end
function pe:LedgerAverageUnitBuyCopper(itemID) return paid[itemID] end
function pe:GetVendorUnitPrice(itemID) return vendor[itemID] end
function pe:IsCooldownRecipe() return false end

local price, source = pe:GetReagentUnitPrice(THREAD)
check("The auction house when it is cheaper than the vendor", price == 4300 and source == "AH")
market[THREAD] = 6000
price, source = pe:GetReagentUnitPrice(THREAD)
check("The vendor when it is cheaper", price == 5000 and source == "Vendor")
market[THREAD] = 5000
check("A tie goes to the vendor", select(2, pe:GetReagentUnitPrice(THREAD)) == "Vendor")
paid[ORE] = 80
price, source = pe:GetReagentUnitPrice(ORE)
check("What you paid comes before the market", price == 80 and source == "Ledger")
check("Unless the market is asked for", pe:GetReagentUnitPrice(ORE, { costBasis = "market" }) == 100)
check("A recipe's own vendor price comes first", select(2, pe:GetReagentUnitPrice(ORE, { vendorPrice = 90 })) == "Vendor")
check("Nothing prices it: nil", pe:GetReagentUnitPrice(999) == nil)

if failed > 0 then
	print(failed .. " reagent price check(s) failed")
	os.exit(1)
end
print("All reagent price checks passed")
