local addonName, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The Paste from website window: a cart string the website copied ("Copy for addon"), what it
-- holds, warnings, and Import, which merges it into the current auction house's cart by line.
local CL = Tradewright.CartLogic

local PAD = 12
local WIDTH = 480

local function createHeader(pe, f)
	local theme = pe:GetTheme()
	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:ClearAllPoints()
	close:SetPoint("RIGHT", f, "TOPRIGHT", -6, -(theme.size.header / 2))
	pe:SkinCloseButton(close)
	close:SetScript("OnClick", function() f:Hide() end)
	f.title = pe:CreateText(f, "GameFontNormalLarge", "gold")
	f.title:SetPoint("LEFT", f, "TOPLEFT", PAD, -(theme.size.header / 2) - 1)
	f.title:SetText(L["Paste from website"])
end

local function paragraph(pe, f, colorKey)
	local text = pe:CreateText(f, "GameFontHighlightSmall", colorKey)
	text:SetJustifyH("LEFT")
	text:SetWordWrap(true)
	text:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
	return text
end

local function createBody(pe, f)
	f.intro = paragraph(pe, f, "textMuted")
	f.intro:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(pe:GetTheme().size.header + PAD))
	f.intro:SetText(L["On the website, open Cart and press Copy for addon. Paste the text here with Ctrl+V."])
	f.input = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
	f.input:SetHeight(20)
	f.input:SetAutoFocus(false)
	f.input:SetMaxLetters(0)
	pe:SkinEditBox(f.input)
	f.input:SetPoint("TOPLEFT", f.intro, "BOTTOMLEFT", 6, -10)
	f.input:SetPoint("RIGHT", f, "RIGHT", -PAD - 6, 0)
	f.input:SetScript("OnEscapePressed", function() f:Hide() end)
	f.input:SetScript("OnTextChanged", function() pe:RefreshCartPasteWindow() end)
	f.summary = paragraph(pe, f)
	f.summary:SetPoint("TOPLEFT", f.input, "BOTTOMLEFT", -6, -12)
	f.warnings = paragraph(pe, f, "warning")
	f.warnings:SetPoint("TOPLEFT", f.summary, "BOTTOMLEFT", 0, -8)
end

local function import(pe, f)
	if not f.parsed then
		return
	end
	local added, updated = pe:ImportCartString(f.parsed)
	pe:PrintMessage(string.format(L["Cart: %d lines added, %d updated."], added, updated))
	f:Hide()
	pe:OpenCartTab()
end

local function ensureWindow(pe)
	if pe._cartPasteWindow then
		return pe._cartPasteWindow
	end
	local f = CreateFrame("Frame", addonName .. "CartPasteWindow", UIParent, "BackdropTemplate")
	f:SetSize(WIDTH, pe:GetTheme().size.header + 230)
	f:SetFrameStrata("DIALOG")
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	pe:StyleWindow(f)
	tinsert(UISpecialFrames, f:GetName())
	createHeader(pe, f)
	createBody(pe, f)
	f.import = pe:CreateButton(f, L["Import"], function() import(pe, f) end, { primary = true })
	f.import:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, PAD)
	f.cancel = pe:CreateButton(f, L["Cancel"], function() f:Hide() end)
	f.cancel:SetPoint("RIGHT", f.import, "LEFT", -8, 0)
	f:Hide()
	pe._cartPasteWindow = f
	return f
end

-- "5 lines: Ane (you) 2 · Mirelle 2 · Any character 1"
local function summaryText(pe, parsed)
	local counts, order = {}, {}
	for _, line in ipairs(parsed.lines) do
		local label = pe:CartCharacterLabel(line.characterName)
		if not counts[label] then
			order[#order + 1] = label
		end
		counts[label] = (counts[label] or 0) + 1
	end
	local parts = {}
	for _, label in ipairs(order) do
		parts[#parts + 1] = string.format("%s %d", label, counts[label])
	end
	local total = #parsed.lines
	return string.format(total == 1 and L["%d line: %s"] or L["%d lines: %s"], total, table.concat(parts, " · "))
end

local function warningTexts(pe, parsed)
	local warnings = {}
	if parsed.gameVersion ~= pe:GetServerGameVersion() then
		warnings[#warnings + 1] = L["This cart was copied for another game version."]
	elseif parsed.marketKey and parsed.marketKey ~= pe:GetCartMarketKey() then
		warnings[#warnings + 1] = L["This cart was copied for another auction house. Its lines go to this one."]
	end
	if parsed.version == 1 then
		warnings[#warnings + 1] = L["This cart was copied with an older website: its lines are added as new lines."]
	end
	for _, name in ipairs(CL.UnknownCharacters(parsed, pe:GetCartKnownCharacters())) do
		warnings[#warnings + 1] = string.format(L["%s is not on this account: its lines go to Any character."], name)
	end
	if parsed.skipped > 0 then
		warnings[#warnings + 1] = string.format(L["%d lines could not be read and are left out."], parsed.skipped)
	end
	return table.concat(warnings, "\n")
end

function Tradewright:RefreshCartPasteWindow()
	local f = self._cartPasteWindow
	if not (f and f:IsShown()) then
		return
	end
	local text = f.input:GetText() or ""
	local parsed = CL.ParseCartString(text)
	f.parsed = parsed
	if not parsed then
		f.summary:SetText(text == "" and "" or L["This is not a cart copied on the website."])
		f.warnings:SetText("")
		f.import:SetEnabled(false)
		return
	end
	f.summary:SetText(#parsed.lines > 0 and summaryText(self, parsed) or L["The copied cart has no open lines."])
	f.warnings:SetText(warningTexts(self, parsed))
	f.import:SetEnabled(#parsed.lines > 0 or #parsed.groups > 0)
end

--- Opens the Paste from website window, empty and ready for Ctrl+V.
function Tradewright:ShowCartPasteWindow()
	local f = ensureWindow(self)
	f.input:SetText("")
	f:ClearAllPoints()
	f:SetPoint("CENTER")
	f:Show()
	f.input:SetFocus()
	self:RefreshCartPasteWindow()
end
