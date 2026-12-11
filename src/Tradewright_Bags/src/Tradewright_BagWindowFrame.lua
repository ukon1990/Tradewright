local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Bag window frame: builds the window once (header, tabs, toolbar, scrolling body, footer) and keeps its position.

local FRAME_NAME = "TradewrightBagsWindow"
local BANK_FRAME_NAME = "TradewrightBankWindow"
local PAD = 12
local DOCK_GAP = 4 -- between the bag window and the bank window docked to it
local WHEEL_STEP = 40
local MODES = {
	{ key = "bags", label = L["Bags"] }, { key = "bank", label = L["Bank"] }, { key = "both", label = L["Both"] }, { key = "log", label = L["Log"] },
}
local EMPTY_TEXT = L["Nothing saved here yet. The bank is saved when this character opens it."]
-- Shared with the bag window drawing code.
Tradewright.BagWindowLayout = { pad = PAD, modes = MODES, emptyText = EMPTY_TEXT }

-- The bag window is anchored by its bottom right corner, so it grows upwards as items come and go.
-- The bank window docks to the bag window's left side on the same bottom edge, so the bags stay
-- where the player keeps them and the pair grows upwards together.
local function restorePosition(pe, f)
	f:ClearAllPoints()
	if f.dockedTo then
		f:SetPoint("BOTTOMRIGHT", f.dockedTo, "BOTTOMLEFT", -DOCK_GAP, 0)
		return
	end
	local saved = pe:GetSetting("bags.windowPosition", nil)
	local x, y = -90, 110
	if type(saved) == "table" and saved.x and saved.y then
		x, y = saved.x, saved.y
	end
	f:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", x, y)
end

--- Put a window back where it belongs: docked to the bag window, or at its saved place.
function Tradewright:RestoreBagWindowPosition(f)
	restorePosition(self, f)
end

-- Only the bag window's place is saved; the bank window always docks to it.
local function savePosition(pe, f)
	pe:SetSetting("bags.windowPosition", { x = f:GetRight() - UIParent:GetRight(), y = f:GetBottom() - UIParent:GetBottom() })
	restorePosition(pe, f)
end

local function addDivider(pe, parent, point)
	local color = pe:GetTheme().borderSubtle
	local line = parent:CreateTexture(nil, "BORDER")
	line:SetHeight(1)
	line:SetPoint(point .. "LEFT")
	line:SetPoint(point .. "RIGHT")
	Tradewright:ColorTexture(line, color, 1)
end

local function buildHeader(pe, f)
	local header = CreateFrame("Frame", nil, f)
	header:SetPoint("TOPLEFT")
	header:SetPoint("TOPRIGHT")
	header:SetHeight(pe:GetTheme().size.header)
	header:EnableMouse(true)
	header:RegisterForDrag("LeftButton")
	-- The docked bank window moves the bag window it hangs off, and the pair moves together.
	header:SetScript("OnDragStart", function() (f.dockedTo or f):StartMoving() end)
	header:SetScript("OnDragStop", function()
		local moved = f.dockedTo or f
		moved:StopMovingOrSizing()
		savePosition(pe, moved)
	end)
	header:SetScript("OnMouseUp", function(_, mouseButton)
		if mouseButton == "RightButton" then
			pe:SetBagWindowEnabled(false)
		end
	end)
	addDivider(pe, header, "BOTTOM")
	f.close = pe:CreateIconButton(header, "close", function() f:Hide() end)
	f.close:SetPoint("RIGHT", header, "RIGHT", -6, 0)
	f.rowButton = pe:CreateButton(header, L["Equipped bags"], function()
		pe:ToggleBagRow(f)
	end, { small = true, tooltip = L["Show the bags in use, to swap or replace them."] })
	f.rowButton:SetPoint("RIGHT", f.close, "LEFT", -6, 0)
	f.stashButton = pe:CreateBagStashButton(header, f.rowButton)
	f.title = pe:CreateText(header, "GameFontNormalLarge", "gold")
	f.title:SetPoint("LEFT", header, "LEFT", PAD - 1, -1)
	f.title:SetText(L["Bags"])
	f.meta = pe:CreateText(header, "GameFontHighlightSmall", "textMuted", "RIGHT")
	f.meta:SetPoint("RIGHT", f.rowButton, "LEFT", -8, 0)
	f.meta:SetPoint("LEFT", f.title, "RIGHT", 8, 0)
end

local function buildTabs(pe, f)
	local theme = pe:GetTheme()
	f.tabs = CreateFrame("Frame", nil, f)
	f.tabs:SetPoint("TOPLEFT", 0, -theme.size.header)
	f.tabs:SetPoint("TOPRIGHT", 0, -theme.size.header)
	f.tabs:SetHeight(theme.size.tabs)
	addDivider(pe, f.tabs, "BOTTOM")
	f.tabButtons = {}
	-- Measures a tab label before its button exists.
	f.measure = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.measure:Hide()
end

local function buildToolbar(pe, f)
	f.toolbar = CreateFrame("Frame", nil, f)
	f.toolbar:SetHeight(pe:GetTheme().size.control)
	f.modeButtons = {}
	for index, mode in ipairs(MODES) do
		f.modeButtons[index] = pe:CreateButton(f.toolbar, mode.label, function()
			f.view.mode = mode.key
			f.scroll:SetVerticalScroll(0)
			pe:RefreshBagWindow()
		end)
	end
	f.search = pe:CreateSearchBox(f.toolbar, L["Name, type, quality…"], function(text)
		f.view.query = text
		pe:RefreshBagWindow()
	end)
	f.search:SetPoint("LEFT", f.toolbar, "LEFT", 4, 0)
	f.search:SetPoint("RIGHT", f.modeButtons[1], "LEFT", -8, 0)
end

-- Scroll thumb of the body: sized to the visible share and placed by the scroll offset.
function Tradewright.UpdateBagWindowThumb(f)
	local visible, total = f.scroll:GetHeight(), f.content:GetHeight()
	if total <= visible + 1 then
		f.thumb:Hide()
		return
	end
	local height = math.max(16, visible * visible / total)
	local offset = (visible - height) * f.scroll:GetVerticalScroll() / (total - visible)
	f.thumb:SetHeight(height)
	f.thumb:ClearAllPoints()
	f.thumb:SetPoint("TOPRIGHT", f.scroll, "TOPRIGHT", 6, -offset)
	f.thumb:Show()
end

local function buildBody(pe, f)
	local theme = pe:GetTheme()
	f.scroll = CreateFrame("ScrollFrame", nil, f)
	f.content = CreateFrame("Frame", nil, f.scroll)
	f.scroll:SetScrollChild(f.content)
	f.scroll:EnableMouseWheel(true)
	f.scroll:SetScript("OnMouseWheel", function(self, delta)
		local max = math.max(0, f.content:GetHeight() - self:GetHeight())
		self:SetVerticalScroll(math.min(max, math.max(0, self:GetVerticalScroll() - delta * WHEEL_STEP)))
		Tradewright.UpdateBagWindowThumb(f)
	end)
	f.thumb = f:CreateTexture(nil, "OVERLAY")
	f.thumb:SetWidth(2)
	Tradewright:ColorTexture(f.thumb, "borderControl", 1)
	f.empty = pe:CreateParagraph(f.content, "textMuted")
	f.empty:SetPoint("TOPLEFT")
	f.empty:SetPoint("TOPRIGHT")
	f.empty:SetText(EMPTY_TEXT)
	f.headings = {}
	f.placed = {}
	f.selectBar = pe:CreateBagSelectBar(f)
	f.bagRow, f.bankRow = pe:CreateBagRow(f), pe:CreateBankRow(f)
	for _, row in ipairs({ f.bagRow, f.bankRow }) do
		row:SetPoint("BOTTOMLEFT", PAD, theme.size.footer + PAD)
		row:SetPoint("BOTTOMRIGHT", -PAD, theme.size.footer + PAD)
	end
end

-- Tooltip of the gold in the footer: every character's gold, richest first, and the total.
local function showGoldTooltip(owner)
	local pe = Tradewright
	local theme = pe:GetTooltipTheme()
	local muted, text, gold = theme.textMuted, theme.textPrimary, theme.gold
	local rows, total = pe.BagLogic.GoldByCharacter(pe:GetBagHoldings())
	GameTooltip:SetOwner(owner, "ANCHOR_TOPRIGHT")
	GameTooltip:SetText(L["Gold"], gold.r, gold.g, gold.b)
	for _, row in ipairs(rows) do
		GameTooltip:AddDoubleLine(row.name, pe:FormatCopperShort(row.money), muted.r, muted.g, muted.b, text.r, text.g, text.b)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddDoubleLine(L["All characters"], pe:FormatCopperShort(total), gold.r, gold.g, gold.b, gold.r, gold.g, gold.b)
	GameTooltip:Show()
end

local function buildFooter(pe, f)
	local footer = CreateFrame("Frame", nil, f)
	footer:SetPoint("BOTTOMLEFT")
	footer:SetPoint("BOTTOMRIGHT")
	footer:SetHeight(pe:GetTheme().size.footer)
	addDivider(pe, footer, "TOP")
	f.footRight = pe:CreateText(footer, "GameFontHighlightSmall", "textMuted", "RIGHT")
	f.footRight:SetPoint("RIGHT", footer, "RIGHT", -PAD, 0)
	local goldHover = CreateFrame("Frame", nil, footer)
	goldHover:SetAllPoints(f.footRight)
	goldHover:EnableMouse(true)
	goldHover:SetScript("OnEnter", showGoldTooltip)
	goldHover:SetScript("OnLeave", GameTooltip_Hide)
	f.dropButton = pe:CreateBagDropButton(footer)
	f.dropButton:SetPoint("LEFT", footer, "LEFT", PAD, 0)
	f.footLeft = pe:CreateText(footer, "GameFontHighlightSmall", "textMuted")
	f.footLeft:SetPoint("RIGHT", f.footRight, "LEFT", -PAD, 0)
end

-- One window: the bag window (`kind` "bags") or the bank window shown beside it ("bank").
local function buildWindow(pe, name, kind)
	local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
	f:Hide()
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:SetToplevel(true)
	f.kind = kind
	f.view = { window = kind, tab = pe:GetCharacterKey(), mode = kind == "bank" and "bank" or "bags", query = "" }
	pe:StyleWindow(f)
	buildHeader(pe, f)
	buildTabs(pe, f)
	buildToolbar(pe, f)
	buildBody(pe, f)
	buildFooter(pe, f)
	restorePosition(pe, f)
	tinsert(UISpecialFrames, name)
	return f
end

-- The controller's shoulder buttons: the next (`step` 1) or previous tab of window `f`.
local function cycleTab(pe, f, step)
	local keys = {}
	for _, button in ipairs(f.tabButtons) do
		if button:IsShown() then
			keys[#keys + 1] = button.tabKey
		end
	end
	if #keys < 2 then
		return
	end
	f.view.tab = pe.GamepadLogic.Cycle(keys, f.view.tab, step)
	f.scroll:SetVerticalScroll(0)
	pe:RefreshBagWindow()
end

-- The controller works in the window like in the Tradewright window (Tradewright_Gamepad.lua).
local function addToController(pe, f)
	if pe.AddGamepadWindow then
		pe:AddGamepadWindow(f, function(step) cycleTab(pe, f, step) end)
	end
end

--- The bag window frame, built on first use.
function Tradewright:EnsureBagWindow()
	local pe = self
	if not pe.ui.bagWindow then
		local f = buildWindow(pe, FRAME_NAME, "bags")
		f:SetScript("OnHide", function(self)
			-- Not when the whole UI is hidden: only when the window itself was closed.
			if not self:IsShown() then
				pe:OnBagWindowClosed()
			end
		end)
		addToController(pe, f)
		pe.ui.bagWindow = f
	end
	return pe.ui.bagWindow
end

--- The bank window shown beside the bag window at a banker, built on first use. Closing it ends
--- the bank session, which closes the bag window too.
function Tradewright:EnsureBankWindow()
	local pe = self
	if not pe.ui.bankWindow then
		local f = buildWindow(pe, BANK_FRAME_NAME, "bank")
		f.title:SetText(L["Bank"])
		f:SetScript("OnHide", function(self)
			-- Not when the setting switched the bank back into the bag window: the session goes on.
			if not self:IsShown() and not self.keepSession then
				pe:CloseBagBank()
			end
		end)
		addToController(pe, f)
		pe.ui.bankWindow = f
	end
	return pe.ui.bankWindow
end
