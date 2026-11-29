-- Run with: lua5.1 tests/test_slash_commands.lua (from Tradewright root)
-- Every /tw subcommand reaches its handler. Handlers are replaced by spies on the addon object.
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

_G.C_Timer = { After = function() end }
_G.GetBuildInfo = function() return "1.16.1", "1", "", 16001 end
_G.CreateFrame = function() return {} end
_G.GetServerTime = function() return 1700000000 end

local pe = {}
local function load(path)
	local chunk, err = loadfile(repo .. "/" .. path)
	assert(chunk, err)
	chunk("Tradewright", pe)
end
load("Tradewright/src/core/Tradewright.lua")
load("Tradewright/src/util/Tradewright_ForeverLogic.lua")
load("Tradewright/src/util/Tradewright_CoreHelpers.lua")
load("Tradewright/src/util/Tradewright_Util.lua")
load("Tradewright/src/util/Tradewright_JsonCodec.lua")
load("Tradewright/src/util/Tradewright_ItemInfo.lua")
load("Tradewright/src/core/Tradewright_Data.lua")
load("Tradewright/src/core/Tradewright_ProfessionSpecTree.lua")
load("Tradewright/src/core/Tradewright_ProfessionScan.lua")
load("Tradewright/src/core/Tradewright_ExportBuild.lua")
load("Tradewright/src/core/Tradewright_CopyBox.lua")
load("Tradewright/src/core/Tradewright_SlashCommands.lua")

local calls, messages, settings = {}, {}, {}
local function spy(name)
	pe[name] = function(_, ...)
		calls[#calls + 1] = { name = name, args = { ... } }
		return true
	end
end
local function reset()
	calls, messages = {}, {}
end
local function called(name, firstArg)
	for _, call in ipairs(calls) do
		if call.name == name and (firstArg == nil or call.args[1] == firstArg) then
			return true
		end
	end
	return false
end
local function printed(pattern)
	for _, message in ipairs(messages) do
		if message:find(pattern) then
			return true
		end
	end
	return false
end

pe.PrintMessage = function(_, message) messages[#messages + 1] = message end
pe.InitDB = function() end
pe.SetSetting = function(_, key, value) settings[key] = value end
pe.GetSetting = function(_, key, default)
	if settings[key] == nil then
		return default
	end
	return settings[key]
end
for _, name in ipairs({ "ToggleDashboard", "OpenDocumentationTab", "HandleGetStartedSlash", "StartScan",
	"ScanOpenProfession", "StartFullCharacterDump", "PrintStatus",
	"Export", "SetDebugEnabled", "ClearDebugLog", "QueueCraftEconomyAuctionRefresh", "QueueVisibleAuctionRefresh",
	"StartAuctionDump", "PressAuctionPostKey", "ToggleSalvageWindow" }) do
	spy(name)
end
pe.IsDebugEnabled = function() return false end
pe.BuildAuctionVisibleItemIDs = function() return { 1, 2 } end
pe.BuildAuctionInventoryRows = function() return { {}, {}, {} } end

-- Top-level commands
local TOP_LEVEL = {
	{ "", "ToggleDashboard" }, { "docs", "OpenDocumentationTab" }, { "documentation", "OpenDocumentationTab" },
	{ "scan", "StartScan" }, { "rescan", "ScanOpenProfession" }, { "status", "PrintStatus" }, { "SCAN", "StartScan" },
	{ "intro", "HandleGetStartedSlash" }, { "post", "PressAuctionPostKey" }, { "destroy", "ToggleSalvageWindow" },
}
for _, case in ipairs(TOP_LEVEL) do
	reset()
	pe:HandleSlash("  " .. case[1] .. " ")
	check("/tw " .. case[1] .. " -> " .. case[2], called(case[2]))
end
reset()
pe:HandleSlash("help")
check("/tw help prints the help lines", printed("^/tw opens the window"))
reset()
pe:HandleSlash("nonsense")
check("/tw nonsense prints unknown command", printed("^Unknown command"))

-- Export is off until switched on
for _, command in ipairs({ "export", "export account", "full", "dumpfull" }) do
	reset()
	pe:HandleSlash(command)
	check("/tw " .. command .. " is refused while export is off", #calls == 0 and printed("^Export is switched off"))
end
reset()
pe:HandleSlash("help")
check("/tw help hides export while it is off", not printed("^Export"))
reset()
pe:HandleSlash("dev export maybe")
check("/tw dev export <bad> prints usage", printed("^Usage: /tw dev export") and not pe:IsExportEnabled())
pe:HandleSlash("dev export on")
check("/tw dev export on switches export on", pe:IsExportEnabled())
reset()
pe:HandleSlash("help")
check("/tw help lists export while it is on", printed("^Export:"))
for _, command in ipairs({ "full", "dumpfull" }) do
	reset()
	pe:HandleSlash(command)
	check("/tw " .. command .. " -> StartFullCharacterDump while export is on", called("StartFullCharacterDump"))
end

-- Export
local EXPORTS = {
	{ "export", "character" }, { "export account", "account" }, { "export summary", "account_summary" },
	{ "export items", "inventory" }, { "export meta", "character_meta" }, { "export craftcosts", "crafting_costs" },
}
for _, case in ipairs(EXPORTS) do
	reset()
	pe:HandleSlash(case[1])
	check("/tw " .. case[1] .. " exports " .. case[2], called("Export", case[2]))
end
reset()
pe:HandleSlash("export profession_recipes  Tailoring ")
check("/tw export profession_recipes <name> passes the trimmed name",
	calls[1] and calls[1].args[1] == "profession_recipes" and calls[1].args[2] == "Tailoring")
reset()
pe:HandleSlash("export profession 197")
check("/tw export profession <id>", calls[1] and calls[1].args[1] == "profession" and calls[1].args[2] == "197")
reset()
pe:HandleSlash("export bogus")
check("/tw export bogus prints usage", printed("^Usage: /tw export") and #calls == 0)

-- Debug
local DEBUG = { { "debug on", true }, { "debug 1", true }, { "debug off", false }, { "debug false", false },
	{ "debug", true } }
for _, case in ipairs(DEBUG) do
	reset()
	pe:HandleSlash(case[1])
	check("/tw " .. case[1] .. " sets debug " .. tostring(case[2]), called("SetDebugEnabled", case[2]))
end
reset()
pe:HandleSlash("debug clear")
check("/tw debug clear clears the log", called("ClearDebugLog") and printed("cleared"))

-- Settings
local SETTINGS = {
	{ "spectree on", "capture.captureSpecializationTree", true, "^Specialization tree capture: on" },
	{ "specialization false", "capture.captureSpecializationTree", false, "^Specialization tree capture: off" },
	{ "recipeoutput 1", "capture.includeRecipeOutputItemData", true, "^Recipe output item API dump: on" },
	{ "rawoutput off", "capture.includeRecipeOutputItemData", false, "^Recipe output item API dump: off" },
	{ "invbatch 50.7", "capture.inventorySnapshotBatchSize", 50, "^Inventory snapshot batch size: 50" },
	{ "inventorybatch 0", "capture.inventorySnapshotBatchSize", 0, "^Inventory snapshot batch size: 0" },
}
for _, case in ipairs(SETTINGS) do
	reset()
	settings = {}
	pe:HandleSlash("settings " .. case[1])
	check("/tw settings " .. case[1], settings[case[2]] == case[3] and printed(case[4]), messages[1])
end
local SETTINGS_USAGE = {
	{ "spectree maybe", "^Usage: /tw settings spectree on|off$" },
	{ "recipeoutput", "^Usage: /tw settings recipeoutput on|off$" },
	{ "invbatch -1", "^Usage: /tw settings invbatch <n>" },
	{ "invbatch x", "^Usage: /tw settings invbatch <n>" },
	{ "", "^Usage: /tw settings spectree on|off | recipeoutput" },
	{ "bogus on", "^Usage: /tw settings spectree on|off | recipeoutput" },
}
for _, case in ipairs(SETTINGS_USAGE) do
	reset()
	settings = {}
	pe:HandleSlash("settings " .. case[1])
	check("/tw settings " .. case[1] .. " prints usage", printed(case[2]) and #messages == 1 and next(settings) == nil,
		messages[1])
end

-- Auction
reset()
pe:HandleSlash("auction")
check("/tw auction prints status", printed("^Auction data is on%. 3 items in the sell list%."))
reset()
pe:HandleSlash("ah status")
check("/tw ah status prints status", printed("^Auction data is on"))
reset()
pe:HandleSlash("auction disable")
check("/tw auction disable", settings["auction.enabled"] == false and printed("^Auction data switched off%."))
reset()
pe:HandleSlash("auction enable")
check("/tw auction enable", settings["auction.enabled"] == true and printed("^Auction data switched on%."))
reset()
pe:HandleSlash("auction refresh craft")
check("/tw auction refresh craft queues crafts", called("QueueCraftEconomyAuctionRefresh") and printed("^Checking craft prices"))
reset()
pe:HandleSlash("auction refresh")
check("/tw auction refresh queues visible items", called("QueueVisibleAuctionRefresh") and printed("^Checking the shown prices"))
reset()
pe:HandleSlash("auction dump full")
check("/tw auction dump full starts a full dump", called("StartAuctionDump", "full"))
reset()
pe:HandleSlash("auction dump")
check("/tw auction dump defaults to visible", called("StartAuctionDump", "visible"))
reset()
pe:HandleSlash("auction bogus")
check("/tw auction bogus prints usage", printed("^Usage: /tw auction") and #calls == 0)

-- Without the auction module loaded, refresh and dump fall through to the usage line.
pe.QueueCraftEconomyAuctionRefresh, pe.QueueVisibleAuctionRefresh, pe.StartAuctionDump = nil, nil, nil
for _, command in ipairs({ "auction refresh crafts", "auction refresh", "auction dump" }) do
	reset()
	pe:HandleSlash(command)
	check("/tw " .. command .. " without the module prints usage", printed("^Usage: /tw auction") and #messages == 1)
end

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All slash command checks passed")
