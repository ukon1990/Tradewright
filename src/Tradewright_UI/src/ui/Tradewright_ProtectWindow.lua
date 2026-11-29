local addonName, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The Protect window, opened from the bag menu and the mail review: one protection rule (who it is
-- for, what it protects from, how many to keep, restock) for one item or for several at once.
-- The Protected items view in Settings edits the same rules as a table.

local PAD = 12
local WIDTH = 360
local FROM_CHOICES = {
	{ value = "mail", label = L["Mail"] }, { value = "post", label = L["Auction house"] },
	{ value = "both", label = L["Both"] }, { value = "none", label = L["Not protected"] },
}

-- A label over a row of buttons of which one is picked: `choices` = { { value, label } }.
local function createChoiceRow(pe, f, label, choices, onPick)
	local row = CreateFrame("Frame", nil, f)
	row:SetHeight(42)
	row.label = pe:CreateText(row, "GameFontHighlightSmall", "textMuted")
	row.label:SetPoint("TOPLEFT")
	row.label:SetText(label)
	row.buttons = {}
	local previous
	for _, choice in ipairs(choices) do
		local button = pe:CreateButton(row, choice.label, function() onPick(choice.value) end, { small = true })
		if previous then
			button:SetPoint("LEFT", previous, "RIGHT", 4, 0)
		else
			button:SetPoint("TOPLEFT", row.label, "BOTTOMLEFT", 0, -6)
		end
		button.value, previous = choice.value, button
		row.buttons[#row.buttons + 1] = button
	end
	function row:Pick(value)
		for _, button in ipairs(self.buttons) do
			pe:StyleShellButton(button, button.value == value)
		end
	end
	return row
end

local function createKeepBox(pe, f)
	f.keepLabel = pe:CreateText(f, "GameFontHighlightSmall", "textMuted")
	f.keepLabel:SetText(L["Keep at least (empty: all of them)"])
	f.keep = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
	f.keep:SetSize(80, 20)
	f.keep:SetAutoFocus(false)
	f.keep:SetNumeric(true)
	f.keep:SetMaxLetters(6)
	pe:SkinEditBox(f.keep)
	f.keep:SetScript("OnEscapePressed", f.keep.ClearFocus)
	f.keep:SetScript("OnEnterPressed", f.keep.ClearFocus)
	f.keep:SetScript("OnTextChanged", function() pe:RefreshProtectWindow() end)
	f.restock = pe:CreateCheckbox(f, L["Restock from the bank character"], function() end)
end

local function createHeader(pe, f)
	local theme = pe:GetTheme()
	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:ClearAllPoints()
	close:SetPoint("RIGHT", f, "TOPRIGHT", -6, -(theme.size.header / 2))
	pe:SkinCloseButton(close)
	close:SetScript("OnClick", function() f:Hide() end)
	f.title = pe:CreateText(f, "GameFontNormalLarge", "gold")
	f.title:SetPoint("LEFT", f, "TOPLEFT", PAD, -(theme.size.header / 2) - 1)
	f.title:SetText(L["Protect"])
	f.icon = pe:CreateItemIcon(f)
	f.icon:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(theme.size.header + PAD))
	f.itemName = pe:CreateText(f, "GameFontHighlightSmall")
	f.itemName:SetPoint("LEFT", f.icon, "RIGHT", 6, 0)
	f.itemName:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
end

local function layout(f)
	f.forRow:SetPoint("TOPLEFT", f.icon, "BOTTOMLEFT", 0, -12)
	f.forRow:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
	f.fromRow:SetPoint("TOPLEFT", f.forRow, "BOTTOMLEFT", 0, -8)
	f.fromRow:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
	f.keepLabel:SetPoint("TOPLEFT", f.fromRow, "BOTTOMLEFT", 0, -8)
	f.keep:SetPoint("TOPLEFT", f.keepLabel, "BOTTOMLEFT", 6, -6)
	f.restock:SetPoint("LEFT", f.keep, "RIGHT", 12, 0)
	f.restock:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
	f.save:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, PAD)
	f.cancel:SetPoint("RIGHT", f.save, "LEFT", -8, 0)
end

-- Shows the rule of the first item for `scope` in the controls.
local function loadRule(pe, f, scope)
	local rule = pe:GetItemProtectionRule(scope, f.itemIDs[1])
	f.scope = scope
	f.from = rule and pe.ProtectionLogic.ProtectedFrom(rule) or "mail"
	f.keep:SetText(rule and rule.keep and tostring(rule.keep) or "")
	-- A new keep amount on a character restocks unless the player turns it off.
	f.restock.check:SetChecked(not (rule and rule.keep) or rule.restock == true)
	pe:RefreshProtectWindow()
end

local function save(pe, f)
	local rule = pe.ProtectionLogic.FromChoice(f.from)
	rule.keep = tonumber(f.keep:GetText())
	rule.restock = f.restock.check:GetChecked() == true
	for _, itemID in ipairs(f.itemIDs) do
		pe:SetItemProtectionRule(f.scope, itemID, rule)
	end
	f:Hide()
end

local function ensureWindow(pe)
	if pe._protectWindow then
		return pe._protectWindow
	end
	local f = CreateFrame("Frame", addonName .. "ProtectWindow", UIParent, "BackdropTemplate")
	f:SetSize(WIDTH, pe:GetTheme().size.header + 250)
	f:SetFrameStrata("DIALOG")
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	pe:StyleWindow(f)
	tinsert(UISpecialFrames, f:GetName())
	createHeader(pe, f)
	f.forRow = createChoiceRow(pe, f, L["For"], {
		{ value = pe.PROTECT_ALL, label = L["All characters"] }, { value = "character", label = string.format(L["Only %s"], UnitName("player") or "?") },
	}, function(value) loadRule(pe, f, value == "character" and pe:GetCharacterKey() or value) end)
	f.fromRow = createChoiceRow(pe, f, L["Protected from"], FROM_CHOICES, function(value)
		f.from = value
		pe:RefreshProtectWindow()
	end)
	createKeepBox(pe, f)
	f.save = pe:CreateButton(f, L["Save"], function() save(pe, f) end, { primary = true })
	f.cancel = pe:CreateButton(f, L["Cancel"], function() f:Hide() end)
	layout(f)
	f:Hide()
	pe._protectWindow = f
	return f
end

-- Restock is offered for a character's rule that protects from mail and keeps an amount.
local function canRestock(pe, f)
	local mail = f.from == "mail" or f.from == "both"
	return mail and f.scope ~= pe.PROTECT_ALL and (tonumber(f.keep:GetText()) or 0) > 0
end

--- Redraws the Protect window's choices from what is picked.
function Tradewright:RefreshProtectWindow()
	local f = self._protectWindow
	if not (f and f.itemIDs) then
		return
	end
	f.forRow:Pick(f.scope == self.PROTECT_ALL and self.PROTECT_ALL or "character")
	f.fromRow:Pick(f.from)
	local protects = f.from ~= "none"
	f.keep:SetEnabled(protects)
	f.restock:SetShown(canRestock(self, f))
	local count = #f.itemIDs
	self:SetButtonLabel(f.save, count > 1 and string.format(L["Save for %d"], count) or L["Save"])
end

-- The first item's icon, and its name in its quality colour, or "3 items".
local function showItems(pe, f, itemIDs)
	f.icon:SetItem(itemIDs[1])
	if #itemIDs > 1 then
		f.itemName:SetText(string.format(L["%d items"], #itemIDs))
		Tradewright:ColorText(f.itemName, pe:GetTheme().textPrimary)
		return
	end
	local _, color = pe:GetItemLook(itemIDs[1])
	f.itemName:SetText(pe:GetItemDisplayName(itemIDs[1]))
	Tradewright:ColorText(f.itemName, color)
end

--- Opens the Protect window for `itemIDs`, over `anchor` when it is shown. It starts on this
--- character's rule of the first item, or on its all-characters rule when only that one exists.
function Tradewright:ShowProtectWindow(itemIDs, anchor)
	if #itemIDs == 0 then
		return
	end
	local f = ensureWindow(self)
	f.itemIDs = itemIDs
	showItems(self, f, itemIDs)
	local own = self:GetItemProtectionRule(nil, itemIDs[1])
	local all = self:GetItemProtectionRule(self.PROTECT_ALL, itemIDs[1])
	loadRule(self, f, (all and not own) and self.PROTECT_ALL or self:GetCharacterKey())
	f:ClearAllPoints()
	if anchor and anchor:IsShown() then
		f:SetPoint("TOPLEFT", anchor, "TOPLEFT", 40, -80)
	else
		f:SetPoint("CENTER")
	end
	f:Show()
end
