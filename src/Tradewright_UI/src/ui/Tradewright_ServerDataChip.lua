local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })

-- The window footer's chip: how old the server data of the current auction house is (Tradewright_Data,
-- written by the desktop app), green when fresh, gold once the server's next snapshot is due (the app
-- fetches it, a /reload loads it), orange when old, grey when missing; its tooltip says when the
-- prices and the price history are from and when the next update comes. Without the data addon it
-- only names the desktop app. A click opens the desktop app window (Tradewright_AppInfo.lua).

local DOT_SIZE = 7
local PADDING = 6

-- "in 23 min", "in 2 h".
local function inText(seconds)
	if seconds < 3600 then
		return string.format(L["in %d min"], math.max(1, math.floor(seconds / 60)))
	end
	return string.format(L["in %d h"], math.floor(seconds / 3600))
end

-- The tooltip's line about the next server snapshot, and its colour; nil without a time.
local function nextLine(pe, status)
	local theme = pe:GetTheme()
	local kind, seconds = pe.ServerDataLogic.NextData(status.nextAt, time())
	if kind == "due" then
		return string.format(L["New data was expected %s. Once the Tradewright app has it, type /reload."],
			pe.TooltipLogic.AgeText(seconds)), theme.gold
	end
	if kind == "next" then
		return seconds > 0 and string.format(L["Next update: %s"], inText(seconds)) or L["Next update: any minute now"], theme.textPrimary
	end
	return nil
end

local function showTooltip(chip)
	local status = chip.status
	local pe = Tradewright
	local theme = pe:GetTheme()
	GameTooltip:SetOwner(chip, "ANCHOR_TOP")
	if not status then
		GameTooltip:AddLine(L["Tradewright desktop app"], theme.gold.r, theme.gold.g, theme.gold.b)
		GameTooltip:AddLine(L["Keeps your prices up to date between scans. Click to see where to get it."], 1, 1, 1, true)
		GameTooltip:Show()
		return
	end
	GameTooltip:AddLine(string.format(L["Server data · %s"], GetRealmName and GetRealmName() or ""), theme.gold.r, theme.gold.g, theme.gold.b)
	GameTooltip:AddLine(string.format(L["Prices: %s"], pe:FormatScanTimestamp(status.marketAt)), 1, 1, 1)
	GameTooltip:AddLine(string.format(L["Price history: %s"], pe:FormatScanTimestamp(status.historyAt)), 1, 1, 1)
	local line, color = nextLine(pe, status)
	if line then
		GameTooltip:AddLine(line, color.r, color.g, color.b, true)
	end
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
	chip:SetScript("OnClick", function() Tradewright:ShowAppInfo() end)
	frame.serverDataChip = chip
	-- Ages move on while the window stays open: redraw once a minute while it is shown.
	if C_Timer and C_Timer.NewTicker then
		C_Timer.NewTicker(60, function()
			if frame:IsShown() then
				Tradewright:RefreshServerDataChip()
			end
		end)
	end
	return chip
end

-- The chip's colour and text for a status.
local function look(pe, status)
	local theme = pe:GetTheme()
	if not status then
		return theme.textDisabled, theme.textDisabled, L["Desktop app"]
	end
	if status.state == "missing" then
		return theme.textDisabled, theme.textDisabled, L["No server data · open the desktop app"]
	end
	if status.state == "stale" then
		return theme.warning, theme.warning, string.format(L["Server data %d days old"], status.days)
	end
	if pe.ServerDataLogic.NextData(status.nextAt, time()) == "due" then
		return theme.gold, theme.textPrimary, L["New server data due · /reload"]
	end
	return theme.success, theme.textMuted, string.format(L["Server data %s"], pe.TooltipLogic.AgeText(time() - status.marketAt))
end

--- Shows the chip for the current auction house in the main window's footer; without the data
--- addon it names the desktop app.
function Tradewright:RefreshServerDataChip()
	local frame = self.ui and self.ui.mainFrame
	if not (frame and frame.statusBar and frame.statusRight) then
		return
	end
	local chip = frame.serverDataChip or createChip(frame)
	local status = self.GetServerDataStatus and self:GetServerDataStatus()
	chip.status = status
	chip:Show()
	frame.statusText:SetPoint("RIGHT", chip, "LEFT", -12, 0)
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
