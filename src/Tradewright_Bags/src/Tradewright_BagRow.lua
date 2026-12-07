local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Bag row of the bag window: the backpack, the bags and the reagent bag as cells.
-- Hovering a bag lights its items; dropping a bag swaps it in; right-click lists replacements.
-- The calls are the ones the game's own bag bar makes, so the game's rules apply.

local ICON = 36
local CELL_PAD = 6
local TEXT_HEIGHT = 14
local CELL_HEIGHT = CELL_PAD + ICON + 2 + TEXT_HEIGHT * 2 + 4
local HEADING = 18
local GAP = 4
local REAGENT_GAP = 8
local BACKPACK = 0
local BACKPACK_ICON = "Interface\\Buttons\\Button-Backpack-Up"
local HINT = L["Drop a bag here to swap it in. Right-click to pick one you carry. Drag it off to unequip."]

-- Shared with the bank row.
Tradewright.BAG_ROW_HEIGHT = HEADING + GAP + CELL_HEIGHT
Tradewright.BAG_CELL_GAP = GAP

local pickerMenu

local function cursorHasItem()
	return CursorHasItem ~= nil and CursorHasItem() == true
end

local function equipFromBags(item, inventorySlot)
	ClearCursor()
	C_Container.PickupContainerItem(item.bag, item.slot)
	PutItemInBag(inventorySlot)
end

local function addMenuButton(text, icon, onClick)
	local info = UIDropDownMenu_CreateInfo()
	info.text, info.icon, info.func = text, icon, onClick
	info.notCheckable = true
	info.isTitle = onClick == nil
	UIDropDownMenu_AddButton(info)
end

--- Right-click menu of a bag cell: the bags carried that fit the slot, and taking the bag off.
--- `slot`: isReagent, equipped (it holds a bag), place(item) and takeOff().
function Tradewright:ShowBagPicker(cell, slot)
	local bags = self.BagLogic.ReplacementBags(self:ScanBags().items, slot.isReagent)
	pickerMenu = pickerMenu or CreateFrame("Frame", "TradewrightBagPickerMenu", UIParent, "UIDropDownMenuTemplate")
	UIDropDownMenu_Initialize(pickerMenu, function()
		addMenuButton(#bags > 0 and L["Replace with"] or L["No other bag for this slot in your bags"])
		for _, item in ipairs(bags) do
			addMenuButton(item.name, item.icon, function() slot.place(item) end)
		end
		if slot.equipped then
			addMenuButton(L["Take this bag off"], nil, slot.takeOff)
		end
	end, "MENU")
	ToggleDropDownMenu(1, nil, pickerMenu, cell, 0, 0)
end

local function showPicker(cell)
	local inventorySlot = cell.inventorySlot
	if inventorySlot then
		Tradewright:ShowBagPicker(cell, {
			isReagent = cell.isReagent,
			equipped = cell.equipped,
			place = function(item) equipFromBags(item, inventorySlot) end,
			takeOff = function() PickupBagFromSlot(inventorySlot) end,
		})
	end
end

local function onClick(cell, mouseButton)
	if mouseButton == "RightButton" then
		showPicker(cell)
	elseif cell.bag == BACKPACK then
		if cursorHasItem() and PutItemInBackpack then
			PutItemInBackpack()
		end
	elseif cell.inventorySlot and cursorHasItem() then
		PutItemInBag(cell.inventorySlot)
	elseif cell.inventorySlot then
		PickupBagFromSlot(cell.inventorySlot)
	end
end

local function onDragStart(cell)
	if cell.inventorySlot then
		PickupBagFromSlot(cell.inventorySlot)
	end
end

local function onReceiveDrag(cell)
	onClick(cell, "LeftButton")
end

--- The look of a cell under the mouse, or back to normal.
function Tradewright:HighlightBagCell(cell, hovered)
	if hovered then
		local theme = self:GetTheme()
		self:ApplyBackdrop(cell, theme.surface2, theme.tick)
	else
		self:StylePanel(cell, "surface2")
	end
end

local function onEnter(cell)
	local pe = Tradewright
	pe:HighlightBagCell(cell, true)
	pe:SetBagHover(cell:GetParent():GetParent(), cell.bag)
	GameTooltip:SetOwner(cell, "ANCHOR_TOP")
	if cell.equipped then
		GameTooltip:SetInventoryItem("player", cell.inventorySlot)
	else
		GameTooltip:SetText(cell.name:GetText() or "", 1, 1, 1)
	end
	if cell.bag ~= BACKPACK then
		local muted = pe:GetTooltipTheme().textMuted
		GameTooltip:AddLine(HINT, muted.r, muted.g, muted.b, true)
	end
	GameTooltip:Show()
end

local function onLeave(cell)
	local pe = Tradewright
	pe:HighlightBagCell(cell, false)
	pe:SetBagHover(cell:GetParent():GetParent(), nil)
	GameTooltip:Hide()
end

local CELL_SCRIPTS = {
	OnClick = onClick, OnDragStart = onDragStart, OnReceiveDrag = onReceiveDrag, OnEnter = onEnter, OnLeave = onLeave,
}

--- A cell of a bag or bank row: icon, name and "used / slots". `scripts`: its handlers by script name.
function Tradewright:CreateBagCell(row, scripts)
	local pe = self
	local cell = CreateFrame("Button", nil, row, "BackdropTemplate")
	cell:SetHeight(CELL_HEIGHT)
	pe:StylePanel(cell, "surface2")
	cell.icon = cell:CreateTexture(nil, "ARTWORK")
	cell.icon:SetSize(ICON, ICON)
	cell.icon:SetPoint("TOP", 0, -CELL_PAD)
	cell.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	cell.name = pe:CreateText(cell, "GameFontHighlightSmall", "textMuted", "CENTER")
	cell.name:SetPoint("TOPLEFT", 2, -(CELL_PAD + ICON + 2))
	cell.name:SetPoint("TOPRIGHT", -2, -(CELL_PAD + ICON + 2))
	cell.count = pe:CreateText(cell, "GameFontHighlightSmall", "textPrimary", "CENTER")
	cell.count:SetPoint("TOPLEFT", cell.name, "BOTTOMLEFT", 0, 0)
	cell.count:SetPoint("TOPRIGHT", cell.name, "BOTTOMRIGHT", 0, 0)
	cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	cell:RegisterForDrag("LeftButton")
	for script, handler in pairs(scripts) do
		cell:SetScript(script, handler)
	end
	return cell
end

--- The width of each of `count` cells side by side in `width`.
function Tradewright:BagCellWidth(width, count)
	return (width - (count - 1) * GAP) / math.max(1, count)
end

--- Show a cell at `x` in its row. The icon shrinks when many cells leave each one narrow.
function Tradewright:PlaceBagCell(cell, x, width)
	local icon = math.min(ICON, width - 4)
	cell.icon:SetSize(icon, icon)
	cell:ClearAllPoints()
	cell:SetPoint("TOPLEFT", cell:GetParent(), "TOPLEFT", x, -(HEADING + GAP))
	cell:SetWidth(width)
	cell:Show()
end

local function cellName(info, link)
	if info.bag == BACKPACK then
		return "Backpack"
	end
	return link and string.match(link, "%[(.-)%]") or (info.isReagent and L["No reagent bag"] or "Empty")
end

-- The inventory slot a bag is equipped in; the backpack has none.
local function inventorySlotOf(bag)
	local slotOf = C_Container.ContainerIDToInventoryID
	return bag ~= BACKPACK and slotOf and slotOf(bag) or nil
end

-- `info`: one entry of ScanBags().bags.
local function refreshCell(cell, info)
	cell.bag, cell.isReagent = info.bag, info.isReagent
	cell.inventorySlot = inventorySlotOf(info.bag)
	local link = cell.inventorySlot and GetInventoryItemLink("player", cell.inventorySlot)
	local texture = cell.inventorySlot and GetInventoryItemTexture("player", cell.inventorySlot)
	cell.equipped = link ~= nil
	cell.icon:SetTexture(info.bag == BACKPACK and BACKPACK_ICON or texture)
	cell.icon:SetShown(info.bag == BACKPACK or texture ~= nil)
	cell.name:SetText(cellName(info, link))
	cell.count:SetText(info.slots > 0 and string.format("%d / %d", info.slots - info.free, info.slots) or "-")
end

function Tradewright:CreateBagRow(parent)
	local row = CreateFrame("Frame", nil, parent)
	row:SetHeight(self.BAG_ROW_HEIGHT)
	row.heading = self:CreateHeading(row, L["Equipped bags"])
	row.heading:SetPoint("TOPLEFT")
	row.heading:SetPoint("TOPRIGHT")
	row.divider = row:CreateTexture(nil, "ARTWORK")
	Tradewright:ColorTexture(row.divider, "borderStrong", 1)
	row.divider:SetSize(1, CELL_HEIGHT)
	row.cells = {}
	return row
end

--- Lay the cells out over `width` and fill them from `bags` (ScanBags().bags). The reagent bag is
--- set apart by a divider.
function Tradewright:RefreshBagRow(row, bags, width)
	local hasReagent = bags[#bags] and bags[#bags].isReagent
	local cellWidth = self:BagCellWidth(width - (hasReagent and REAGENT_GAP or 0), #bags)
	local x = 0
	row.divider:Hide()
	for index, info in ipairs(bags) do
		row.cells[index] = row.cells[index] or self:CreateBagCell(row, CELL_SCRIPTS)
		local cell = row.cells[index]
		if info.isReagent then
			row.divider:ClearAllPoints()
			row.divider:SetPoint("TOPLEFT", row, "TOPLEFT", x + 2, -(HEADING + GAP))
			row.divider:Show()
			x = x + REAGENT_GAP
		end
		refreshCell(cell, info)
		self:PlaceBagCell(cell, x, cellWidth)
		x = x + cellWidth + GAP
	end
	for index = #bags + 1, #row.cells do
		row.cells[index]:Hide()
	end
end
