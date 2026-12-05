local _, Tradewright = ...

--- One item's daily prices packed into one string. A saved file holds each different number once,
--- so a table per day cost the file several constants a day; one string costs one, whatever the
--- number of days it holds. No WoW API.
---
--- Entries are newest first, separated by ";". Each is "day,p,lo,hi,q,n,s,g,c,d":
---   day        days since 1970-01-01 (UTC); for a week, the Monday it starts on
---   p          the day's price; lo and hi as how far below and above p they are
---   q n s g c  listed quantity, scans, units sold, hours covered, scan pairs (see MarketSignals)
---   d          how many days a week holds; a day has none
--- Whole numbers are written in base 36, other numbers as "~" and their decimal text. A missing
--- field is empty, and empty fields at the end are left out. Entries need nothing from their
--- neighbours, so adding a day, cutting old days or folding weeks rewrites only those entries.
local DailyPackLogic = {}
Tradewright.DailyPackLogic = DailyPackLogic

local DAY = 24 * 3600
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
-- Fields after day, p, lo and hi, in their order in an entry.
local COUNT_FIELDS = { "q", "n", "s", "g", "c", "d" }
local FIRST_COUNT_FIELD = 5
local WEEK_DAYS_FIELD = 10
-- Counts a week adds up over its days. The listed quantity `q` is a stock level, so a week keeps
-- its average instead.
local WEEK_TOTAL_FIELDS = { "n", "s", "g", "c" }

local function toBase36(n)
	if n < 0 then
		return "-" .. toBase36(-n)
	end
	local digits = {}
	repeat
		local digit = n % 36
		digits[#digits + 1] = DIGITS:sub(digit + 1, digit + 1)
		n = (n - digit) / 36
	until n == 0
	return string.reverse(table.concat(digits))
end

local function encodeNumber(value)
	local n = tonumber(value)
	if not n then
		return ""
	end
	if n % 1 == 0 then
		return toBase36(n)
	end
	-- 17 significant digits read back as the same number.
	return "~" .. string.format("%.17g", n)
end

local DIGIT_VALUES = {}
for index = 1, #DIGITS do
	DIGIT_VALUES[DIGITS:byte(index)] = index - 1
end

-- Six base-36 digits stay below 2^31, so tonumber(text, 36) reads them right and fast. Longer
-- numbers are read digit by digit: tonumber goes through C's strtoul, which is 32 bits on the
-- Windows client and reads every number past 4 294 967 295 as that number, such as a price at
-- the gold cap.
local function fromBase36(text)
	if #text <= 6 then
		return tonumber(text, 36)
	end
	local n = 0
	for index = 1, #text do
		n = n * 36 + DIGIT_VALUES[text:byte(index)]
	end
	return n
end

local TILDE, MINUS = ("~"):byte(), ("-"):byte()

local function decodeNumber(text)
	if text == nil or text == "" then
		return nil
	end
	local first = text:byte(1)
	if first == TILDE then
		return tonumber(text:sub(2))
	end
	if first == MINUS then
		return -fromBase36(text:sub(2))
	end
	return fromBase36(text)
end

local function splitFields(text)
	local fields, count = {}, 0
	for field in (text .. ","):gmatch("([^,]*),") do
		count = count + 1
		fields[count] = field
	end
	return fields
end

-- lo and hi are kept as their distance from p, which is short; without p, as they are.
local function encodeNear(price, value, direction)
	if price and tonumber(value) then
		return encodeNumber((tonumber(value) - price) * direction)
	end
	return encodeNumber(value)
end

local function decodeNear(price, text, direction)
	local n = decodeNumber(text)
	if price and n then
		return price + n * direction
	end
	return n
end

local function encodeEntry(dayTs, entry)
	local price = tonumber(entry.p)
	local fields = { encodeNumber(math.floor(dayTs / DAY)), encodeNumber(price),
		encodeNear(price, entry.lo, -1), encodeNear(price, entry.hi, 1) }
	for index, name in ipairs(COUNT_FIELDS) do
		fields[FIRST_COUNT_FIELD - 1 + index] = encodeNumber(entry[name])
	end
	local last = #fields
	while last > 1 and fields[last] == "" do
		last = last - 1
	end
	return table.concat(fields, ",", 1, last)
end

-- All fields of an entry in one match, which is much faster than splitting it; missing fields at
-- the end come back empty.
local ENTRY_PATTERN = "^" .. string.rep("([^,]*),?", WEEK_DAYS_FIELD - 1) .. "([^,]*)$"

-- One table constructor with every field: filling an entry field by field makes Lua grow it
-- several times, which costs more than the decoding.
local function decodeEntry(text)
	local day, p, lo, hi, q, n, s, g, c, d = text:match(ENTRY_PATTERN)
	local price = decodeNumber(p)
	return decodeNumber(day) * DAY, {
		p = price, lo = decodeNear(price, lo, -1), hi = decodeNear(price, hi, 1),
		q = decodeNumber(q), n = decodeNumber(n), s = decodeNumber(s), g = decodeNumber(g), c = decodeNumber(c), d = decodeNumber(d),
	}
end

-- The day of the entry that starts at byte `start`, read without decoding the rest of it.
local function dayAt(text, start)
	local stop = text:find("[,;]", start)
	return decodeNumber(text:sub(start, (stop or 0) - 1)) * DAY
end

-- Byte where the entry holding byte `position` starts.
local function entryStartAt(text, position)
	while position > 1 and text:sub(position - 1, position - 1) ~= ";" do
		position = position - 1
	end
	return position
end

-- Byte where the first entry older than `dayTs` starts, or nil when every entry is as new or newer.
-- Entries are sorted newest first, so this halves the string until the boundary is found.
local function firstOlderEntry(text, dayTs)
	if not text or text == "" then
		return nil
	end
	local low, high, found = 1, #text, nil
	while low <= high do
		local start = entryStartAt(text, math.floor((low + high) / 2))
		if dayAt(text, start) < dayTs then
			found, high = start, start - 2
		else
			local nextSeparator = text:find(";", start, true)
			if not nextSeparator then
				break
			end
			low = nextSeparator + 1
		end
	end
	return found
end

local function sortedDaysNewestFirst(byDay)
	local days = {}
	for dayKey in pairs(byDay) do
		local dayTs = tonumber(dayKey)
		if dayTs then
			days[#days + 1] = dayTs
		end
	end
	table.sort(days, function(a, b) return a > b end)
	return days
end

-- Day keys came back as text from some older saved data; entries are keyed by number.
local function entryOf(byDay, dayTs)
	return byDay[dayTs] or byDay[tostring(dayTs)]
end

--- `{ [dayTs] = entry }` as one string, or nil when there are no days.
function DailyPackLogic.Pack(byDay)
	local entries = {}
	for _, dayTs in ipairs(sortedDaysNewestFirst(byDay or {})) do
		local entry = entryOf(byDay, dayTs)
		if type(entry) == "table" then
			entries[#entries + 1] = encodeEntry(dayTs, entry)
		end
	end
	return #entries > 0 and table.concat(entries, ";") or nil
end

--- The days of a packed string as `{ [dayTs] = entry }`; with `fromTs`, only those from then on.
--- Entries are newest first, so decoding stops at the first one older than `fromTs`.
function DailyPackLogic.Unpack(text, fromTs)
	local byDay = {}
	for entryText in ((text or "") .. ";"):gmatch("([^;]+);") do
		local dayTs, entry = decodeEntry(entryText)
		if fromTs and dayTs < fromTs then
			break
		end
		byDay[dayTs] = entry
	end
	return byDay
end

--- The day of the newest entry, or nil.
function DailyPackLogic.NewestDay(text)
	if not text or text == "" then
		return nil
	end
	return dayAt(text, 1)
end

--- The day of the oldest entry, or nil.
function DailyPackLogic.OldestDay(text)
	if not text or text == "" then
		return nil
	end
	return dayAt(text, entryStartAt(text, #text))
end

local function allNewerThan(byDay, newest)
	for dayKey in pairs(byDay) do
		if newest and (tonumber(dayKey) or 0) <= newest then
			return false
		end
	end
	return true
end

--- Adds `byDay` to a packed string. Days newer than any in it go in front; a day it already has
--- gets the new fields added to it (the rare case, so the whole string is rebuilt then).
function DailyPackLogic.AddDays(text, byDay)
	byDay = byDay or {}
	if allNewerThan(byDay, DailyPackLogic.NewestDay(text)) then
		local added = DailyPackLogic.Pack(byDay)
		if not added then
			return text
		end
		return (text and text ~= "") and (added .. ";" .. text) or added
	end
	local merged = DailyPackLogic.Unpack(text)
	for dayKey, fields in pairs(byDay) do
		local dayTs = tonumber(dayKey)
		merged[dayTs] = merged[dayTs] or {}
		for field, value in pairs(fields) do
			merged[dayTs][field] = value
		end
	end
	return DailyPackLogic.Pack(merged)
end

--- The packed string without entries older than `cutoffTs`; nil when nothing is left.
function DailyPackLogic.DropBefore(text, cutoffTs)
	local cut = firstOlderEntry(text, cutoffTs)
	if not cut then
		return text
	end
	if cut <= 1 then
		return nil
	end
	return text:sub(1, cut - 2)
end

--- Start (UTC) of the Monday on or before `ts`. 1970-01-01 was a Thursday.
function DailyPackLogic.WeekStart(ts)
	local dayIndex = math.floor((tonumber(ts) or 0) / DAY)
	return (dayIndex - (dayIndex + 3) % 7) * DAY
end

-- A day's price into its week, weighted by the day's listed quantity (at least 1).
local function addPriceToWeek(week, entry, quantity)
	local price = tonumber(entry.p)
	if not price then
		return
	end
	local weight = math.max(1, quantity)
	week.priceTotal, week.weightTotal = week.priceTotal + price * weight, week.weightTotal + weight
	week.lo = math.min(week.lo or price, tonumber(entry.lo) or price)
	week.hi = math.max(week.hi or price, tonumber(entry.hi) or price)
end

local function addToWeek(week, entry)
	local quantity = tonumber(entry.q) or 0
	week.quantityTotal = week.quantityTotal + quantity
	addPriceToWeek(week, entry, quantity)
	for _, name in ipairs(WEEK_TOTAL_FIELDS) do
		if entry[name] then
			week[name] = (week[name] or 0) + entry[name]
		end
	end
	week.d = week.d + 1
end

local function finishWeek(week)
	if week.weightTotal > 0 then
		week.p = math.floor(week.priceTotal / week.weightTotal + 0.5)
	end
	week.q = math.floor(week.quantityTotal / week.d + 0.5)
	week.priceTotal, week.weightTotal, week.quantityTotal = nil, nil, nil
	return week
end

-- Decodes the day entries from byte `start` on until the first week or the end. Returns the
-- days grouped by week start and the byte where the rest begins (nil when the string ends).
local function daysUntilFirstWeek(text, start)
	local weeks = {}
	while start and start <= #text do
		local separator = text:find(";", start, true)
		local dayTs, entry = decodeEntry(text:sub(start, (separator or 0) - 1))
		if entry.d then
			return weeks, start
		end
		local weekTs = DailyPackLogic.WeekStart(dayTs)
		weeks[weekTs] = weeks[weekTs] or { priceTotal = 0, weightTotal = 0, quantityTotal = 0, d = 0 }
		addToWeek(weeks[weekTs], entry)
		start = separator and separator + 1 or nil
	end
	return weeks, nil
end

--- Folds the days of every week that ended before `beforeTs` into one entry per week: the price
--- averaged by listed quantity, the lowest low, the highest high, the average listed quantity,
--- totals of the other counts, and in `d` the days it holds. A week is folded only once all its days are old enough, so no week is ever
--- folded twice.
function DailyPackLogic.FoldWeeks(text, beforeTs)
	local start = firstOlderEntry(text, DailyPackLogic.WeekStart(beforeTs))
	if not start then
		return text
	end
	local weeks, rest = daysUntilFirstWeek(text, start)
	if next(weeks) == nil then
		return text
	end
	for weekTs, week in pairs(weeks) do
		weeks[weekTs] = finishWeek(week)
	end
	local parts = {}
	if start > 1 then
		parts[#parts + 1] = text:sub(1, start - 2)
	end
	parts[#parts + 1] = DailyPackLogic.Pack(weeks)
	if rest then
		parts[#parts + 1] = text:sub(rest)
	end
	return table.concat(parts, ";")
end

--- The days (not weeks) in a packed string, newest first, as day starts.
function DailyPackLogic.DayStarts(text)
	local days, start = {}, 1
	while text and start <= #text do
		local separator = text:find(";", start, true)
		local fields = splitFields(text:sub(start, (separator or 0) - 1))
		if (fields[WEEK_DAYS_FIELD] or "") == "" then
			days[#days + 1] = decodeNumber(fields[1]) * DAY
		end
		start = separator and separator + 1 or #text + 1
	end
	return days
end

return DailyPackLogic
