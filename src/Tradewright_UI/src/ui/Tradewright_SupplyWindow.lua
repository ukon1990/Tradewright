local addonName, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The Add to supplies window: one item, how many, and the character who needs it. Opened by
-- Shift-Ctrl-click on an item, from the bag menu, from the Supplies tab and by /tw supplies add.

local PAD = 12
local WIDTH = 380
local MAX_QUANTITY_LETTERS = 5
-- Used when the game does not know the item's stack size yet.
local DEFAULT_STACK = 20

local function characterName(characterKey)
	return tostring(characterKey):match("^[^%-]+") or tostring(characterKey)
end

-- This realm's characters, the logged-in one first (Forever: all of them).
local function characterChoices(pe)
	local current = pe:GetCharacterKey()
	local choices = { { value = current, label = string.format(L["%s (this character)"], characterName(current)) } }
	for _, characterKey in ipairs(pe:GetRealmCharacterKeys()) do
		if characterKey ~= current then
			choices[#choices + 1] = { value = characterKey, label = characterName(characterKey) }
		end
	end
	return choices
end

local function quantityOf(f)
	return math.max(0, tonumber(f.quantity:GetText()) or 0)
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
	f.title:SetText(L["Add to supplies"])
end

local function createItemRow(pe, f)
	f.picker = pe:CreateItemPicker(f, {
		placeholder = L["Item: name, item ID or Shift-click a link"],
		onPick = function(itemID) pe:ShowSupplyWindow(itemID) end,
	})
	f.picker.drop:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(pe:GetTheme().size.header + PAD))
	f.picker.search:SetPoint("LEFT", f.picker.drop, "RIGHT", 10, 0)
	f.picker.search:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
	f.icon = pe:CreateItemIcon(f)
	f.icon:SetPoint("TOPLEFT", f.picker.drop, "BOTTOMLEFT", 0, -10)
	f.itemName = pe:CreateText(f, "GameFontHighlight")
	f.itemName:SetPoint("LEFT", f.icon, "RIGHT", 6, 0)
	f.itemName:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
end

local function createQuantityRow(pe, f)
	f.quantityLabel = pe:CreateText(f, "GameFontHighlightSmall", "textMuted")
	f.quantityLabel:SetPoint("TOPLEFT", f.icon, "BOTTOMLEFT", 0, -12)
	f.quantityLabel:SetText(L["How many"])
	f.quantity = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
	f.quantity:SetSize(60, 20)
	f.quantity:SetAutoFocus(false)
	f.quantity:SetNumeric(true)
	f.quantity:SetMaxLetters(MAX_QUANTITY_LETTERS)
	f.quantity:SetJustifyH("RIGHT")
	pe:SkinEditBox(f.quantity)
	f.quantity:SetPoint("TOPLEFT", f.quantityLabel, "BOTTOMLEFT", 6, -6)
	f.quantity:SetScript("OnEscapePressed", f.quantity.ClearFocus)
	f.quantity:SetScript("OnEnterPressed", f.quantity.ClearFocus)
	f.quantity:SetScript("OnTextChanged", function() pe:RefreshSupplyWindow() end)
	local previous = f.quantity
	for _, amount in ipairs({ 1, 5, 10, "stack" }) do
		local label = amount == "stack" and L["1 stack"] or tostring(amount)
		local button = pe:CreateButton(f, label, function()
			local stack = pe.GetItemStackSize and pe:GetItemStackSize(f.itemID) or DEFAULT_STACK
			f.quantity:SetText(tostring(amount == "stack" and (stack or DEFAULT_STACK) or amount))
		end, { small = true })
		button:SetPoint("LEFT", previous, "RIGHT", previous == f.quantity and 10 or 4, 0)
		previous = button
	end
end

local function createWhoRow(pe, f)
	f.whoLabel = pe:CreateText(f, "GameFontHighlightSmall", "textMuted")
	f.whoLabel:SetPoint("TOPLEFT", f.quantity, "BOTTOMLEFT", -6, -12)
	f.whoLabel:SetText(L["Who needs it"])
	f.who = pe:CreateSingleSelectDropdown(f, {
		width = WIDTH - 2 * PAD,
		getOptions = function() return characterChoices(pe) end,
		getValue = function() return f.forCharacter end,
		setValue = function(value) f.forCharacter = value end,
		onChanged = function() pe:RefreshSupplyWindow() end,
	})
	f.who:SetPoint("TOPLEFT", f.whoLabel, "BOTTOMLEFT", 0, -6)
	f.note = pe:CreateText(f, "GameFontHighlightSmall", "textMuted")
	f.note:SetPoint("TOPLEFT", f.who, "BOTTOMLEFT", 0, -10)
	f.note:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
	f.note:SetJustifyH("LEFT")
end

local function add(pe, f)
	if f.itemID and quantityOf(f) > 0 then
		pe:AddSupplyItem(f.itemID, quantityOf(f), f.forCharacter)
		f:Hide()
	end
end

local function ensureWindow(pe)
	if pe._supplyWindow then
		return pe._supplyWindow
	end
	local f = CreateFrame("Frame", addonName .. "SupplyWindow", UIParent, "BackdropTemplate")
	f:SetSize(WIDTH, pe:GetTheme().size.header + 250)
	f:SetFrameStrata("DIALOG")
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	pe:StyleWindow(f)
	tinsert(UISpecialFrames, f:GetName())
	createHeader(pe, f)
	createItemRow(pe, f)
	createQuantityRow(pe, f)
	createWhoRow(pe, f)
	f.add = pe:CreateButton(f, L["Add"], function() add(pe, f) end, { primary = true })
	f.add:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, PAD)
	f.cancel = pe:CreateButton(f, L["Cancel"], function() f:Hide() end)
	f.cancel:SetPoint("RIGHT", f.add, "LEFT", -8, 0)
	f:Hide()
	pe._supplyWindow = f
	return f
end

-- "Brannoc already wants 12. This adds to it." or the other characters that want the item.
local function noteText(pe, f)
	local others = {}
	for _, row in ipairs(pe:GetSupplyRows()) do
		if row.itemID == f.itemID and not row.restock then
			if row.forCharacter == f.forCharacter then
				return string.format(L["%s already wants %s. This adds to it."], characterName(row.forCharacter),
					pe:FormatNumberGrouped(pe.SupplyListLogic.Outstanding(row)))
			end
			others[#others + 1] = characterName(row.forCharacter)
		end
	end
	if #others > 0 then
		return string.format(L["Also needed by %s."], table.concat(others, ", "))
	end
	return L["Buy it on any character. At a mailbox, the mail panel sends it to who needs it."]
end

function Tradewright:RefreshSupplyWindow()
	local f = self._supplyWindow
	if not (f and f:IsShown()) then
		return
	end
	f.who:RefreshText()
	local quantity = quantityOf(f)
	self:SetButtonLabel(f.add, quantity > 0 and string.format(L["Add %s"], self:FormatNumberGrouped(quantity)) or L["Add"])
	f.add:SetEnabled(f.itemID ~= nil and quantity > 0)
	f.note:SetText(f.itemID and noteText(self, f) or L["Pick an item first."])
end

local function showItem(pe, f, itemID)
	f.itemID = tonumber(itemID)
	f.icon:SetShown(f.itemID ~= nil)
	if not f.itemID then
		f.itemName:SetText("")
		return
	end
	f.icon:SetItem(f.itemID)
	local _, color = pe:GetItemLook(f.itemID)
	f.itemName:SetText(pe:GetItemDisplayName(f.itemID))
	pe:ColorText(f.itemName, color)
end

--- Opens the window for `itemID` (or to pick one), for `forCharacter` (else the last one picked,
--- else this character), with `quantity` filled in when given.
function Tradewright:ShowSupplyWindow(itemID, quantity, forCharacter)
	local f = ensureWindow(self)
	showItem(self, f, itemID)
	f.forCharacter = forCharacter or f.forCharacter or self:GetCharacterKey()
	if quantity or f.quantity:GetText() == "" then
		f.quantity:SetText(tostring(quantity or 1))
	end
	if not f:IsShown() then
		f:ClearAllPoints()
		f:SetPoint("CENTER")
		f:Show()
	end
	self:RefreshSupplyWindow()
end

-- Shift-Ctrl-click on an item (bags, links, auction lists) opens the window for it. Ctrl-click
-- alone stays the farming routes shortcut, Shift-click the chat link.
local function onModifiedItemClick(link)
	local itemID = type(link) == "string" and tonumber(link:match("item:(%d+)"))
	if itemID and Tradewright.db and IsControlKeyDown() and IsShiftKeyDown() then
		Tradewright:ShowSupplyWindow(itemID)
	end
end

if hooksecurefunc and HandleModifiedItemClick then
	hooksecurefunc("HandleModifiedItemClick", onModifiedItemClick)
end
