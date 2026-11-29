-- Run with: lua5.1 tests/test_run_when_quiet.lua (from Tradewright root)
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

-- A clock and timers the test moves by hand.
local now, timers = 0, {}
_G.GetTime = function() return now end
_G.C_Timer = {
	NewTimer = function(delay, callback)
		local timer = { at = now + delay, callback = callback }
		function timer:Cancel() self.cancelled = true end
		timers[#timers + 1] = timer
		return timer
	end,
}
local function advance(to)
	now = to
	for _, timer in ipairs(timers) do
		if not timer.cancelled and not timer.done and timer.at <= now then
			timer.done = true
			timer.callback()
		end
	end
end

local pe = {}
local chunk, err = loadfile(root .. "/src/util/Tradewright_CoreHelpers.lua")
assert(chunk, err)
chunk("Tradewright", pe)

local runs = 0
local function refresh() runs = runs + 1 end

-- A burst runs once, after it ends.
pe:RunWhenQuiet("burst", 1, 5, refresh)
advance(0.3)
pe:RunWhenQuiet("burst", 1, 5, refresh)
advance(1.0)
check("RunWhenQuiet: waits while calls keep coming", runs == 0)
advance(1.3)
check("RunWhenQuiet: runs once when the calls stop", runs == 1)

-- A steady stream (a call every 0.8 s, under the quiet time) still runs by the max wait.
runs, now, timers = 0, 10, {}
for step = 0, 7 do
	advance(10 + step * 0.8)
	pe:RunWhenQuiet("stream", 1, 5, refresh)
end
check("RunWhenQuiet: a steady stream runs by the max wait", runs == 1, runs)
advance(20)
check("RunWhenQuiet: the calls after it run once more", runs == 2, runs)

-- Keys wait on their own.
runs, now, timers = 0, 30, {}
pe:RunWhenQuiet("a", 1, 5, refresh)
pe:RunWhenQuiet("b", 1, 5, refresh)
advance(31)
check("RunWhenQuiet: each key runs on its own", runs == 2)

if failed > 0 then
	print(failed .. " run-when-quiet checks failed")
	os.exit(1)
end
print("All run-when-quiet checks passed")
