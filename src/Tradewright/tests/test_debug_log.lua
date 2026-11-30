-- Run with: lua5.1 tests/test_debug_log.lua (from Tradewright root)
-- The event debug line names secret arguments (retail) instead of measuring them, which the game refuses.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."
local addons = root .. "/.."

local failed = 0
local function check(name, cond, detail)
	if cond then
		print("OK  " .. name)
	else
		failed = failed + 1
		print("FAIL " .. name .. (detail and (" — " .. tostring(detail)) or ""))
	end
end

local SECRET = "secret-unit-name"
rawset(_G, "issecretvalue", function(value) return value == SECRET end)

local pe = {}
for _, path in ipairs({ "Tradewright/src/util/Tradewright_CoreHelpers.lua", "Tradewright_Professions/src/modules/Tradewright_Debug.lua" }) do
	assert(loadfile(addons .. "/" .. path))("Tradewright", pe)
end

local line = pe:DebugSerializeEventArgs("player", SECRET, nil, 42)
check("A secret argument is only named", line == "[1]=player [2]=<secret> [3]=nil [4]=42", line)
local tableLine = pe:DebugSerializeEventArgs({ name = SECRET })
check("A secret value inside a table argument is only named", tableLine:find("name=<secret>", 1, true) ~= nil, tableLine)
check("No arguments", pe:DebugSerializeEventArgs() == "(no args)")

if failed > 0 then
	print(failed .. " test(s) failed")
	os.exit(1)
end
print("All debug log tests passed")
