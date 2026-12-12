local _, Tradewright = ...

-- Small helpers every module shares. Pure Lua apart from ForEachBagSlot (C_Container) and
-- Colorize's theme lookup, so the offline tests can load this file with stubs.

-- Inside instances the client hands addons "secret" unit values (UnitGUID, UnitName). Comparing,
-- matching or storing one raises an error, so code that reads unit data checks it first. Clients
-- without issecretvalue never return secrets.
function Tradewright:IsSecret(value)
	return issecretvalue ~= nil and issecretvalue(value) == true
end

function Tradewright:Trim(text)
	if not text then
		return ""
	end
	return (string.gsub(tostring(text), "^%s*(.-)%s*$", "%1"))
end

--- `singular` when `count` is 1, else `plural` (default: `singular .. "s"`). Only the word, not the count.
function Tradewright:Plural(count, singular, plural)
	local L = self.L
	local word = tonumber(count) == 1 and singular or plural or (singular .. "s")
	return L and L[word] or word
end

local function colorChannel(value)
	return math.floor((tonumber(value) or 0) * 255)
end

--- `text` wrapped in a colour escape. `color` is a theme key ("warning"), an { r, g, b } table with
--- channels from 0 to 1 (theme entries, class and quality colours), or a hex string "rrggbb".
--- An unknown colour leaves the text as it is.
function Tradewright:Colorize(text, color)
	if type(color) == "string" then
		local themed = self.GetTheme and self:GetTheme()[color]
		if themed then
			color = themed
		elseif color:match("^%x%x%x%x%x%x$") then
			return "|cff" .. color .. tostring(text) .. "|r"
		end
	end
	if type(color) ~= "table" then
		return tostring(text)
	end
	return string.format("|cff%02x%02x%02x%s|r", colorChannel(color.r), colorChannel(color.g), colorChannel(color.b), tostring(text))
end

--- Probe an object whose shape differs between client builds (Blizzard frames, mixins). Calls each
--- of `methodNames` that exists (inside pcall, so a throwing method is skipped), then reads each of
--- `fieldNames`. `accept(value)` returns the value to use, or nil to keep looking; it may convert
--- (tonumber) and may return false. Returns nil when nothing was accepted or `object` is not a table.
function Tradewright:FirstValueFrom(object, methodNames, fieldNames, accept)
	if type(object) ~= "table" then
		return nil
	end
	for _, name in ipairs(methodNames or {}) do
		local method = object[name]
		if type(method) == "function" then
			local ok, value = pcall(method, object)
			if ok then
				value = accept(value)
				if value ~= nil then
					return value
				end
			end
		end
	end
	for _, name in ipairs(fieldNames or {}) do
		local value = accept(object[name])
		if value ~= nil then
			return value
		end
	end
	return nil
end

--- Call `fn(bag, slot, info)` for every slot of `bagIDs` (default: the carried bags, 0 to the last
--- bag index). `info` is C_Container.GetContainerItemInfo's table, nil for an empty slot. When `fn`
--- returns true the walk stops and this returns true.
function Tradewright:ForEachBagSlot(bagIDs, fn)
	if not (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo) then
		return false
	end
	if not bagIDs then
		bagIDs = {}
		for bag = 0, self:GetLastBagIndex() do
			bagIDs[#bagIDs + 1] = bag
		end
	end
	for _, bag in ipairs(bagIDs) do
		for slot = 1, tonumber(C_Container.GetContainerNumSlots(bag)) or 0 do
			if fn(bag, slot, C_Container.GetContainerItemInfo(bag, slot)) == true then
				return true
			end
		end
	end
	return false
end

-- Work waiting for things to go quiet, by key: `{ firstAt, timer, fn }`.
local quietWaits = {}

--- Runs `fn` once the calls stop: each call with the same `key` pushes it back `quietSec`, but it
--- runs no later than `maxWaitSec` after the first call it is waiting on. For refreshes that events
--- set off in a steady stream, such as a mill or a buy every second, where a plain debounce (which
--- only waits for a gap shorter than the stream's) would still run the whole refresh each time.
--- The latest `fn` is the one that runs.
function Tradewright:RunWhenQuiet(key, quietSec, maxWaitSec, fn)
	local now, wait = GetTime(), quietWaits[key]
	if wait then
		wait.timer:Cancel()
	else
		wait = { firstAt = now }
		quietWaits[key] = wait
	end
	wait.fn = fn
	local delay = math.max(0, math.min(quietSec, wait.firstAt + maxWaitSec - now))
	wait.timer = C_Timer.NewTimer(delay, function()
		quietWaits[key] = nil
		wait.fn()
	end)
end

-- Rows merged between two calls of `yield` in SortInSteps: a few hundred keep each step well under a
-- millisecond.
local MERGES_PER_STEP = 256

-- Merges the sorted runs job.from[first..middle-1] and job.from[middle..last] into job.into at the
-- same places. Takes the left row while the right one is not smaller, so equal rows keep their order.
local function mergeRuns(job, first, middle, last)
	local from, into, less = job.from, job.into, job.less
	local left, right = first, middle
	for out = first, last do
		if right > last or (left < middle and not less(from[right], from[left])) then
			into[out], left = from[left], left + 1
		else
			into[out], right = from[right], right + 1
		end
		job.merged = job.merged + 1
		if job.merged % MERGES_PER_STEP == 0 then
			job.yield()
		end
	end
end

--- Sorts `list` in place as table.sort(list, less) does, calling `yield` every few hundred rows, so
--- background work can sort thousands of rows over several frames: table.sort runs in C and cannot
--- pause. `less` should order every pair (ties broken); equal rows keep their order. Returns `list`.
function Tradewright.SortInSteps(list, less, yield)
	local count = #list
	local job = { from = list, into = {}, less = less, yield = yield, merged = 0 }
	local width = 1
	while width < count do
		for first = 1, count, 2 * width do
			mergeRuns(job, first, math.min(first + width, count + 1), math.min(first + 2 * width - 1, count))
		end
		job.from, job.into = job.into, job.from
		width = width * 2
	end
	if job.from ~= list then
		for index = 1, count do
			list[index] = job.from[index]
		end
	end
	return list
end

-- Time background work may take each frame, in milliseconds (a frame at 60 fps lasts about 16).
local BACKGROUND_BUDGET_MS = 4

local function clockMs()
	return debugprofilestop and debugprofilestop() or 0
end

-- With debug on (/tw debug on), one chat line per finished job: which background work holds frames up.
local function reportBackground(pe, label, stats)
	pe:DebugLog("Background", string.format("%s: %d frames, longest %.0f ms, %.0f ms in all", label or "work", stats.frames,
		stats.longest, stats.total))
end

--- Runs `work` as a coroutine from the next frame on, a few milliseconds each frame, so long work never
--- holds a frame up. `work` gives way by calling coroutine.yield, as often as it likes (once per item
--- is fine): it only pauses once the frame's time is used. `done(result)` gets what `work` returns, or
--- nil after an error, which goes to the game's error handler. Data can change between frames; work
--- that cares checks for it after each yield. `label` names the work in the debug line.
function Tradewright:RunInBackground(work, done, label)
	local routine = coroutine.create(work)
	local stats = { frames = 0, longest = 0, total = 0 }
	local function step()
		local started = clockMs()
		local ok, result, finished
		repeat
			ok, result = coroutine.resume(routine)
			finished = not ok or coroutine.status(routine) == "dead"
		until finished or clockMs() - started > BACKGROUND_BUDGET_MS
		if finished and done then
			done(ok and result or nil)
		end
		local spent = clockMs() - started
		stats.frames, stats.longest, stats.total = stats.frames + 1, math.max(stats.longest, spent), stats.total + spent
		if not finished then
			return C_Timer.After(0, step)
		end
		reportBackground(self, label, stats)
		if not ok then
			geterrorhandler()(result)
		end
	end
	C_Timer.After(0, step)
end
