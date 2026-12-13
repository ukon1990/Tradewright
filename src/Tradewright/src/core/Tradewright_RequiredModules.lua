local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The main modules call into each other everywhere, so the pack works only with all of them loaded.
-- When the game leaves one out (turned off, or not installed), the pack stops at login and this box
-- says which module to turn on, instead of the others failing with errors on every call into it.

-- Older clients have the global functions instead of C_AddOns.
local isAddOnLoaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
local getAddOnInfo = C_AddOns and C_AddOns.GetAddOnInfo or GetAddOnInfo

-- Tradewright_Bags and Tradewright_Data are optional, so they are not listed.
local REQUIRED_MODULES = { "Tradewright_AuctionData", "Tradewright_Professions", "Tradewright_Inventory", "Tradewright_UI" }
local POPUP_NAME = "TRADEWRIGHT_MISSING_MODULES"
local MODULE_NAME_COLOR = "|cffffd100" -- the game's gold, so the names stand out from the white text

StaticPopupDialogs[POPUP_NAME] = {
	text = "%s",
	button1 = OKAY,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	showAlert = true,
	preferredIndex = 3,
}

-- The title the AddOns list shows, and why the game did not load the module ("DISABLED", "MISSING", ...).
local function describeModule(name)
	-- pcall: the check runs inside the login handler, which must not fail over a module that is not installed.
	local ok, _, title, _, _, reason = pcall(getAddOnInfo, name)
	if not ok then
		return name, nil
	end
	return title or name, reason
end

--- Titles of the required modules the player has to turn on (or install), or nil when all are loaded.
--- A module left out only because one it needs is off (a "DEP_" reason) loads by itself once that one
--- is on, so it is named only when nothing else explains the gap.
function Tradewright:FindMissingModules()
	local titles, waitingTitles = {}, {}
	for _, name in ipairs(REQUIRED_MODULES) do
		if not isAddOnLoaded(name) then
			local title, reason = describeModule(name)
			local list = tostring(reason or ""):find("^DEP_") and waitingTitles or titles
			list[#list + 1] = title
		end
	end
	if #titles > 0 then
		return titles
	end
	return #waitingTitles > 0 and waitingTitles or nil
end

function Tradewright:ShowMissingModulesBox()
	local names = {}
	for index, title in ipairs(self.missingModules or {}) do
		names[index] = MODULE_NAME_COLOR .. title .. "|r"
	end
	local request = #names == 1
		and L["It can't run without this module. Turn it on in the AddOns list of the game menu, then reload:"]
		or L["It can't run without these modules. Turn them on in the AddOns list of the game menu, then reload:"]
	local text = table.concat({
		string.format("|T%s:16:16|t %s", self.ADDON_ICON, L["Tradewright is paused"]),
		request,
		table.concat(names, "\n"),
		L["If one is not in the list, install Tradewright again."],
	}, "\n\n")
	StaticPopup_Show(POPUP_NAME, text)
end
