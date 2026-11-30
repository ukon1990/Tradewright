-- Run with: lua5.1 tests/test_item_history.lua (from Tradewright root)
-- Item price history is saved in whole copper: fractional averages each become a constant of their
-- own in the saved file, and too many of them stop the game from loading it.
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

local NOW = 1795400000
_G.time = function() return NOW end

local pe = { db = { itemHistory = {}, settings = {} } }
pe.InitDB = function() end
for _, path in ipairs({ "/Tradewright/src/util/Tradewright_SavedFormatLogic.lua", "/Tradewright/src/util/Tradewright_InventoryFormatLogic.lua",
	"/Tradewright_Inventory/src/modules/Tradewright_ItemAnalytics.lua" }) do
	assert(loadfile(repo .. path))("Tradewright", pe)
end

local HOUR = NOW - NOW % 3600
pe:RecordItemHistoryObservation(236, "crafting", 8722.111111, "replicate_full", NOW)
pe:RecordItemHistoryObservation(236, "crafting", 8059.7, "replicate_full", NOW)
local bucket = pe.db.itemHistory["236"].crafting.buckets[tostring(HOUR)]
check("History: prices are kept in whole copper", bucket.l == 8060 and bucket.n == 8060 and bucket.x == 8722 and bucket.s == 16782)
pe:RecordItemHistoryObservation(236, "crafting", 0.4, "replicate_full", NOW)
check("History: a price under half a copper is not recorded", bucket.c == 2)

pe.db.itemHistory["929"] = { market = { buckets = { [tostring(HOUR)] = { c = 1, s = 5, l = 5 } } }, crafting = { buckets = {
	[tostring(HOUR)] = { count = 3, sum = 19949.73214, last = 9849.875, min = 9849.875, max = 10099.857, source = "scan" },
}, latest = { value = 9849.875, at = NOW } } }
pe:CompactItemHistoryStorage()
local old = pe.db.itemHistory["929"].crafting.buckets[tostring(HOUR)]
check("History: saved buckets are rounded when compacted", old.s == 19950 and old.l == 9850 and old.n == 9850 and old.x == 10100
	and old.c == 3 and old.o == "scan")
check("History: the saved latest price is rounded too", pe.db.itemHistory["929"].crafting.latest.value == 9850)
check("History: market prices copied from scans are dropped", pe.db.itemHistory["929"].market == nil)
pe.db.itemHistory["930"] = { crafting = { buckets = {} }, quantity = { buckets = {}, latest = { value = 0, at = NOW },
	latestByChar = { ["Me-Realm"] = { b = 0, k = 0, w = 0, t = 0, a = NOW } } } }
pe.db.itemHistory["931"] = { crafting = { buckets = {} }, quantity = { buckets = {}, latest = { value = 2, at = NOW },
	latestByChar = { ["Me-Realm"] = { b = 2, k = 0, w = 0, t = 2, a = NOW } } } }
pe:CompactItemHistoryStorage()
check("History: an item no longer owned, with nothing saved, is dropped", pe.db.itemHistory["930"] == nil)
check("History: an owned item stays", pe.db.itemHistory["931"] ~= nil and pe.db.itemHistory["929"] ~= nil)

-- Market prices come from the auction history
pe.GetHistoryRangeCutoff = function() return nil end
pe.GetAuctionPriceSeries = function(_, itemID)
	return itemID == 929 and { { at = HOUR - 3600, avg = 100, last = 100 }, { at = HOUR, avg = 120, last = 130 } } or {}
end
local stats = pe:GetItemHistoryStats(929, "market", "7d")
check("History: market stats read the auction history", stats.latest == 130 and stats.latestAt == HOUR and stats.count == 2)

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All item history checks passed")
