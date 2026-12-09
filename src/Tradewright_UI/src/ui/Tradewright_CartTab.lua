local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The Cart tab: the cart of the current auction house, shared with the Tradewright website through
-- the desktop app (Tradewright_Cart.lua). An add row puts an item in it without the auction house,
-- the paste window (Tradewright_CartPasteWindow.lua) brings a cart copied on the website, and each
-- line can be ticked off or removed. The rows and columns are in Tradewright_CartRows.lua.
local CL = Tradewright.CartLogic
local AL = Tradewright.AuctionLogic

local PAD = 12
local GAP = 8
local ANY_CHARACTER = "any"
local MAX_QUANTITY_LETTERS = 5

local function characterChoices(pe)
	local current = pe:GetCharacterKey()
	local choices = { { value = current, label = pe:CartCharacterLabel(current) } }
	for _, characterKey in ipairs(pe.GetRealmCharacterKeys and pe:GetRealmCharacterKeys() or {}) do
		if characterKey ~= current then
			choices[#choices + 1] = { value = characterKey, label = pe:CartCharacterLabel(characterKey) }
		end
	end
	choices[#choices + 1] = { value = ANY_CHARACTER, label = L["Any character"] }
	return choices
end

-- A small skinned edit box; with `placeholder`, that text shows while it is empty.
local function smallBox(pe, parent, width, placeholder)
	local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	box:SetSize(width, 20)
	box:SetAutoFocus(false)
	box:SetJustifyH("RIGHT")
	if placeholder then
		pe:AddSearchPlaceholder(box, placeholder)
	else
		pe:SkinEditBox(box)
	end
	box:SetScript("OnEscapePressed", box.ClearFocus)
	return box
end

local function showPickedItem(pe, panel, itemID)
	panel.addItemID = tonumber(itemID)
	if not panel.addItemID then
		panel.picked:SetText(L["Pick an item: type its name or ID, drop it on +, or Shift-click a link."])
		pe:ColorText(panel.picked, pe:GetTheme().textMuted)
		return
	end
	local _, color = pe:GetItemLook(panel.addItemID)
	panel.picked:SetText(string.format(L["Adding %s"], pe:GetItemDisplayName(panel.addItemID)))
	pe:ColorText(panel.picked, color)
end

local function addPickedItem(pe, panel)
	local quantity = tonumber(panel.quantity:GetText()) or 0
	if not panel.addItemID or quantity <= 0 then
		pe:PrintMessage(L["Pick an item and how many first."])
		return
	end
	pe:AddCartLine({
		kind = "item", itemId = panel.addItemID, quantity = quantity,
		characterName = panel.addCharacter ~= ANY_CHARACTER and panel.addCharacter or nil,
		maxPriceCopper = AL.ParseMoneyText(panel.maxEach:GetText()),
	})
	panel.maxEach:SetText("")
	panel.quantity:SetText("1")
	showPickedItem(pe, panel, nil)
end

-- Add row: item picker, how many, for whom, max price each and Add.
local function createAddRow(pe, panel)
	panel.addCharacter = pe:GetCharacterKey()
	panel.addButton = pe:CreateButton(panel, L["Add"], function() addPickedItem(pe, panel) end, { primary = true })
	panel.addButton:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, -PAD)
	panel.maxEach = smallBox(pe, panel, 80, L["Max each"])
	panel.maxEach:SetPoint("RIGHT", panel.addButton, "LEFT", -GAP - 6, 0)
	panel.who = pe:CreateSingleSelectDropdown(panel, {
		width = 150,
		getOptions = function() return characterChoices(pe) end,
		getValue = function() return panel.addCharacter end,
		setValue = function(value) panel.addCharacter = value end,
	})
	panel.who:SetPoint("RIGHT", panel.maxEach, "LEFT", -GAP - 6, 0)
	panel.quantity = smallBox(pe, panel, 50)
	panel.quantity:SetNumeric(true)
	panel.quantity:SetMaxLetters(MAX_QUANTITY_LETTERS)
	panel.quantity:SetText("1")
	panel.quantity:SetPoint("RIGHT", panel.who, "LEFT", -GAP - 6, 0)
	for _, box in ipairs({ panel.quantity, panel.maxEach }) do
		box:SetScript("OnEnterPressed", function() addPickedItem(pe, panel) end)
	end
	panel.picker = pe:CreateItemPicker(panel, {
		placeholder = L["Item: name, item ID or Shift-click a link"],
		onPick = function(itemID) showPickedItem(pe, panel, itemID) end,
	})
	panel.picker.drop:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -PAD)
	panel.picker.search:SetPoint("LEFT", panel.picker.drop, "RIGHT", 10, 0)
	panel.picker.search:SetPoint("RIGHT", panel.quantity, "LEFT", -GAP - 6, 0)
end

local function removeSelected(pe, panel)
	if panel.selected then
		pe:RemoveCartLine(panel.selected)
		panel.selected = nil
	end
end

-- Second row: the picked item, and Paste from website, Remove and Clear done.
local function createActionRow(pe, panel)
	panel.clearButton = pe:CreateButton(panel, L["Clear done"], function() pe:ClearDoneCartLines() end,
		{ tooltip = L["Removes the ticked-off lines. The website removes them too at the next sync."] })
	panel.clearButton:SetPoint("TOPRIGHT", panel.addButton, "BOTTOMRIGHT", 0, -GAP)
	panel.removeButton = pe:CreateButton(panel, L["Remove"], function() removeSelected(pe, panel) end,
		{ tooltip = L["Removes the selected line. The website removes it too at the next sync."] })
	panel.removeButton:SetPoint("RIGHT", panel.clearButton, "LEFT", -GAP, 0)
	panel.pasteButton = pe:CreateButton(panel, L["Paste from website"], function() pe:ShowCartPasteWindow() end,
		{ tooltip = L["Brings in a cart you copied on the website with Copy for addon."] })
	panel.pasteButton:SetPoint("RIGHT", panel.removeButton, "LEFT", -GAP, 0)
	panel.picked = pe:CreateText(panel, "GameFontHighlightSmall", "textMuted")
	panel.picked:SetPoint("LEFT", panel.picker.drop, "LEFT", 0, 0)
	panel.picked:SetPoint("TOP", panel.clearButton, "TOP", 0, -6)
	panel.picked:SetPoint("RIGHT", panel.pasteButton, "LEFT", -GAP, 0)
	showPickedItem(pe, panel, nil)
end

local function showLineTooltip(pe, rowFrame, row)
	if row.kind ~= "line" and row.kind ~= "reagent" then
		return
	end
	local lines = { { L["For"], pe:CartCharacterLabel(row.characterName) } }
	if row.kind == "line" then
		lines[#lines + 1] = { L["Still needed"], pe:FormatNumberGrouped(CL.Remaining(row.line)) }
	end
	local hint = L["At the auction house, the Cart in the side panel buys the open lines of this character and of any character."]
	-- The vendor price and seller, or where it was looted, and that a right-click shows the way there.
	if pe.AppendCartSourceLines then
		hint = pe:AppendCartSourceLines(lines, pe:CartRowPriceRow(row), hint)
	end
	pe:ShowItemTooltip(rowFrame, row.itemID, lines, hint)
end

local function createTable(pe, panel)
	panel.table = pe:CreateReusableTable(panel, {
		autoFitToScroll = true, rowHeight = 30, footer = true,
		onRowEnter = function(rowFrame, row) if row then showLineTooltip(pe, rowFrame, row) end end,
		onRowLeave = GameTooltip_Hide,
		onRowClick = function(_, row, button)
			if button == "RightButton" and row and row.itemID and pe.ShowItemSourceWaypoint then
				pe:ShowItemSourceWaypoint(row.itemID)
				return
			end
			panel.selected = row and row.kind == "line" and row.line or nil
			panel.table:Refresh()
			panel.removeButton:SetEnabled(panel.selected ~= nil)
		end,
		isRowSelected = function(row) return row ~= nil and row.kind == "line" and row.line == panel.selected end,
		emptyTitle = L["Your cart is empty"],
		emptyHint = L["Add an item above, or paste a cart you copied on the website."],
	})
	panel.table:SetColumns(pe:BuildCartColumns())
	panel.table.frame:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -PAD - 70)
	panel.table.frame:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -PAD, PAD)
end

function Tradewright:EnsureCartPanel(container)
	local ui = self.ui
	if ui.cartPanel then
		return ui.cartPanel
	end
	local panel = CreateFrame("Frame", nil, container)
	panel:SetAllPoints()
	ui.cartPanel = panel
	createAddRow(self, panel)
	createActionRow(self, panel)
	createTable(self, panel)
	return panel
end

-- The panel is anchored once in EnsureCartPanel; a theme change has nothing to move.
function Tradewright:LayoutCartPanel()
end

-- "4 open lines · 2 ticked off".
local function countText(cart)
	local open, done = 0, 0
	for _, line in pairs(cart and cart.lines or {}) do
		if CL.IsOpen(line) then
			open = open + 1
		elseif not line.removedAt then
			done = done + 1
		end
	end
	return string.format(open == 1 and L["%d open line · %d ticked off"] or L["%d open lines · %d ticked off"], open, done)
end

-- The line counts, and when the website's cart was last brought in.
local function footerTexts(pe, cart)
	local left = countText(cart)
	local syncedAt = pe:GetServerCartUpdatedAt()
	local right = syncedAt and syncedAt > 0
		and string.format(L["From the website %s ago"], pe.TooltipLogic.AgeText(math.max(0, time() - syncedAt)))
		or L["The Tradewright app brings your website cart here."]
	return left, right
end

function Tradewright:RefreshCartTab()
	local panel = self.ui and self.ui.cartPanel
	if not (panel and panel:IsVisible()) then
		return
	end
	panel.who:RefreshText()
	local cart = self:GetCurrentCart()
	if panel.selected and (panel.selected.removedAt or not cart or cart.lines[panel.selected.uid] ~= panel.selected) then
		panel.selected = nil
	end
	panel.removeButton:SetEnabled(panel.selected ~= nil)
	panel.table:SetRows(self:BuildCartRows(cart))
	panel.table:Refresh()
	panel.table:SetFooterText(footerTexts(self, cart))
end

--- Opens the Tradewright window on the Cart tab.
function Tradewright:OpenCartTab()
	if not self.ui.mainFrame then
		self:CreateDashboardFrame()
	end
	self.ui.mainFrame:Show()
	self:ShowDashboardTab("cart")
end
