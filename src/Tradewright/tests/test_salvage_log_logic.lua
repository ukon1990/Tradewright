-- Run with: lua5.1 tests/test_salvage_log_logic.lua (from Tradewright root)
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
local chunk, err = loadfile(root .. "/src/util/Tradewright_SalvageLogLogic.lua")
assert(chunk, err)
chunk("Tradewright", pe)
local SLL = pe.SalvageLogLogic

local DAY = 86400
local DUST, ESSENCE, BRACERS, ORE = 10940, 10938, 4000, 2770

local function entry(fields)
	local made = { t = 1000, a = "disenchant", id = BRACERS, n = 1, c = 1, r = { [DUST] = 4 } }
	for key, value in pairs(fields or {}) do
		made[key] = value
	end
	return made
end

local function prices(byItem)
	return function(itemID) return byItem[itemID] end
end

-- Prices are whole copper, and an item without a price stays out.
do
	local made = entry({ r = { [DUST] = 4, [ESSENCE] = 1 } })
	SLL.Price(made, prices({ [BRACERS] = 214.4, [DUST] = 241.6 }), 900)
	check("Price: copper is rounded to whole numbers", made.w == 214 and made.p[DUST] == 242)
	check("Price: an item with no price has none", made.p[ESSENCE] == nil and made.pt == 900)
	local worth = SLL.Worth(made)
	check("Worth: profit is what came out less what went in", worth.gotWorth == 968 and worth.itemWorth == 214
		and worth.profit == 754 and worth.unpriced == 1)
end

-- A nearer scan replaces the prices, before or after the destroy; a farther one does not.
do
	local made = entry({ t = 10000 })
	SLL.Price(made, prices({ [DUST] = 100 }), 10000 - 3600)
	check("Nearer: no scan yet takes any scan", SLL.IsNearer(entry(), 5))
	check("Nearer: a scan after the destroy that is closer counts", SLL.IsNearer(made, 10000 + 600))
	check("Nearer: a scan farther off does not", not SLL.IsNearer(made, 10000 + 7200) and not SLL.IsNearer(made, 10000 - 3600))
	local log = { made, entry({ t = 100 }) }
	SLL.Price(log[2], prices({ [DUST] = 50 }), 100)
	local changed = SLL.Reprice(log, 10000 + 600, prices({ [DUST] = 300 }))
	check("Reprice: only the entries the scan is nearer to change", changed == 1 and made.p[DUST] == 300
		and made.pt == 10600 and log[2].p[DUST] == 50)
end

-- The log keeps KEEP_DAYS and at most MAX_ENTRIES, dropping the oldest.
do
	local now = 400 * DAY
	local log = { entry({ t = now - 200 * DAY }), entry({ t = now - DAY }) }
	SLL.Add(log, entry({ t = now }), now)
	check("Prune: entries past the kept days go", #log == 2 and log[1].t == now - DAY and log[3] == nil)
	local full = {}
	for index = 1, SLL.MAX_ENTRIES do
		full[index] = entry({ t = now + index })
	end
	SLL.Add(full, entry({ t = now + SLL.MAX_ENTRIES + 1 }), now)
	check("Prune: the oldest goes past the entry limit", #full == SLL.MAX_ENTRIES and full[1].t == now + 2)
end

-- Filter, totals and the per-item rows.
do
	local log = {
		entry({ t = 100, w = 200, p = { [DUST] = 100 } }),
		entry({ t = 200, w = 500, p = { [DUST] = 100 } }),
		entry({ t = 300, a = "prospect", id = ORE, n = 10, c = 2, w = 10, r = { [DUST] = 3 }, p = { [DUST] = 100 } }),
	}
	local recent = SLL.Filter(log, nil, 150)
	check("Filter: newest first, older than since left out", #recent == 2 and recent[1].t == 300 and recent[2].t == 200)
	check("Filter: by action", #SLL.Filter(log, "disenchant") == 2)
	local summary = SLL.Summarize(log)
	check("Summarize: casts and profit add up", summary.casts == 4 and summary.castsByAction.prospect == 2
		and summary.profit == (400 - 200) + (400 - 500) + (300 - 100), summary.profit)
	check("Summarize: losses and different items", summary.losses == 1 and summary.differentItems == 2)
	local rows = SLL.ByItem(SLL.Filter(log))
	local bracers = rows[1].itemID == BRACERS and rows[1] or rows[2]
	check("ByItem: one row per item", #rows == 2 and bracers.casts == 2 and bracers.items == 2)
	check("ByItem: best, worst and profit each", bracers.best == 200 and bracers.worst == -100 and bracers.profitEach == 50)
	check("ByItem: received items and the entries they came in", bracers.received[DUST] == 8 and bracers.castsWith[DUST] == 2)
	check("ByItem: entries oldest first", bracers.entries[1].t == 100 and bracers.entries[2].t == 200)
end

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All salvage log checks passed")
