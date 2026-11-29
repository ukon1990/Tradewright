-- Run with: lua5.1 tests/test_salvage_queue_logic.lua (from Tradewright root)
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
local chunk, err = loadfile(root .. "/src/util/Tradewright_SalvageQueueLogic.lua")
assert(chunk, err)
chunk("Tradewright", pe)
local SQL = pe.SalvageQueueLogic

local BRACERS, WAND, GLOVES = 4000, 11288, 4060
local function noSkip() return nil end

do
	local queue = {}
	check("Add: a new item is added", SQL.Add(queue, BRACERS) and SQL.Add(queue, WAND))
	check("Add: an item is on the list once", SQL.Add(queue, BRACERS) == false and #queue == 2)
	SQL.Remove(queue, BRACERS)
	check("Remove: the item leaves, the order stays", #queue == 1 and queue[1] == WAND and not SQL.Has(queue, BRACERS))
end

-- Rows follow the list order, count every copy and drop what left the bags.
do
	local queue = { GLOVES, BRACERS, WAND }
	local slots = {
		{ bag = 0, slot = 3, itemID = BRACERS, count = 1 },
		{ bag = 1, slot = 7, itemID = GLOVES, count = 1 },
		{ bag = 2, slot = 1, itemID = GLOVES, count = 1 },
	}
	local rows = SQL.Rows(queue, slots, noSkip)
	check("Rows: in list order", #rows == 2 and rows[1].itemID == GLOVES and rows[2].itemID == BRACERS)
	check("Rows: copies are counted, the first slot is used", rows[1].count == 2 and rows[1].bag == 1 and rows[1].slot == 7)
	check("Rows: an item no longer in the bags leaves the list", #queue == 2 and not SQL.Has(queue, WAND))
end

-- The slot being disenchanted is locked: the next press takes another copy or the next item.
do
	local queue = { GLOVES, BRACERS }
	local slots = {
		{ bag = 1, slot = 7, itemID = GLOVES, count = 1, locked = true },
		{ bag = 0, slot = 3, itemID = BRACERS, count = 1 },
	}
	local rows = SQL.Rows(queue, slots, noSkip)
	check("Rows: a locked slot gives no target", rows[1].bag == nil and rows[1].count == 1)
	check("Next: skips the item being worked on", SQL.Next(rows).itemID == BRACERS)
end

-- Skipped items stay on the list, the button passes over them.
do
	local queue = { GLOVES, BRACERS }
	local slots = { { bag = 0, slot = 1, itemID = GLOVES }, { bag = 0, slot = 2, itemID = BRACERS } }
	local rows = SQL.Rows(queue, slots, function(itemID) return itemID == GLOVES and "protected" or nil end)
	check("Rows: the skip reason is kept", rows[1].skipped == "protected")
	check("Next: passes over a skipped item", SQL.Next(rows).itemID == BRACERS)
	check("Next: nothing when all are skipped", SQL.Next({ rows[1] }) == nil)
end

check("MacroText: cast, then pick the bag slot", SQL.MacroText("Disenchant", 2, 14) == "/cast Disenchant\n/use 2 14")

if failed > 0 then
	print(failed .. " salvage queue checks failed")
	os.exit(1)
end
print("All salvage queue checks passed")
