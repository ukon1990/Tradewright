local _, Tradewright = ...

-- The bank in the bag window. The game ends the bank session when its bank window
-- hides, so with the setting on that window stays open and is only made invisible. Opening the
-- bank then opens a Tradewright bank window with the bag window docked to its right, or, with
-- "side by side" off, the bag window on its Bank view. Nothing is replaced: off gives the window back.

local TINY_SCALE = 0.001
local OPEN_DELAY_SECONDS = 0.1

local saved -- the game's bank window's own alpha and scale while it is invisible

function Tradewright:IsBagBankEnabled()
	return self:IsBagWindowEnabled() and self:GetSetting("bags.bank", true) == true
end

function Tradewright:IsBankSideBySide()
	return self:IsBagBankEnabled() and self:GetSetting("bags.bankSideBySide", true) == true
end

local function dockBagWindow(pe, bank)
	local bags = pe:EnsureBagWindow()
	bags.dockedTo = bank
	pe:RestoreBagWindowPosition(bags)
end

-- Both windows are clamped to the screen, so a bag window that would hang past the right edge is
-- pushed back over the bank window. Move the bank window left by the overflow instead. The shift is
-- not saved: the saved place stays the player's, and the shift is redone at each opening.
local function keepPairOnScreen(bank, bags)
	-- Read here: Tradewright_BagWindowFrame.lua, which sets the layout, loads after this file.
	local gap = Tradewright.BagWindowLayout.dockGap
	local overflow = bank:GetRight() + gap + bags:GetWidth() - UIParent:GetRight()
	if overflow > 0 then
		local point, relativeTo, relativePoint, x, y = bank:GetPoint(1)
		bank:SetPoint(point, relativeTo, relativePoint, x - overflow, y)
	end
end

local function undockBagWindow(pe)
	local bags = pe.ui.bagWindow
	if bags and bags.dockedTo then
		bags.dockedTo = nil
		pe:RestoreBagWindowPosition(bags)
	end
end

-- Hide the bank window without ending the bank session: the bank goes on in the bag window or the
-- game's own bank window. keepSession only works because Hide runs OnHide before it returns.
local function closeBankWindowOnly(pe)
	undockBagWindow(pe)
	local bank = pe.ui.bankWindow
	if bank and bank:IsShown() then
		bank.keepSession = true
		bank:Hide()
		bank.keepSession = nil
	end
end

--- Show the bank the way the setting asks: the bank window with the bags docked beside it, or the
--- bag window on its Bank view.
function Tradewright:ShowBankWindows()
	if not self:IsBankSideBySide() then
		closeBankWindowOnly(self)
		self:ShowBagBank()
		return
	end
	local bank = self:EnsureBankWindow()
	bank.view.tab = self:GetCharacterKey()
	bank.scroll:SetVerticalScroll(0)
	bank:Show()
	dockBagWindow(self, bank)
	self:SetBagWindowShown(true)
	keepPairOnScreen(bank, self.ui.bagWindow)
end

--- The setting changed: rearrange the windows at once when the bank is open.
function Tradewright:ApplyBankLayout()
	if self:IsBagBankEnabled() and self:IsBankOpen() then
		self:ShowBankWindows()
	end
end

--- Bring the game's bank window in line with the setting: invisible, or as it was.
function Tradewright:ApplyBankTakeover()
	local frame = BankFrame
	if not frame then
		return
	end
	if not self:IsBankSideBySide() then
		closeBankWindowOnly(self)
	end
	if self:IsBagBankEnabled() then
		saved = saved or { alpha = frame:GetAlpha(), scale = frame:GetScale() }
		frame:SetAlpha(0)
		frame:SetScale(TINY_SCALE)
	elseif saved then
		frame:SetAlpha(saved.alpha)
		frame:SetScale(saved.scale)
		saved = nil
	end
end

--- End the bank session, when the bag window stands in for the bank window.
function Tradewright:CloseBagBank()
	if not (self:IsBagBankEnabled() and self:IsBankOpen()) then
		return
	end
	if C_Bank and C_Bank.CloseBankFrame then
		C_Bank.CloseBankFrame()
	elseif CloseBankFrame then
		CloseBankFrame()
	end
end

local handlers = {}

function handlers.PLAYER_LOGIN(pe)
	pe:ApplyBankTakeover()
end

function handlers.BANKFRAME_OPENED(pe)
	if not pe:IsBagBankEnabled() then
		pe:RequestBagWindowRefresh()
		return
	end
	pe:ApplyBankTakeover()
	if OpenAllBags then
		OpenAllBags()
	end
	-- After the bag functions have opened the window on its Bags view.
	C_Timer.After(OPEN_DELAY_SECONDS, function()
		if pe:IsBankOpen() then
			pe:ShowBankWindows()
		end
	end)
end

-- With the bank beside the bags, the pair closes together, as the game's bank and bags do.
function handlers.BANKFRAME_CLOSED(pe)
	local bank = pe.ui.bankWindow
	if bank and bank:IsShown() then
		bank:Hide()
		undockBagWindow(pe)
		pe:SetBagWindowShown(false)
	end
	pe:LeaveBagBank()
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
	handlers[event](Tradewright)
end)
for event in pairs(handlers) do
	events:RegisterEvent(event)
end
