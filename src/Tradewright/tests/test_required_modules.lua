-- Run with: lua5.1 tests/test_required_modules.lua (from Tradewright root)
-- Which left-out modules the box names, and the box itself.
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

-- Module name -> true (loaded), or { title, reason } as the game's AddOns API reports it, or "error".
local modules = {}
_G.C_AddOns = {
	IsAddOnLoaded = function(name) return modules[name] == true end,
	GetAddOnInfo = function(name)
		local state = modules[name]
		if state == "error" then
			error("unknown addon " .. name)
		end
		return name, state.title, nil, false, state.reason
	end,
}
_G.OKAY = "Okay"
_G.StaticPopupDialogs = {}
local shown
_G.StaticPopup_Show = function(name, text)
	shown = { name = name, text = text }
end

local pe = { ADDON_ICON = "Interface\\AddOns\\Tradewright\\media\\logo" }
local chunk, err = loadfile(root .. "/src/core/Tradewright_RequiredModules.lua")
assert(chunk, err)
chunk("Tradewright", pe)

local function setModules(states)
	modules = {
		Tradewright_AuctionData = true, Tradewright_Professions = true, Tradewright_Inventory = true, Tradewright_UI = true,
	}
	for name, state in pairs(states) do
		modules[name] = state
	end
end

local function joined(list)
	return list and table.concat(list, ",") or "nil"
end

setModules({})
check("Nothing is missing when every module loaded", pe:FindMissingModules() == nil)

setModules({
	Tradewright_AuctionData = { title = "Tradewright Auction Data", reason = "DISABLED" },
	Tradewright_UI = { title = "Tradewright UI", reason = "DEP_DISABLED" },
})
check("Names the module turned off, not the one waiting for it",
	joined(pe:FindMissingModules()) == "Tradewright Auction Data", joined(pe:FindMissingModules()))

setModules({ Tradewright_Inventory = { reason = "MISSING" } })
check("A module that is not installed goes by its folder name",
	joined(pe:FindMissingModules()) == "Tradewright_Inventory", joined(pe:FindMissingModules()))

setModules({ Tradewright_UI = { title = "Tradewright UI", reason = "DEP_INTERFACE_VERSION" } })
check("Waiting modules are named when nothing else explains the gap",
	joined(pe:FindMissingModules()) == "Tradewright UI", joined(pe:FindMissingModules()))

setModules({ Tradewright_UI = "error" })
local ok, missing = pcall(pe.FindMissingModules, pe)
check("An error from the AddOns API does not break the check", ok and joined(missing) == "Tradewright_UI", missing)

check("The box has an Okay button and no timeout",
	StaticPopupDialogs.TRADEWRIGHT_MISSING_MODULES.button1 == "Okay" and StaticPopupDialogs.TRADEWRIGHT_MISSING_MODULES.timeout == 0)
pe.missingModules = { "Tradewright Auction Data" }
pe:ShowMissingModulesBox()
check("The box names the missing module and shows the icon", shown and shown.name == "TRADEWRIGHT_MISSING_MODULES"
	and shown.text:find("|cffffd100Tradewright Auction Data|r", 1, true) and shown.text:find(pe.ADDON_ICON, 1, true),
	shown and shown.text)
check("One missing module is asked for as one", shown.text:find("this module", 1, true) ~= nil, shown.text)
pe.missingModules = { "Tradewright Auction Data", "Tradewright UI" }
pe:ShowMissingModulesBox()
check("Several missing modules are asked for together", shown.text:find("these modules", 1, true) ~= nil, shown.text)

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All required module checks passed")
