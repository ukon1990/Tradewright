-- Run with: lua5.1 tests/test_daily_pack.lua (from Tradewright root)
-- One item's daily prices packed into one string: what comes back, cutting old days, adding new
-- ones and folding old days into weeks.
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
assert(loadfile(root .. "/src/util/Tradewright_DailyPackLogic.lua"))("Tradewright", pe)
local DP = pe.DailyPackLogic
local DAY = 86400
local MONDAY = DP.WeekStart(20000 * DAY)

local function sameDays(left, right)
	for day, entry in pairs(left) do
		local other = right[day]
		if not other then
			return false, "missing day " .. day
		end
		for field, value in pairs(entry) do
			if other[field] ~= value then
				return false, string.format("day %d field %s: %s ~= %s", day, field, tostring(value), tostring(other[field]))
			end
		end
		for field in pairs(other) do
			if entry[field] == nil then
				return false, string.format("day %d gained field %s", day, field)
			end
		end
	end
	for day in pairs(right) do
		if not left[day] then
			return false, "extra day " .. day
		end
	end
	return true
end

-- What comes back
local days = {
	[MONDAY + 9 * DAY] = { p = 1500, lo = 1400, hi = 1700, q = 20, n = 3, s = 4.5, g = 23.75, c = 2 },
	[MONDAY + 2 * DAY] = { p = 99999990000, lo = 99999990000, hi = 99999990000, q = 1, n = 1 }, -- the gold cap
	[MONDAY] = { s = 2, g = 12, c = 1 }, -- sold units only, no price that day
}
local text = DP.Pack(days)
check("Pack: one string for all days", type(text) == "string" and select(2, text:gsub(";", "")) == 2)
check("Pack: days come back the same, decimals and the gold cap included", sameDays(days, DP.Unpack(text)))
check("Pack: one day", sameDays({ [MONDAY] = { p = 7 } }, DP.Unpack(DP.Pack({ [MONDAY] = { p = 7 } }))))
check("Pack: no days is no string", DP.Pack({}) == nil and next(DP.Unpack(nil)) == nil)
check("Pack: a day key saved as text is read as a day", sameDays({ [MONDAY] = { p = 9 } },
	DP.Unpack(DP.Pack({ [tostring(MONDAY)] = { p = 9 } }))))
check("Pack: a low equal to the price stays a low", DP.Unpack(DP.Pack({ [MONDAY] = { p = 5, lo = 5 } }))[MONDAY].lo == 5
	and DP.Unpack(DP.Pack({ [MONDAY] = { p = 5 } }))[MONDAY].lo == nil)
check("Pack: newest and oldest day", DP.NewestDay(text) == MONDAY + 9 * DAY and DP.OldestDay(text) == MONDAY)

-- The Windows client reads a number in another base through C's strtoul, which is 32 bits there:
-- every number past 2^32 - 1 comes back as 2^32 - 1. Packed prices must not depend on it.
local realTonumber = tonumber
_G.tonumber = function(value, base)
	local n = realTonumber(value, base)
	if base and base ~= 10 and n and n > 4294967295 then
		return 4294967295
	end
	return n
end
check("Pack: the gold cap comes back the same on the Windows client", sameDays(days, DP.Unpack(text)))
_G.tonumber = realTonumber

-- Reading recent days, cutting old ones
local recent = DP.Unpack(text, MONDAY + 2 * DAY)
check("Unpack from a day: that day and newer only", recent[MONDAY + 9 * DAY] and recent[MONDAY + 2 * DAY] and not recent[MONDAY])
check("Unpack from after the newest day: nothing", next(DP.Unpack(text, MONDAY + 10 * DAY)) == nil)
local cut = DP.Unpack(DP.DropBefore(text, MONDAY + DAY))
check("Drop before: older days go, newer stay", cut[MONDAY] == nil and cut[MONDAY + 2 * DAY] and cut[MONDAY + 9 * DAY])
check("Drop before: nothing left is no string", DP.DropBefore(text, MONDAY + 20 * DAY) == nil)
check("Drop before: nothing older keeps the string", DP.DropBefore(text, MONDAY) == text)

-- Adding days
local added = DP.AddDays(text, { [MONDAY + 10 * DAY] = { p = 1600 } })
check("Add: a newer day goes in front", DP.NewestDay(added) == MONDAY + 10 * DAY and DP.Unpack(added)[MONDAY + 9 * DAY].p == 1500)
local merged = DP.Unpack(DP.AddDays(text, { [MONDAY] = { p = 300 } }))
check("Add: a day it has gets the new fields, keeping the others", merged[MONDAY].p == 300 and merged[MONDAY].s == 2)
check("Add: to nothing", DP.Unpack(DP.AddDays(nil, { [MONDAY] = { p = 1 } }))[MONDAY].p == 1)
check("Add: nothing to add", DP.AddDays(text, {}) == text)
check("Days, not weeks", table.concat(DP.DayStarts(text), ",") == table.concat({ MONDAY + 9 * DAY, MONDAY + 2 * DAY, MONDAY }, ","))

-- Folding weeks
local twoWeeks = {}
for offset = 0, 13 do
	twoWeeks[MONDAY + offset * DAY] = { p = 100 + offset, lo = 90, hi = 200 + offset, q = offset % 2 == 0 and 10 or 0, n = 1, s = 1, g = 2, c = 1 }
end
twoWeeks[MONDAY + 3 * DAY].lo = 50
local folded = DP.Unpack(DP.FoldWeeks(DP.Pack(twoWeeks), MONDAY + 7 * DAY))
local week = folded[MONDAY]
-- Weights are the listed quantity, at least 1: days 0, 2, 4, 6 weigh 10, days 1, 3, 5 weigh 1.
local expected = math.floor(((100 + 102 + 104 + 106) * 10 + (101 + 103 + 105)) / 43 + 0.5)
check("Fold: a week that ended becomes one entry", week and week.d == 7 and folded[MONDAY + DAY] == nil)
check("Fold: the week's price is averaged by listed quantity", week and week.p == expected, week and week.p)
-- The listed quantity is a stock level: a week keeps its average (40 over 7 days), the other counts their totals.
check("Fold: lowest low, highest high, average quantity, totals", week and week.lo == 50 and week.hi == 206 and week.q == 6
	and week.n == 7 and week.s == 7 and week.g == 14 and week.c == 7)
check("Fold: a week not over yet keeps its days", folded[MONDAY + 7 * DAY] and folded[MONDAY + 13 * DAY] and not folded[MONDAY + 7 * DAY].d)
local partWeek = DP.Unpack(DP.FoldWeeks(DP.Pack(twoWeeks), MONDAY + 10 * DAY))
check("Fold: only whole weeks before the line", partWeek[MONDAY].d == 7 and partWeek[MONDAY + 8 * DAY] and not partWeek[MONDAY + 7 * DAY].d)
local foldedText = DP.FoldWeeks(DP.Pack(twoWeeks), MONDAY + 14 * DAY)
check("Fold: twice changes nothing", DP.FoldWeeks(foldedText, MONDAY + 14 * DAY) == foldedText)
check("Fold: weeks are not days", #DP.DayStarts(foldedText) == 0)
local later = DP.AddDays(foldedText, { [MONDAY + 30 * DAY] = { p = 5 } })
check("Fold: days added after weeks stay days", DP.Unpack(later)[MONDAY + 30 * DAY].p == 5 and DP.Unpack(later)[MONDAY + 7 * DAY].d == 7)
check("Week start: a Monday", DP.WeekStart(MONDAY + 6 * DAY + 3600) == MONDAY and os.date("!%w", MONDAY) == "1")

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All daily pack checks passed")
