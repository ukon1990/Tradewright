local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Bank row of the bag and bank windows: the slots of the open bank as cells, and a button that buys
-- the next one. On Forever the first slot is the bank itself and the others hold bags the player
-- puts in; on retail every slot is a bank tab. Hovering a cell lights the items in it.

local BANK_ICON = "Interface\\Icons\\INV_SideTab_Bank_c60"
local BAG_HINT = L["Drop a bag here to swap it in. Right-click to pick one you carry. Drag it off to unequip."]
local UNBOUGHT_HINT = L["Buy this slot to use it. Slots are bought in order."]
local EMPTY_HINT = L["No bag in this slot."]

-- The game's bank type for what the window shows: "bank" or "warband".
local function bankTypeOf(place)
	return place == "warband" and Enum.BankType.Account or Enum.BankType.Character
end

-- The container whose slots are the bank's bag slots (slot 2 holds the bag of the second bank slot).
local function bagSlotContainer(place)
	return place == "warband" and Enum.BagIndex.Accountbanktab or Enum.BagIndex.Characterbanktab
end

local function usesPlayerBags()
	return C_Bank.ShouldUsePlayerBagsInBank ~= nil and C_Bank.ShouldUsePlayerBagsInBank() == true
end

-- What the next slot costs and whether the player can pay ({ tabCost, canAfford }), or nil when there
-- is none to buy. The warband bank's first slot is not for sale where banks hold bags.
local function nextSlotForSale(bankType)
	local bought = C_Bank.FetchNumPurchasedBankTabs(bankType)
	if bought >= C_Bank.FetchMaxNumBankTabs(bankType) then
		return nil
	end
	if bankType == Enum.BankType.Account and bought == 0 and usesPlayerBags() then
		return nil
	end
	return C_Bank.FetchNextPurchasableBankTabData(bankType)
end

--- Whether the client's bank has slots to show: not on a client from before bank tabs.
function Tradewright:HasBankRow()
	return C_Bank ~= nil and C_Bank.FetchPurchasedBankTabData ~= nil and C_Bank.FetchMaxNumBankTabs ~= nil
end

-- Picks up the bag of the cell's slot, or puts the bag on the cursor in. Not while a spell is
-- targeting: the spell would be cast on the bag, which the game blocks for addons.
local function pickupOrPlace(cell)
	if cell.slot.holdsBag and not SpellIsTargeting() then
		C_Container.PickupContainerItem(bagSlotContainer(cell.place), cell.slot.index)
	end
end

local function placeCarriedBag(cell, item)
	if SpellIsTargeting() then
		return
	end
	ClearCursor()
	C_Container.PickupContainerItem(item.bag, item.slot)
	pickupOrPlace(cell)
end

local function onClick(cell, mouseButton)
	if mouseButton ~= "RightButton" then
		pickupOrPlace(cell)
	elseif cell.slot.holdsBag then
		Tradewright:ShowBagPicker(cell, {
			equipped = cell.link ~= nil,
			place = function(item) placeCarriedBag(cell, item) end,
			takeOff = function() pickupOrPlace(cell) end,
		})
	end
end

local function cellHint(slot, link)
	if not slot.bag then
		return UNBOUGHT_HINT
	elseif slot.holdsBag then
		return link and BAG_HINT or (EMPTY_HINT .. " " .. BAG_HINT)
	end
end

local function onEnter(cell)
	local pe = Tradewright
	pe:HighlightBagCell(cell, true)
	pe:SetBagHover(cell:GetParent():GetParent(), cell.slot.bag)
	GameTooltip:SetOwner(cell, "ANCHOR_TOP")
	if cell.link then
		GameTooltip:SetHyperlink(cell.link)
	else
		GameTooltip:SetText(cell.name:GetText() or "", 1, 1, 1)
	end
	local hint = cellHint(cell.slot, cell.link)
	if hint then
		local muted = pe:GetTooltipTheme().textMuted
		GameTooltip:AddLine(hint, muted.r, muted.g, muted.b, true)
	end
	GameTooltip:Show()
end

local function onLeave(cell)
	Tradewright:HighlightBagCell(cell, false)
	Tradewright:SetBagHover(cell:GetParent():GetParent(), nil)
	GameTooltip:Hide()
end

local CELL_SCRIPTS = {
	OnClick = onClick, OnDragStart = pickupOrPlace, OnReceiveDrag = pickupOrPlace, OnEnter = onEnter, OnLeave = onLeave,
}

-- Name and icon of a slot; `bagItem` is the bag in it, `tab` the game's own data of the slot.
local function nameAndIcon(slot, bagItem, tab)
	if not slot.bag then
		return L["Not bought"], nil
	elseif slot.holdsBag then
		return bagItem and Tradewright.BagLogic.LinkName(bagItem.hyperlink) or L["Empty"], bagItem and bagItem.iconFileID
	elseif usesPlayerBags() then
		return L["Bank"], BANK_ICON
	end
	return tab.name, tab.icon
end

local function refreshCell(cell, slot, place, tab)
	cell.slot, cell.place = slot, place
	local bagItem = slot.bag and slot.holdsBag and C_Container.GetContainerItemInfo(bagSlotContainer(place), slot.index)
	cell.link = bagItem and bagItem.hyperlink or nil
	local name, icon = nameAndIcon(slot, bagItem, tab)
	cell.name:SetText(name)
	cell.icon:SetTexture(icon)
	cell.icon:SetShown(icon ~= nil)
	cell.count:SetText(slot.slots > 0 and string.format("%d / %d", slot.slots - slot.free, slot.slots) or "-")
	cell:SetAlpha(slot.bag and 1 or 0.5)
end

-- The game's own purchase button for addons: buying a slot is only allowed from the game's code, so
-- its click handler must stay as it is. It opens the game's confirmation, which shows the price.
local function createBuyButton(pe, row)
	local button = CreateFrame("Button", nil, row, "BankPanelPurchaseButtonScriptTemplate, UIPanelButtonTemplate")
	pe:SkinButton(button)
	pe:SetButtonPrimary(button, true)
	button:SetHeight(pe:GetTheme().size.controlSmall)
	button:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 2)
	return button
end

local function refreshBuyButton(pe, row, bankType)
	local sale = nextSlotForSale(bankType)
	if sale then
		row.buyButton = row.buyButton or createBuyButton(pe, row)
		row.buyButton:SetAttribute("overrideBankType", bankType)
		pe:SetButtonLabel(row.buyButton, string.format(L["Buy slot: %s"], pe:FormatCopperShort(sale.tabCost)), true)
		row.buyButton:SetEnabled(sale.canAfford)
	end
	if row.buyButton then
		row.buyButton:SetShown(sale ~= nil)
	end
	row.heading:SetPoint("TOPRIGHT", sale and -(row.buyButton:GetWidth() + 8) or 0, 0)
end

function Tradewright:CreateBankRow(parent)
	local row = CreateFrame("Frame", nil, parent)
	row:SetHeight(self.BAG_ROW_HEIGHT)
	row.heading = self:CreateHeading(row, L["Bank bags"])
	row.heading:SetPoint("TOPLEFT")
	row.cells = {}
	row:Hide()
	return row
end

--- Lay the cells out over `width` for `place` ("bank" or "warband"). `bags`: ScanBags().bags of it.
function Tradewright:RefreshBankRow(row, place, bags, width)
	local bankType = bankTypeOf(place)
	local tabs = C_Bank.FetchPurchasedBankTabData(bankType) or {}
	local slots = self.BagLogic.BankSlots(tabs, C_Bank.FetchMaxNumBankTabs(bankType), usesPlayerBags(), bags)
	local cellWidth = self:BagCellWidth(width, #slots)
	for index, slot in ipairs(slots) do
		row.cells[index] = row.cells[index] or self:CreateBagCell(row, CELL_SCRIPTS)
		local cell = row.cells[index]
		refreshCell(cell, slot, place, tabs[index])
		self:PlaceBagCell(cell, (index - 1) * (cellWidth + self.BAG_CELL_GAP), cellWidth)
	end
	for index = #slots + 1, #row.cells do
		row.cells[index]:Hide()
	end
	refreshBuyButton(self, row, bankType)
end
