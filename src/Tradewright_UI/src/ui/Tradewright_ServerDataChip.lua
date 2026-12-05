local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })

-- The window footer's chip: how old the server data of the current auction house is (Tradewright_Data,
-- written by the desktop app), green when fresh, orange when old, grey when missing; its tooltip says
-- when the prices and the price history are from. Hidden without the data addon.

local DOT_SIZE = 7
local PADDING = 6

local function showTooltip(chip)
	local status = chip.status
	if not status then
		return
	end
	local pe = Tradewright
	local theme = pe:GetTheme()
	GameTooltip:SetOwner(chip, "ANCHOR_TOP")
	GameTooltip:AddLine(string.format(L["Server data · %s"], GetRealmName and GetRealmName() or ""), theme.gold.r, theme.gold.g, theme.gold.b)
	GameTooltip:AddLine(string.format(L["Prices: %s"], pe:FormatScanTimestamp(status.marketAt)), 1, 1, 1)
	GameTooltip:AddLine(string.format(L["Price history: %s"], pe:FormatScanTimestamp(status.historyAt)), 1, 1, 1)
	GameTooltip:AddLine(L["From the Tradewright desktop app"], theme.textMuted.r, theme.textMuted.g, theme.textMuted.b)
	GameTooltip:Show()
end

local function createChip(frame)
	local theme = Tradewright:GetTheme()
	local chip = CreateFrame("Button", nil, frame.statusBar, "BackdropTemplate")
	chip:SetHeight(theme.size.footer - 6)
	chip:SetPoint("RIGHT", frame.statusRight, "LEFT", -8, 0)
	Tradewright:ApplyBackdrop(chip, { r = 0, g = 0, b = 0, a = 0 }, theme.borderStrong)
	chip.dot = chip:CreateTexture(nil, "ARTWORK")
	chip.dot:SetSize(DOT_SIZE, DOT_SIZE)
	chip.dot:SetPoint("LEFT", PADDING, 0)
	chip.label = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	chip.label:SetPoint("LEFT", chip.dot, "RIGHT", PADDING - 1, 0)
	chip.label:SetWordWrap(false)
	chip:SetScript("OnEnter", showTooltip)
	chip:SetScript("OnLeave", GameTooltip_Hide)
	frame.serverDataChip = chip
	return chip
end

-- The chip's colour and text for a status.
local function look(pe, status)
	local theme = pe:GetTheme()
	if status.state == "missing" then
		return theme.textDisabled, theme.textDisabled, L["No server data · open the desktop app"]
	end
	if status.state == "stale" then
		return theme.warning, theme.warning, string.format(L["Server data %d days old"], status.days)
	end
	return theme.success, theme.textMuted, string.format(L["Server data %s"], pe.TooltipLogic.AgeText(time() - status.marketAt))
end

--- Shows the chip for the current auction house in the main window's footer, or hides it without
--- the data addon.
function Tradewright:RefreshServerDataChip()
	local frame = self.ui and self.ui.mainFrame
	if not (frame and frame.statusBar and frame.statusRight) then
		return
	end
	local chip = frame.serverDataChip or createChip(frame)
	local status = self.GetServerDataStatus and self:GetServerDataStatus()
	chip.status = status
	chip:SetShown(status ~= nil)
	frame.statusText:SetPoint("RIGHT", status and chip or frame.statusRight, "LEFT", -12, 0)
	if not status then
		return
	end
	local dotColor, textColor, text = look(self, status)
	self:ColorTexture(chip.dot, dotColor, 1)
	chip.label:SetText(text)
	chip.label:SetTextColor(textColor.r, textColor.g, textColor.b)
	chip:SetWidth(PADDING * 3 + DOT_SIZE + chip.label:GetStringWidth())
end

-- The chip refreshes with the rest of the footer (Tradewright_UIShell.lua stays at its size limit).
local refreshShellStatus = Tradewright.RefreshShellStatus
function Tradewright:RefreshShellStatus()
	refreshShellStatus(self)
	self:RefreshServerDataChip()
end
