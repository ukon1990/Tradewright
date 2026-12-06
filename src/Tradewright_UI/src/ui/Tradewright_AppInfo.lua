local addonName, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The desktop app window: what the app gives, and the website address to copy. The game cannot
-- open links, so the address sits selected in an edit box for Ctrl+C. Opened from the footer chip,
-- Get started and /tw app; it never opens by itself.

local PAD = 12
local WIDTH = 420

local function createHeader(pe, f)
	local theme = pe:GetTheme()
	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:ClearAllPoints()
	close:SetPoint("RIGHT", f, "TOPRIGHT", -6, -(theme.size.header / 2))
	pe:SkinCloseButton(close)
	close:SetScript("OnClick", function() f:Hide() end)
	local title = pe:CreateText(f, "GameFontNormalLarge", "gold")
	title:SetPoint("LEFT", f, "TOPLEFT", PAD, -(theme.size.header / 2) - 1)
	title:SetText(L["Tradewright desktop app"])
end

local function paragraph(pe, f, colorKey)
	local text = pe:CreateText(f, "GameFontHighlightSmall", colorKey)
	text:SetJustifyH("LEFT")
	text:SetWordWrap(true)
	text:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
	return text
end

-- Typing in the box would change the address: any edit puts it back, still selected.
local function selectAddress(box)
	box:SetText(Tradewright.WEBSITE_URL)
	box:HighlightText()
end

local function createBody(pe, f)
	f.pitch = paragraph(pe, f)
	f.pitch:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(pe:GetTheme().size.header + PAD))
	f.address = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
	f.address:SetHeight(20)
	f.address:SetAutoFocus(false)
	pe:SkinEditBox(f.address)
	f.address:SetPoint("TOPLEFT", f.pitch, "BOTTOMLEFT", 6, -10)
	f.address:SetPoint("RIGHT", f, "RIGHT", -PAD - 6, 0)
	f.address:SetScript("OnEscapePressed", function() f:Hide() end)
	f.address:SetScript("OnTextChanged", function(box, typed)
		if typed then
			selectAddress(box)
		end
	end)
	local copyHint = paragraph(pe, f, "textMuted")
	copyHint:SetPoint("TOPLEFT", f.address, "BOTTOMLEFT", -6, -8)
	copyHint:SetText(L["Press Ctrl+C to copy the address, then open it in your browser."])
end

local function ensureWindow(pe)
	if pe._appInfoWindow then
		return pe._appInfoWindow
	end
	local f = CreateFrame("Frame", addonName .. "AppInfoWindow", UIParent, "BackdropTemplate")
	f:SetSize(WIDTH, pe:GetTheme().size.header + 120)
	f:SetPoint("CENTER")
	f:SetFrameStrata("DIALOG")
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	pe:StyleWindow(f)
	tinsert(UISpecialFrames, f:GetName())
	createHeader(pe, f)
	createBody(pe, f)
	pe._appInfoWindow = f
	return f
end

--- Opens the desktop app window with the website address selected for copying.
function Tradewright:ShowAppInfo()
	local f = ensureWindow(self)
	f.pitch:SetText(self:HasAppData()
		and L["The app's data is loaded. The bottom of the Tradewright window shows how old it is."]
		or L["Keeps prices, price history and your cart up to date from the website, also on days you don't scan."])
	f:Show()
	f.address:SetFocus()
	selectAddress(f.address)
end
