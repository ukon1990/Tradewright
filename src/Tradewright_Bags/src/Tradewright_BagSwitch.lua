local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The on/off switch of the bag window. On: the game's bag frames are parked under a
-- hidden frame and the Tradewright window follows the game's bag functions, so the bag key,
-- merchants and mail keep driving the game's own open/close logic. This addon never calls those
-- functions itself. Off: the frames get their parents back. Nothing global is replaced, so
-- switching needs no reload.

-- What each of the game's bag functions does to the window; see BagLogic.WindowShownAfter.
local BAG_FUNCTIONS = {
	ToggleAllBags = "toggle", ToggleBackpack = "toggle", ToggleBag = "toggle",
	-- The controller's radial menu calls this one directly.
	ToggleBackpack_Combined = "toggle", ToggleBag_Combined = "toggle",
	OpenAllBags = "open", OpenBackpack = "open", OpenBag = "open",
	CloseAllBags = "close", CloseBackpack = "close", CloseBag = "close",
}

local hiddenParent
local originalParents = {}
local hooked, syncPending = false, false
local called = {} -- kinds of bag functions run since the last sync
local wasOpen = false -- whether a game bag was open at the last sync

local function gameBagFrames()
	local frames = {}
	if ContainerFrameCombinedBags then
		frames[#frames + 1] = ContainerFrameCombinedBags
	end
	-- ContainerFrame1 is the backpack, then one per bag and the reagent bag.
	for index = 1, (tonumber(NUM_TOTAL_BAG_FRAMES) or tonumber(NUM_BAG_FRAMES) or 4) + 1 do
		local frame = _G["ContainerFrame" .. index]
		if frame then
			frames[#frames + 1] = frame
		end
	end
	return frames
end

local function anyGameBagOpen()
	for _, frame in ipairs(gameBagFrames()) do
		if frame:IsShown() then
			return true
		end
	end
	return false
end

local function sync()
	syncPending = false
	local pe = Tradewright
	local isOpen = anyGameBagOpen()
	if pe:IsBagWindowEnabled() then
		local window = pe.ui.bagWindow
		pe:SetBagWindowShown(pe.BagLogic.WindowShownAfter(called, wasOpen, isOpen, window ~= nil and window:IsShown()))
	end
	called, wasOpen = {}, isOpen
end

-- One bag function often calls another; look once, after they have all run.
local function requestSync(kind)
	called[kind] = true
	if syncPending then
		return
	end
	syncPending = true
	C_Timer.After(0, sync)
end

local function installHooks()
	if hooked then
		return
	end
	hooked = true
	for name, kind in pairs(BAG_FUNCTIONS) do
		if type(_G[name]) == "function" then
			hooksecurefunc(name, function() requestSync(kind) end)
		end
	end
end

local function hideGameBags()
	hiddenParent = hiddenParent or CreateFrame("Frame")
	hiddenParent:Hide()
	for _, frame in ipairs(gameBagFrames()) do
		if frame:GetParent() ~= hiddenParent then
			originalParents[frame] = frame:GetParent()
			pcall(frame.SetParent, frame, hiddenParent)
		end
	end
end

local function showGameBags()
	for frame, parent in pairs(originalParents) do
		pcall(frame.SetParent, frame, parent)
	end
	originalParents = {}
end

function Tradewright:IsBagWindowEnabled()
	return self:GetSetting("bags.enabled", true) == true
end

--- Bring the game in line with the setting: park or restore the game's bag frames.
function Tradewright:ApplyBagTakeover()
	if self:IsBagWindowEnabled() then
		installHooks()
		hideGameBags()
		wasOpen = anyGameBagOpen()
		self:SetBagWindowShown(wasOpen)
	else
		showGameBags()
		self:SetBagWindowShown(false)
	end
	self:ApplyBankTakeover()
end

function Tradewright:SetBagWindowEnabled(enabled)
	self:SetSetting("bags.enabled", enabled and true or false)
	self:ApplyBagTakeover()
	self:PrintMessage(enabled and L["Tradewright bags are on."]
		or L["Tradewright bags are off: the game's bags open instead. /tw bags turns them back on."])
	if self.SettingsTab then
		self.SettingsTab:Refresh()
	end
end

--- The window was closed by its button, Escape or the controller. It also ends the bank session it
--- stood in for. The game's bags are left as they are: closing them from here would run the game's
--- bag code as addon code, and the actions it then starts (using an item, Pick Lock) get blocked.
--- The next press of the bag key flips the window back open (see BagLogic.WindowShownAfter).
function Tradewright:OnBagWindowClosed()
	self:CloseBagBank()
end

-- `/tw bags [on|off]`: Tradewright_Data.lua is at its size limit, so the command is added here.
local baseHandleSlash = Tradewright.HandleSlash
function Tradewright:HandleSlash(input)
	local command, rest = string.match(string.lower(self:Trim(input)), "^(%S+)%s*(.-)$")
	if command ~= "bags" then
		return baseHandleSlash(self, input)
	end
	if rest == "on" or rest == "off" then
		self:SetBagWindowEnabled(rest == "on")
	else
		self:SetBagWindowEnabled(not self:IsBagWindowEnabled())
	end
end
