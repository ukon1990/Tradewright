local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Item slots of the bag window. Live slots are the game's own item buttons, so use,
-- drag, split and tooltips run the game's code; read-only slots are plain buttons.

local WHITE = "Interface\\Buttons\\WHITE8X8"
local DIM_ALPHA = 0.22
local SELECT_ALPHA = 0.35
local NEW_MARK = 7

local BACKPACK = 0

local live = {} -- [bag][slot] = button; a button keeps its bag and slot for life
local bagParents = {} -- [bag] = frame whose ID is the bag, as the item button template expects
local readOnly = {} -- [content][index] = button; each window has its own

-- The game's click and tooltip code reads the slot from a live slot's ID and the bag from its
-- parent's ID. This client remembers which code set an ID: one set by addon code is tainted, and the
-- game then blocks the protected uses that read it (food, potions, Pick Lock on a lockbox). So this
-- file never calls SetID. It writes the numbers as attributes, and a snippet run through the game's
-- secure handler API copies them into the IDs. That API refuses to run in combat: slots made then
-- wait for it to end.
local BAG_ATTRIBUTE, SLOT_ATTRIBUTE = "tradewright-bag", "tradewright-slot"
local idSetter = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
local SET_IDS = string.format([[
	local slot = self:GetFrameRef("slot")
	slot:SetID(slot:GetAttribute("%s"))
	local parent = slot:GetParent()
	parent:SetID(parent:GetAttribute("%s"))
]], SLOT_ATTRIBUTE, BAG_ATTRIBUTE)
local waitingForIDs = {} -- live slots made in combat

local function setIDs(button)
	if InCombatLockdown() then
		waitingForIDs[#waitingForIDs + 1] = button
		return
	end
	SecureHandlerSetFrameRef(idSetter, "slot", button)
	SecureHandlerExecute(idSetter, SET_IDS)
end

-- Holds the bag parents of slots made before any window shows their bag.
local unplaced = CreateFrame("Frame", nil, UIParent)
unplaced:Hide()

-- Protected from mail or posting: a small lock, top right.
local function addLockMark(button)
	button.ahLock = button:CreateTexture(nil, "OVERLAY", nil, 3)
	button.ahLock:SetSize(12, 12)
	button.ahLock:SetPoint("TOPRIGHT", -1, -1)
	button.ahLock:SetTexture("Interface\\Buttons\\LockButton-Locked-Up")
	button.ahLock:Hide()
end

-- Only on the logged-in character's own slots (they have a bag): the rules it checks are its rules.
local function showLockMark(pe, button, item)
	button.ahLock:SetShown(item.bag ~= nil and pe:IsItemProtected(item.itemID))
end

-- Flat look over any button: 1px outline, dark fill, cropped icon, count bottom right.
local function addLook(button)
	local name = button:GetName()
	local normal = button.GetNormalTexture and button:GetNormalTexture()
	if normal then
		normal:SetAlpha(0)
	end
	button.ahBorder = button:CreateTexture(nil, "BACKGROUND")
	button.ahBorder:SetAllPoints()
	button.ahFill = button:CreateTexture(nil, "BACKGROUND", nil, 1)
	button.ahFill:SetPoint("TOPLEFT", 1, -1)
	button.ahFill:SetPoint("BOTTOMRIGHT", -1, 1)
	Tradewright:ColorTexture(button.ahFill, "surface3", 1)
	button.ahIcon = button.icon or (name and _G[name .. "IconTexture"]) or button:CreateTexture(nil, "ARTWORK")
	button.ahIcon:ClearAllPoints()
	button.ahIcon:SetPoint("TOPLEFT", 1, -1)
	button.ahIcon:SetPoint("BOTTOMRIGHT", -1, 1)
	button.ahIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.ahCount = button.Count or (name and _G[name .. "Count"]) or button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	button.ahCount:ClearAllPoints()
	button.ahCount:SetPoint("BOTTOMRIGHT", -2, 2)
	button.ahSelect = button:CreateTexture(nil, "OVERLAY")
	button.ahSelect:SetAllPoints()
	Tradewright:ColorTexture(button.ahSelect, "gold", SELECT_ALPHA)
	button.ahSelect:Hide()
	-- New item: a small gold corner, top left.
	button.ahNew = button:CreateTexture(nil, "OVERLAY", nil, 1)
	button.ahNew:SetSize(NEW_MARK, NEW_MARK)
	button.ahNew:SetPoint("TOPLEFT", 1, -1)
	Tradewright:ColorTexture(button.ahNew, "gold", 1)
	button.ahNew:Hide()
	addLockMark(button)
	-- Starts a quest: the game's own yellow "!" over the icon, kept after the quest is accepted.
	button.ahQuest = button:CreateTexture(nil, "OVERLAY", nil, 2)
	button.ahQuest:SetAllPoints(button.ahIcon)
	button.ahQuest:SetTexture(TEXTURE_ITEM_QUEST_BANG or "Interface\\ContainerFrame\\UI-Icon-QuestBang")
	button.ahQuest:Hide()
end

-- Hovering a new item is seeing it: the game's own bags forget it the same way.
local function forgetNew(button)
	local item = button.ahItem
	if item and item.isNew then
		item.isNew = nil
		button.ahNew:Hide()
		C_NewItems.RemoveNewItem(item.bag, item.slot)
	end
end

-- One parent per bag, carrying the bag ID the game's click code reads (set by setIDs). It moves to
-- whichever window shows the bag: with the bank beside the bags, the bank's bags leave the bag
-- window. Without `content` it stays where it is.
local function bagParent(content, bag)
	local parent = bagParents[bag]
	if not parent then
		parent = CreateFrame("Frame", nil, content or unplaced)
		parent:SetAttribute(BAG_ATTRIBUTE, bag)
		bagParents[bag] = parent
	elseif content and parent:GetParent() ~= content then
		parent:SetParent(content)
	end
	parent:SetAllPoints(parent:GetParent())
	return parent
end

-- The template's own glows (store item, new item, flash). The game hides them per item from its
-- bag frame code, which never runs for these buttons, so they would stay lit until hovered.
local function hideGameGlows(button)
	for _, key in ipairs({ "BattlepayItemTexture", "NewItemTexture", "flash" }) do
		local glow = button[key] or _G[button:GetName() .. key]
		if glow then
			glow:Hide()
		end
	end
end

-- The controller marker's tooltip on a live slot. The marker never runs the slot's own OnEnter: that
-- is the game's code, and run from here it would be addon code.
local function showSlotTooltip(button)
	local item = button.ahItem
	if item and item.bag then
		GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
		GameTooltip:SetBagItem(item.bag, item.slot)
		GameTooltip:Show()
	end
end

-- The last line of a live slot's item tooltip (drawn by the Tradewright tooltip block): how to
-- reach the selection and the actions menu, which the slot itself does not show.
local SLOT_HINT = L["Ctrl or Alt click: select · Ctrl or Alt right-click: actions and details"]

-- What A and X do on a live slot for the controller's button hints: the same as the mouse buttons.
local function slotHints()
	local pe = Tradewright
	local rightClick = L["Use"]
	if MerchantFrame and MerchantFrame:IsShown() then
		rightClick = L["Sell"]
	elseif pe.IsBankOpen and pe:IsBankOpen() then
		rightClick = L["Move to the bank or bags"]
	end
	return { PAD1 = CursorHasItem() and L["Put down"] or L["Pick up"], PAD3 = rightClick, PAD4 = L["Menu"] }
end

local function openSlotMenu(button)
	Tradewright:ShowBagSlotMenu(button)
end

local function createLiveSlot(content, bag, slot)
	local name = string.format("TradewrightBagSlot%d_%d", bag, slot)
	local parent = bagParent(content, bag)
	-- Newer clients have an ItemButton frame type; older ones use a plain Button.
	local ok, button = pcall(CreateFrame, "ItemButton", name, parent, "ContainerFrameItemButtonTemplate")
	if not ok then
		button = CreateFrame("Button", name, parent, "ContainerFrameItemButtonTemplate")
	end
	-- The bag comes from the parent's ID. Never call SetBagID: it stores the bag in a Lua field that
	-- addon code wrote, which taints the game's click code the same way an ID set from here does.
	button:SetAttribute(SLOT_ATTRIBUTE, slot)
	setIDs(button)
	-- Shown when a window places it; until then it would sit at the parent's corner.
	button:Hide()
	addLook(button)
	hideGameGlows(button)
	button:HookScript("OnEnter", forgetNew)
	-- A controller's A and X click it through a key binding, as the player (Tradewright_Gamepad.lua).
	button.gamepadSecureClick = true
	button.gamepadTooltip = showSlotTooltip
	button.gamepadHints = slotHints
	button.gamepadMenu = openSlotMenu
	button.tooltipHint = SLOT_HINT
	return button
end

--- The game's item button for one bag slot, parented under `content` (left where it is without one).
function Tradewright:AcquireLiveBagSlot(content, bag, slot)
	live[bag] = live[bag] or {}
	if not live[bag][slot] then
		live[bag][slot] = createLiveSlot(content, bag, slot)
	else
		bagParent(content, bag)
	end
	return live[bag][slot]
end

-- The carried bags' slots are made ahead, outside combat, so that one first shown in combat (a
-- potion in a new bag) already has its IDs.
local function prepareCarriedSlots()
	local pe = Tradewright
	if InCombatLockdown() or not pe:IsBagWindowEnabled() then
		return
	end
	for bag = BACKPACK, pe:GetLastBagIndex() do
		for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
			pe:AcquireLiveBagSlot(nil, bag, slot)
		end
	end
end

local function setWaitingIDs()
	local waiting = waitingForIDs
	waitingForIDs = {}
	for _, button in ipairs(waiting) do
		setIDs(button)
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_REGEN_ENABLED" then
		setWaitingIDs()
	end
	prepareCarriedSlots()
end)

local function ownerText(pe, owner)
	local parts = {}
	if owner.bags > 0 then
		parts[#parts + 1] = string.format(L["%s bags"], pe:FormatNumberGrouped(owner.bags))
	end
	if owner.bank > 0 then
		parts[#parts + 1] = string.format(L["%s bank"], pe:FormatNumberGrouped(owner.bank))
	end
	return table.concat(parts, " · ")
end

-- Tooltip of a read-only slot: the item, then who holds how many.
local function showSavedTooltip(button)
	local pe, item = Tradewright, button.ahItem
	if not item then
		return
	end
	local owners, total = pe.TooltipLogic.Owners(pe:GetBagHoldings(), item.itemID)
	local rows = {}
	for _, owner in ipairs(owners) do
		rows[#rows + 1] = { owner.name, ownerText(pe, owner) }
	end
	rows[#rows + 1] = { L["All characters"], pe:FormatNumberGrouped(total) }
	local price = pe.GetItemMarketPrice and pe:GetItemMarketPrice(item.itemID)
	if price and price > 0 then
		rows[#rows + 1] = { L["Auction price each"], pe:FormatCopperShort(price) }
	end
	pe:ShowItemRowTooltip(button, item.itemID, rows, L["Stacks are added up per item. Log in on that character to move or use them."])
end

--- A plain slot that only shows an item: tooltip and shift-click to link, nothing else.
function Tradewright:AcquireReadOnlyBagSlot(content, index)
	readOnly[content] = readOnly[content] or {}
	local pool = readOnly[content]
	if not pool[index] then
		local pe = self
		local gold = self:GetTheme().gold
		local button = CreateFrame("Button", nil, content)
		addLook(button)
		button:SetHighlightTexture(WHITE)
		Tradewright:TintTexture(button:GetHighlightTexture(), gold, 0.12)
		button:SetScript("OnEnter", showSavedTooltip)
		button:SetScript("OnLeave", GameTooltip_Hide)
		button:SetScript("OnClick", function(self)
			if self.ahItem then
				pe:HandleItemRowModifiedClick(self.ahItem.itemID)
			end
		end)
		pool[index] = button
	end
	return pool[index]
end

local function updateCooldown(button, item)
	local name = button:GetName()
	local cooldown = button.Cooldown or (name and _G[name .. "Cooldown"])
	if not (cooldown and item.bag and CooldownFrame_Set and C_Container.GetContainerItemCooldown) then
		return
	end
	local start, duration, enable = C_Container.GetContainerItemCooldown(item.bag, item.slot)
	CooldownFrame_Set(cooldown, start or 0, duration or 0, enable or 0)
end

--- Cooldown sweep of a live slot; the only part of a drawn slot that changes without the item changing.
function Tradewright:UpdateBagSlotCooldown(button, item)
	updateCooldown(button, item)
end

--- Draw an item on a slot. `look.dim`: a search miss or an item of another bag than the hovered
--- one; `look.glow`: an item of the hovered bag; `look.selected`: a selected stack.
function Tradewright:SetBagSlotItem(button, item, look)
	local theme = self:GetTheme()
	local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[item.quality] or theme.borderStrong
	if look.glow or look.selected then
		color = theme.gold
	end
	button.ahSelect:SetShown(look.selected == true)
	button.ahNew:SetShown(item.isNew == true)
	button.ahQuest:SetShown(item.startsQuest == true)
	showLockMark(self, button, item)
	button.ahItem = item
	Tradewright:ColorTexture(button.ahBorder, color, 1)
	button.ahFill:Show()
	button.ahIcon:SetTexture(item.icon)
	button.ahIcon:SetDesaturated(item.locked == true)
	button.ahIcon:Show()
	Tradewright:ColorTextOnIcon(button.ahCount)
	button.ahCount:SetText(item.count > 1 and item.count or "")
	button.ahCount:Show()
	button:SetAlpha(look.dim and DIM_ALPHA or 1)
	updateCooldown(button, item)
end

--- Draw the free-slot tile: an empty slot showing how many normal slots are free.
function Tradewright:SetBagSlotFree(button, freeCount)
	button.ahItem = nil
	button.ahSelect:Hide()
	button.ahNew:Hide()
	button.ahQuest:Hide()
	button.ahLock:Hide()
	Tradewright:ColorTexture(button.ahBorder, "borderStrong", 1)
	button.ahFill:Show()
	button.ahIcon:Hide()
	Tradewright:ColorText(button.ahCount, "textMuted")
	button.ahCount:SetText(freeCount)
	button.ahCount:Show()
	button:SetAlpha(1)
end

-- A split stack lands on the cursor; with the bag window open it goes straight into the first free
-- slot instead, so the player does not have to find the free-slot tile. The redraw then files the
-- new stack under its category like any other. Only splits of carried bags, and never when no
-- normal slot is free (the stack then stays on the cursor).
local function placeSplitStack(bag)
	local pe = Tradewright
	local window = pe.ui.bagWindow
	if not (window and window:IsShown() and CursorHasItem()) or bag > pe:GetLastBagIndex() then
		return
	end
	local free = pe:ScanBags().firstFree
	if free then
		C_Container.PickupContainerItem(free.bag, free.slot)
	end
end

if C_Container and C_Container.SplitContainerItem then
	hooksecurefunc(C_Container, "SplitContainerItem", placeSplitStack)
end
