-- Run with: lua5.1 tests/test_core_helpers.lua (from Tradewright root)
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

_G.GetBuildInfo = function() return "1.16.1", "1", "", 16001 end
_G.CreateFrame = function() return {} end
local pe = {}
for _, path in ipairs({ "/src/core/Tradewright.lua", "/src/util/Tradewright_CoreHelpers.lua" }) do
	local chunk, err = loadfile(root .. path)
	assert(chunk, err)
	chunk("Tradewright", pe)
end

-- Trim
check("Trim: nil gives an empty string", pe:Trim(nil) == "")
check("Trim: empty string stays empty", pe:Trim("") == "")
check("Trim: only spaces gives empty", pe:Trim(" \t\n ") == "")
check("Trim: both ends trimmed, inner space kept", pe:Trim("  Linen  Cloth ") == "Linen  Cloth")
check("Trim: a number becomes its text", pe:Trim(42) == "42")

-- Plural
check("Plural: count 1 is singular", pe:Plural(1, "item") == "item")
check("Plural: count 0 is plural", pe:Plural(0, "item") == "items")
check("Plural: count 2 is plural", pe:Plural(2, "item") == "items")
check("Plural: irregular plural", pe:Plural(3, "entry", "entries") == "entries")
check("Plural: count given as text", pe:Plural("1", "mail") == "mail")
check("Plural: missing count is plural", pe:Plural(nil, "mail") == "mails")

-- Colorize
local theme = { warning = { r = 1, g = 0.5, b = 0 }, textMuted = { r = 0.6, g = 0.63, b = 0.67 } }
function pe:GetTheme() return theme end
check("Colorize: theme key", pe:Colorize("Low", "warning") == "|cffff7f00Low|r", pe:Colorize("Low", "warning"))
check("Colorize: colour table rounds channels down", pe:Colorize("x", theme.textMuted) == "|cff99a0aax|r", pe:Colorize("x", theme.textMuted))
check("Colorize: hex string", pe:Colorize("(you)", "33ff99") == "|cff33ff99(you)|r")
check("Colorize: number text", pe:Colorize(7, "warning") == "|cffff7f007|r")
check("Colorize: empty text keeps the escape", pe:Colorize("", "warning") == "|cffff7f00|r")
check("Colorize: unknown key leaves text plain", pe:Colorize("plain", "nope") == "plain")
check("Colorize: no colour leaves text plain", pe:Colorize("plain", nil) == "plain")

-- FirstValueFrom
local function positive(value)
	value = tonumber(value)
	return value and value > 0 and value or nil
end
local function booleanOnly(value)
	if type(value) == "boolean" then
		return value
	end
	return nil
end
local probe = {
	Throws = function() error("not ready") end,
	Zero = function() return 0 end,
	Good = function(self) return self.inner end,
	inner = "12",
	recipeID = 99,
	notAMethod = 5,
}
check("FirstValueFrom: a throwing method is skipped", pe:FirstValueFrom(probe, { "Throws", "Good" }, nil, positive) == 12)
check("FirstValueFrom: a rejected value is skipped", pe:FirstValueFrom(probe, { "Zero", "Good" }, nil, positive) == 12)
check("FirstValueFrom: missing methods fall through to fields",
	pe:FirstValueFrom(probe, { "Missing", "notAMethod", "Throws" }, { "missing", "recipeID" }, positive) == 99)
check("FirstValueFrom: methods win over fields", pe:FirstValueFrom(probe, { "Good" }, { "recipeID" }, positive) == 12)
check("FirstValueFrom: nothing accepted gives nil", pe:FirstValueFrom(probe, { "Zero" }, { "missing" }, positive) == nil)
check("FirstValueFrom: not a table gives nil", pe:FirstValueFrom(nil, { "Good" }, { "recipeID" }, positive) == nil)
check("FirstValueFrom: false is a found value",
	pe:FirstValueFrom({ IsOn = function() return false end, on = true }, { "IsOn" }, { "on" }, booleanOnly) == false)
check("FirstValueFrom: a non-boolean field is skipped",
	pe:FirstValueFrom({ a = "yes", b = true }, nil, { "a", "b" }, booleanOnly) == true)

-- ForEachBagSlot with a fake container API: bag 0 has 3 slots, bag 1 has 2, bag 2 none.
local contents = {
	[0] = { { itemID = 2589, stackCount = 5 }, nil, { itemID = 2592, stackCount = 1 } },
	[1] = { nil, { itemID = 2589, stackCount = 2 } },
}
local slotCounts = { [0] = 3, [1] = 2, [2] = 0 }
_G.C_Container = {
	GetContainerNumSlots = function(bag) return slotCounts[bag] end,
	GetContainerItemInfo = function(bag, slot) return contents[bag] and contents[bag][slot] end,
}
function pe:GetLastBagIndex() return 2 end

local visited, linen = {}, 0
pe:ForEachBagSlot(nil, function(bag, slot, info)
	visited[#visited + 1] = bag .. ":" .. slot
	if info and info.itemID == 2589 then
		linen = linen + info.stackCount
	end
end)
check("ForEachBagSlot: walks every carried slot, empty ones too", table.concat(visited, " ") == "0:1 0:2 0:3 1:1 1:2", table.concat(visited, " "))
check("ForEachBagSlot: counts add up over bags", linen == 7, linen)

visited = {}
pe:ForEachBagSlot({ 1 }, function(bag, slot) visited[#visited + 1] = bag .. ":" .. slot end)
check("ForEachBagSlot: only the given bags", table.concat(visited, " ") == "1:1 1:2")

visited = {}
local stopped = pe:ForEachBagSlot(nil, function(bag, slot, info)
	visited[#visited + 1] = bag .. ":" .. slot
	return info ~= nil and info.itemID == 2592
end)
check("ForEachBagSlot: returning true stops the walk", stopped == true and #visited == 3, #visited)

_G.C_Container = nil
local called = false
check("ForEachBagSlot: no container API walks nothing", pe:ForEachBagSlot(nil, function() called = true end) == false and not called)

-- IsSecret
check("IsSecret: client without secret values", pe:IsSecret("Creature-0-1") == false)
local SECRET = {}
_G.issecretvalue = function(value) return value == SECRET end
check("IsSecret: secret value", pe:IsSecret(SECRET) == true)
check("IsSecret: plain value", pe:IsSecret("Creature-0-1") == false)
check("IsSecret: nil", pe:IsSecret(nil) == false)
_G.issecretvalue = nil

-- SortInSteps: the same order as table.sort, pausing as it goes; equal rows keep their order.
do
	local list, seed = {}, 7
	for index = 1, 1000 do
		seed = (seed * 1103515245 + 12345) % 2147483648
		list[index] = { value = seed % 50, index = index }
	end
	local function less(a, b)
		return a.value < b.value
	end
	local expected = {}
	for index, row in ipairs(list) do
		expected[index] = row
	end
	table.sort(expected, function(a, b)
		return a.value < b.value or (a.value == b.value and a.index < b.index)
	end)
	local pauses = 0
	local sorted = pe.SortInSteps(list, less, function() pauses = pauses + 1 end)
	local same = sorted == list
	for index = 1, #expected do
		same = same and list[index] == expected[index]
	end
	check("SortInSteps: sorted in place, equal values in their first order", same)
	check("SortInSteps: pauses every few hundred rows", pauses >= 30 and pauses <= 50, pauses)
	check("SortInSteps: empty and single lists", #pe.SortInSteps({}, less, function() end) == 0
		and pe.SortInSteps({ 5 }, function(a, b) return a < b end, function() end)[1] == 5)
	local odd = pe.SortInSteps({ 3, 1, 2, 5, 4 }, function(a, b) return a < b end, function() end)
	check("SortInSteps: an odd count", table.concat(odd, ",") == "1,2,3,4,5", table.concat(odd, ","))
end

-- RunInBackground: frames are timers run by hand; each resume of the work costs 1 ms on the clock.
do
	local timers, clock = {}, 0
	_G.C_Timer = { After = function(_, callback) timers[#timers + 1] = callback end }
	_G.debugprofilestop = function() return clock end
	local function nextFrame()
		table.remove(timers, 1)()
	end
	local logged
	pe.DebugLog = function(_, category, text) logged = category .. " " .. text end
	local steps, result = 0, nil
	pe:RunInBackground(function()
		for _ = 1, 12 do
			steps = steps + 1
			clock = clock + 1
			pe.GiveWay()
		end
		return "done"
	end, function(value) result = value end, "Test work")
	check("Background: starts on the next frame", steps == 0 and #timers == 1)
	nextFrame()
	check("Background: GiveWay lets a frame stop once its 4 ms are used", steps == 5 and #timers == 1, steps)
	nextFrame()
	nextFrame()
	check("Background: done gets what the work returns", steps == 12 and result == "done" and #timers == 0)
	check("Background: the debug line names the work, its frames and longest frame",
		logged == "Background Test work: 3 frames, longest 5 ms, 12 ms in all", logged)
	pe.GiveWay()
	check("GiveWay: outside background work it does nothing", true)

	local reported
	_G.geterrorhandler = function() return function(message) reported = message end end
	result = "untouched"
	pe:RunInBackground(function() error("broken", 0) end, function(value) result = value end)
	nextFrame()
	check("Background: an error goes to the error handler", reported == "broken")
	check("Background: done gets nil after an error", result == nil)
	_G.C_Timer, _G.debugprofilestop, _G.geterrorhandler = nil, nil, nil
end

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All core helper checks passed")
