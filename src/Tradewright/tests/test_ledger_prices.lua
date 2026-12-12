-- Run with: lua5.1 tests/test_ledger_prices.lua (from Tradewright root)
-- The ledger's purchase and sale prices per item come from one summary of the events; they must
-- equal a walk over the events, and follow the ledger when it changes.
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

_G.time = function() return 1700000000 end

local pe = { state = {} }
for _, path in ipairs({ "Tradewright/src/util/Tradewright_FlipResultLogic.lua",
	"Tradewright_Inventory/src/modules/Tradewright_Ledger.lua" }) do
	local chunk, err = loadfile(repo .. "/" .. path)
	assert(chunk, err)
	chunk("Tradewright", pe)
end
function pe:GetState() return self.state end
function pe:GetCharacterKey() return "Me" end

local ORE, CLOTH = 2770, 2589
pe.db = { ledger = { events = {
	{ kind = "buy", itemID = ORE, quantity = 10, unitCopper = 100, ts = 1, characterKey = "Me" },
	{ kind = "buy", itemID = ORE, quantity = 5, unitCopper = 160, ts = 2, characterKey = "Alt" },
	-- Priced but no units: the last price, not the average.
	{ kind = "buy", itemID = ORE, quantity = 0, unitCopper = 90, ts = 3, characterKey = "Me" },
	-- No price: neither.
	{ kind = "buy", itemID = ORE, quantity = 3, ts = 4, characterKey = "Me" },
	{ kind = "sell", itemID = ORE, quantity = 2, unitCopper = 300, ts = 5, characterKey = "Me" },
	{ kind = "craft", itemID = ORE, quantity = 1, unitCopper = 50, ts = 6, characterKey = "Me" },
	{ kind = "buy", itemID = tostring(CLOTH), quantity = 4, unitCopper = 25, ts = 7, characterKey = "Me" },
	{ kind = "sell", itemName = "Linen Cloth", quantity = 1, unitCopper = 40, ts = 8, characterKey = "Me" },
} } }

-- The answer of a plain walk over the events, as the prices were read before the summary.
local function walk(kind, itemID, characterKey)
	local qty, total, n, lastUnit, lastAt = 0, 0, 0, nil, nil
	for _, e in ipairs(pe.db.ledger.events) do
		local u = tonumber(e.unitCopper)
		if e.kind == kind and tonumber(e.itemID) == itemID and not (characterKey and e.characterKey ~= characterKey)
			and u and u > 0 then
			local q = tonumber(e.quantity) or 0
			if q > 0 then
				qty, total, n = qty + q, total + q * u, n + 1
			end
			lastUnit, lastAt = u, tonumber(e.ts) or lastAt
		end
	end
	return { averageUnit = qty > 0 and total / qty or nil, observationCount = n, lastUnit = lastUnit, lastAt = lastAt }
end

local function same(a, b)
	return a.averageUnit == b.averageUnit and a.observationCount == b.observationCount
		and a.lastUnit == b.lastUnit and a.lastAt == b.lastAt
end

local function matchesWalk(itemID, characterKey)
	return same(pe:LedgerPurchaseStats(itemID, characterKey), walk("buy", itemID, characterKey))
		and same(pe:LedgerSaleStats(itemID, characterKey), walk("sell", itemID, characterKey))
end

local buy = pe:LedgerPurchaseStats(ORE)
check("Purchases: average over priced units", buy.averageUnit == 1800 / 15 and buy.observationCount == 2, buy.averageUnit)
check("Purchases: last priced one", buy.lastUnit == 90 and buy.lastAt == 3)
check("Every item and kind equals a walk over the events", matchesWalk(ORE) and matchesWalk(CLOTH) and matchesWalk(1))
check("A character's own equal a walk over theirs", matchesWalk(ORE, "Me") and matchesWalk(ORE, "Alt"))
local average, count = pe:LedgerAverageUnitSellCopper(ORE)
check("Average sale price and how many sales", average == 300 and count == 1)
average, count = pe:LedgerAverageUnitBuyCopper(1)
check("An item never bought has no price", average == nil and count == 0)
check("A text item id counts as its number", pe:LedgerPurchaseStats(CLOTH).averageUnit == 25)

pe:LedgerAppendEvent({ kind = "buy", itemID = ORE, quantity = 5, unitCopper = 220, ts = 9 })
check("A new purchase is in the next answer", pe:LedgerPurchaseStats(ORE).lastUnit == 220 and matchesWalk(ORE))

table.insert(pe.db.ledger.events, { kind = "sell", itemID = CLOTH, quantity = 1, unitCopper = 60, ts = 10 })
check("Events a restore added are in the next answer", pe:LedgerSaleStats(CLOTH).lastUnit == 60)

pe.db.ledger.itemIDsByName = { ["Linen Cloth"] = CLOTH }
pe:GetLedgerEvents()
check("A sale recorded by name counts once its id is known", pe:LedgerSaleStats(CLOTH).observationCount == 2
	and matchesWalk(CLOTH))

if failed > 0 then
	print(failed .. " test(s) failed")
	os.exit(1)
end
print("All ledger price checks passed")
