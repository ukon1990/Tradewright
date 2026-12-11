local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Bag window: header, character tabs, search, category headings with item
-- slots (or the item log), an optional bag row and a footer. The logged-in character's bags are live, and with the
-- bank open so are its bank and the warband bank; everything else is a read-only list from the
-- holdings in the inventory database.

local PAD = Tradewright.BagWindowLayout.pad
local GAP = 4
local HEADING = 18
local HEADING_GAP = 4
local GROUP_GAP = 8
local SECTION_GAP = 8
local MAX_TABS = 6
local MAX_SCREEN_SHARE = 0.85
local MODES = Tradewright.BagWindowLayout.modes
local MODE_TEXT = { bags = "bags", bank = "bank", both = L["bags and bank"] }
local EMPTY_TEXT = Tradewright.BagWindowLayout.emptyText
local LOG_EMPTY_TEXT = L["Nothing logged. Items are listed here from now on as they enter or leave this character's bags."]

local refreshPending = false

-- Which containers the view shows live: "bags", or with the bank open "bank" (the logged-in
-- character's Bank view) or "warband" (the Warband bank tab). nil: a saved, read-only list.
local function livePlace(pe, view)
	local bankOpen = pe:IsBankOpen()
	if view.tab == pe.BAG_WARBAND_KEY then
		return bankOpen and "warband" or nil
	elseif view.tab ~= view.current then
		return nil
	elseif view.mode == "bags" then
		return "bags"
	end
	return view.mode == "bank" and bankOpen and "bank" or nil
end

-- Bank beside the bags: the bank window (`view.window` "bank") shows only the logged-in character's
-- bank and the warband bank. The bag window beside it (`view.docked`) shows the logged-in
-- character's bags and log, and other characters' saved lists; the live bank is the bank window's.
-- modeShown and tabEntries follow the same rule. Returns true when the view was settled here.
local function settleBankSideBySide(pe, view)
	if view.window == "bank" then
		local warband = view.tab == pe.BAG_WARBAND_KEY and #pe:GetWarbandBagIDs() > 0
		view.tab = warband and view.tab or view.current
		view.mode = "bank"
		return true
	end
	if not view.docked then
		return false
	end
	if view.tab == pe.BAG_WARBAND_KEY then
		view.tab = view.current
	end
	if view.tab == view.current and view.mode ~= "log" then
		view.mode = "bags"
	end
	return view.tab == view.current
end

-- Modes that the tab does not have fall back: the warband bank is only a bank, All has no log,
-- and the logged-in character has no Both (its bags are live).
local function settleMode(pe, view)
	if settleBankSideBySide(pe, view) then
		return
	elseif view.tab == pe.BAG_WARBAND_KEY then
		view.mode = "bank"
	elseif view.tab == "all" and view.mode == "log" then
		view.mode = "both"
	elseif view.tab == view.current and view.mode == "both" then
		view.mode = "bags"
	end
end

local function scanView(pe, view)
	if view.place == "bank" then
		return pe:ScanBags(pe:GetBankBagIDs())
	elseif view.place == "warband" then
		return pe:ScanBags(pe:GetWarbandBagIDs())
	end
	return pe:ScanBags()
end

-- Settles what is being shown: falls back to the logged-in character and to modes that exist.
local function currentView(pe, f)
	local view = f.view
	view.current = pe:GetCharacterKey()
	local bank = pe.ui.bankWindow
	view.docked = f.kind == "bags" and bank ~= nil and bank:IsShown()
	local known = view.tab == "all" or view.window == "bank" or pe:GetBagHoldings()[view.tab] ~= nil
	if not known or (view.window ~= "bank" and not pe:GetSetting("bags.showCharacters", true)) then
		view.tab = view.current
	end
	settleMode(pe, view)
	view.place = livePlace(pe, view)
	view.live = view.place ~= nil
	view.columns = pe:GetSetting("bags.columns", 10)
	view.slot = pe:GetSetting("bags.slotSize", 36)
	view.innerWidth = view.columns * view.slot + (view.columns - 1) * GAP
	return view
end

-- The groups to draw. The live view ends with one tile standing for every free normal slot.
local function buildGroups(pe, view, scan)
	local items = view.live and scan.items or pe:GetSavedBagItems(view.tab, view.mode)
	local groups = pe.BagLogic.GroupItems(items)
	if view.live and scan.firstFree then
		if #groups == 0 then
			groups[1] = { key = "free", label = L["Empty bags"], items = {} }
		end
		groups[#groups].extra = { { free = true, bag = scan.firstFree.bag, slot = scan.firstFree.slot } }
	end
	return groups, #items
end

-- The bank window's tabs: the character's bank, and the warband bank where the game has one.
local function bankTabEntries(pe, view)
	local entries = { { key = view.current, label = L["Bank"] } }
	if #pe:GetWarbandBagIDs() > 0 then
		entries[2] = { key = pe.BAG_WARBAND_KEY, label = L["Warband bank"] }
	end
	return #entries > 1 and entries or {}
end

local function tabEntries(pe, view)
	if view.window == "bank" then
		return bankTabEntries(pe, view)
	end
	local characters = pe:GetBagHoldings()
	local keys = pe.BagLogic.TabOrder(characters, view.current, MAX_TABS, pe.BAG_WARBAND_KEY)
	if #keys < 2 or not pe:GetSetting("bags.showCharacters", true) then
		return {}
	end
	local entries = {}
	for _, key in ipairs(keys) do
		if not (view.docked and key == pe.BAG_WARBAND_KEY) then
			entries[#entries + 1] = { key = key, label = characters[key] and characters[key].name or key }
		end
	end
	entries[#entries + 1] = { key = "all", label = L["All"] }
	return entries
end

-- Drops the least recently seen characters until the tabs fit; "All" stays last.
local function trimTabs(f, entries)
	local total = 0
	for _, entry in ipairs(entries) do
		f.measure:SetText(entry.label)
		entry.width = math.ceil(f.measure:GetStringWidth()) + 16
		total = total + entry.width + GAP
	end
	while total > f:GetWidth() - 2 * PAD and #entries > 2 do
		total = total - table.remove(entries, #entries - 1).width - GAP
	end
end

local function createTab(pe, f)
	local button
	button = pe:CreateButton(f.tabs, "", function()
		f.view.tab = button.tabKey
		f.scroll:SetVerticalScroll(0)
		pe:RefreshBagWindow()
	end, { small = true })
	return button
end

-- Returns true when the tab row is shown.
local function refreshTabs(pe, f, view)
	local entries = tabEntries(pe, view)
	trimTabs(f, entries)
	local x = PAD
	for index, entry in ipairs(entries) do
		f.tabButtons[index] = f.tabButtons[index] or createTab(pe, f)
		local button = f.tabButtons[index]
		pe:SetButtonLabel(button, entry.label, true)
		button.tabKey = entry.key
		button:ClearAllPoints()
		button:SetPoint("LEFT", f.tabs, "LEFT", x, 0)
		pe:StyleShellButton(button, entry.key == view.tab)
		button:Show()
		x = x + button:GetWidth() + GAP
	end
	for index = #entries + 1, #f.tabButtons do
		f.tabButtons[index]:Hide()
	end
	f.tabs:SetShown(#entries > 0)
	return #entries > 0
end

-- The logged-in character has no Both (its bags are live); the warband bank is only a bank. The
-- bank window has no modes, and a docked bag window leaves the live bank to it.
local function modeShown(pe, view, key)
	if view.window == "bank" then
		return false
	elseif view.docked and view.tab == view.current and key ~= "log" then
		return key == "bags"
	elseif view.tab == pe.BAG_WARBAND_KEY then
		return key == "bank"
	elseif key == "log" then
		return view.tab ~= "all"
	end
	return not (view.tab == view.current and key == "both")
end

-- Bags | Bank | Both, right-aligned.
local function refreshModes(pe, f, view)
	local previous
	for index = #MODES, 1, -1 do
		local button = f.modeButtons[index]
		local shown = modeShown(pe, view, MODES[index].key)
		button:SetShown(shown)
		if shown then
			button:ClearAllPoints()
			if previous then
				button:SetPoint("RIGHT", previous, "LEFT", 1, 0)
			else
				button:SetPoint("RIGHT", f.toolbar, "RIGHT", 0, 0)
			end
			pe:StyleShellButton(button, MODES[index].key == view.mode)
			previous = button
		end
	end
	f.search:SetPoint("RIGHT", previous or f.toolbar, previous and "LEFT" or "RIGHT", previous and -8 or 0, 0)
end

local function headingText(pe, group, view)
	local text = group.label .. "  " .. pe:Colorize(#group.items, "textMuted")
	if group.key == "junk" and view.live and pe:GetSetting("bags.showJunkValue", true) then
		local value = pe.BagLogic.JunkValue(group.items)
		if value > 0 then
			text = text .. "  " .. pe:FormatCopperShort(value)
		end
	end
	return text
end

local function drawHeadings(pe, f, layout, view)
	for index, placed in ipairs(layout.headings) do
		f.headings[index] = f.headings[index] or pe:CreateHeading(f.content, "")
		local heading = f.headings[index]
		heading:ClearAllPoints()
		heading:SetPoint("TOPLEFT", f.content, "TOPLEFT", 0, -placed.y)
		heading:SetPoint("TOPRIGHT", f.content, "TOPRIGHT", 0, -placed.y)
		heading:SetText(headingText(pe, placed.group, view))
		heading:Show()
	end
	for index = #layout.headings + 1, #f.headings do
		f.headings[index]:Hide()
	end
end

local function slotLook(pe, view, item)
	local otherBag = view.hoverBag ~= nil and item.bag ~= view.hoverBag
	return {
		dim = otherBag or not pe.BagLogic.Matches(item, view.query),
		glow = view.hoverBag ~= nil and not otherBag,
		selected = pe:IsBagSlotSelected(item),
	}
end

-- Hides the slots of the last draw that this draw does not use again. Only slots still in this
-- window: a live slot moves to whichever window drew it last, and hiding it here would blank it
-- in the other window. A slot that stays is never hidden: the game closes the stack split popup
-- of a slot that hides.
local function hideUnusedSlots(f, used)
	for _, placed in ipairs(f.placed) do
		local parent = placed.button:GetParent()
		if not used[placed.button] and (parent == f.content or parent:GetParent() == f.content) then
			placed.button:Hide()
		end
	end
end

-- Whether the last draw still stands: same slots, same look, and every slot still in this window.
local function slotsUnchanged(f, signature)
	if f.slotSignature ~= signature then
		return false
	end
	for _, placed in ipairs(f.placed) do
		local parent = placed.button:GetParent()
		if not (parent == f.content or parent:GetParent() == f.content) then
			return false
		end
	end
	return true
end

local function slotSignature(pe, view, layout, freeCount)
	local parts = { tostring(view.slot), tostring(view.live), tostring(freeCount), tostring(pe:GetTheme()) }
	for _, placed in ipairs(layout.slots) do
		local item = placed.item
		local protected = item.bag ~= nil and pe:IsItemProtected(item.itemID)
		parts[#parts + 1] = pe.BagLogic.SlotSignature(placed, slotLook(pe, view, item), protected)
	end
	return table.concat(parts, "|")
end

local function drawSlots(pe, f, layout, view, freeCount)
	local signature = slotSignature(pe, view, layout, freeCount)
	if slotsUnchanged(f, signature) then
		for _, placed in ipairs(f.placed) do
			if view.live and placed.item.bag then
				pe:UpdateBagSlotCooldown(placed.button, placed.item)
			end
		end
		return
	end
	local old, used = f.placed, {}
	f.placed = {}
	for index, placed in ipairs(layout.slots) do
		local item = placed.item
		local button = view.live and pe:AcquireLiveBagSlot(f.content, item.bag, item.slot)
			or pe:AcquireReadOnlyBagSlot(f.content, index)
		used[button] = true
		button:SetSize(view.slot, view.slot)
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", f.content, "TOPLEFT", placed.x, -placed.y)
		if item.free then
			pe:SetBagSlotFree(button, freeCount)
		else
			pe:SetBagSlotItem(button, item, slotLook(pe, view, item))
		end
		button:Show()
		f.placed[index] = { button = button, item = item }
	end
	hideUnusedSlots({ placed = old, content = f.content }, used)
	f.slotSignature = signature
	f.empty:SetShown(#layout.slots == 0)
end

-- Footer gold: this character's, and the total when there is more than one character.
local function goldText(pe, money)
	local rows, total = pe.BagLogic.GoldByCharacter(pe:GetBagHoldings())
	if #rows < 2 then
		return pe:FormatCopperShort(money)
	end
	return string.format(L["%s  ·  All %s"], pe:FormatCopperShort(money), pe:FormatCopperShort(total))
end

-- Right of the footer on a read-only tab: when it was seen, and its gold (All: the total).
local function savedFootText(pe, view, record)
	if not record then
		return string.format(L["All %s"], pe:FormatCopperShort(select(2, pe.BagLogic.GoldByCharacter(pe:GetBagHoldings()))))
	end
	local seenAt = view.mode == "bank" and record.bankSeenAt or record.seenAt
	local seen = seenAt and (string.format(L["Seen %s"], pe:FormatShortTime(seenAt))) or L["Bank not seen yet"]
	return record.money and (seen .. "  ·  " .. pe:FormatCopperShort(record.money)) or seen
end

-- Make room sits left of the footer text once no normal slot is left.
local function showDropButton(f, full)
	f.dropButton:SetShown(full)
	f.footLeft:SetPoint("LEFT", f.footLeft:GetParent(), "LEFT", PAD + (full and f.dropButton:GetWidth() + 8 or 0), 0)
end

local function freeText(totals, full)
	local free = full and L["Bags full"] or string.format(L["%d free"], totals.free)
	if totals.reagentFree > 0 then
		free = free .. string.format(L[" · %d in reagent bag"], totals.reagentFree)
	end
	return free
end

local function refreshLogTexts(pe, f, view, rowCount)
	local record = pe:GetBagHoldings()[view.tab]
	f.meta:SetText(string.format(L["%s · item log"], (record and record.name or view.tab)))
	local entries = rowCount .. " " .. pe:Plural(rowCount, "entry", "entries")
	f.footLeft:SetText(string.format(L["%s · last %d days"], entries, pe:GetItemLogLimits().days))
	f.footRight:SetText(view.tab == view.current and goldText(pe, GetMoney()) or "")
end

-- Header and footer lines. `totals`: BagLogic.BagTotals of the carried bags.
local function refreshTexts(pe, f, view, totals, itemCount)
	local full = view.place == "bags" and totals.free == 0
	showDropButton(f, full)
	if view.mode == "log" then
		refreshLogTexts(pe, f, view, itemCount)
		return
	end
	if view.live then
		f.meta:SetText(string.format(L["%d / %d slots"], totals.used, totals.slots))
		f.footLeft:SetText(freeText(totals, full))
		f.footRight:SetText(goldText(pe, GetMoney()))
		return
	end
	local record = pe:GetBagHoldings()[view.tab]
	local name = view.tab == "all" and L["All characters"] or (record and record.name or view.tab)
	f.meta:SetText(string.format(L["%s · read-only"], name))
	f.footLeft:SetText(string.format(L["%d items · %s"], itemCount, MODE_TEXT[view.mode]))
	f.footRight:SetText(savedFootText(pe, view, record))
end

-- The row of bags the view can show: its setting and the setting's default; nil for a saved list.
local function rowSetting(pe, view)
	if view.place == "bags" then
		return "bags.showBagRow", false
	elseif view.place and pe:HasBankRow() then
		return "bags.showBankRow", true
	end
end

local function isRowShown(pe, view)
	local path, default = rowSetting(pe, view)
	return path ~= nil and pe:GetSetting(path, default) == true
end

--- The header's bags button: show or hide the row of bags of what the window shows.
function Tradewright:ToggleBagRow(f)
	local path, default = rowSetting(self, f.view)
	if path then
		self:SetSetting(path, not self:GetSetting(path, default))
		self:RefreshBagWindow()
	end
end

local function refreshRowButton(pe, f, view, showRow)
	local atBank = view.place == "bank" or view.place == "warband"
	pe:SetButtonLabel(f.rowButton, atBank and L["Bank bags"] or L["Equipped bags"], true)
	f.rowButton:SetEnabled(rowSetting(pe, view) ~= nil)
	pe:SetButtonPrimary(f.rowButton, showRow)
end

-- The carried bags have one row, the bank and the warband bank another, in the same spot.
local function refreshRows(pe, f, view, showRow, bags)
	local carried = view.place == "bags"
	f.bagRow:SetShown(showRow and carried)
	f.bankRow:SetShown(showRow and not carried)
	if showRow and carried then
		pe:RefreshBagRow(f.bagRow, bags, view.innerWidth)
	elseif showRow then
		pe:RefreshBankRow(f.bankRow, view.place, bags, view.innerWidth)
	end
end

-- Sizes the window around the content: `parts` = { hasTabs, hasBar, showRow, contentHeight, bags }.
local function applyLayout(pe, f, view, parts)
	local size = pe:GetTheme().size
	local top = size.header + (parts.hasTabs and size.tabs or 0) + PAD
	f.toolbar:ClearAllPoints()
	f.toolbar:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -top)
	f.toolbar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -top)
	top = top + size.control + SECTION_GAP
	if parts.hasBar then
		f.selectBar:ClearAllPoints()
		f.selectBar:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -top)
		f.selectBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -top)
		top = top + size.control + SECTION_GAP
	end
	local bottom = size.footer + PAD + (parts.showRow and (pe.BAG_ROW_HEIGHT + SECTION_GAP) or 0)
	local room = UIParent:GetHeight() * MAX_SCREEN_SHARE - top - bottom
	local bodyHeight = math.max(view.slot, math.min(parts.contentHeight, room))
	f.scroll:ClearAllPoints()
	f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -top)
	f.scroll:SetSize(view.innerWidth, bodyHeight)
	f.content:SetSize(view.innerWidth, math.max(parts.contentHeight, bodyHeight))
	local maxScroll = f.content:GetHeight() - bodyHeight
	if f.scroll:GetVerticalScroll() > maxScroll then
		f.scroll:SetVerticalScroll(maxScroll)
	end
	refreshRows(pe, f, view, parts.showRow, parts.bags)
	f:SetHeight(top + bodyHeight + bottom)
	Tradewright.UpdateBagWindowThumb(f)
end

-- Draws the view's item slots under their headings. Returns the content height and the item count.
local function drawItems(pe, f, view, scan, totals)
	local groups, itemCount = buildGroups(pe, view, scan)
	local layout = pe.BagLogic.Layout(groups, {
		columns = view.columns, slot = view.slot, gap = GAP, heading = HEADING, headingGap = HEADING_GAP, groupGap = GROUP_GAP,
	})
	pe:HideBagLog()
	f.empty:SetText(EMPTY_TEXT)
	drawHeadings(pe, f, layout, view)
	drawSlots(pe, f, layout, view, totals.free)
	return layout.height, itemCount
end

-- Draws the item log in place of the slots. Returns the content height and the row count.
local function drawLog(pe, f, view)
	drawHeadings(pe, f, { headings = {} }, view)
	drawSlots(pe, f, { slots = {} }, view, 0)
	local height, rowCount = pe:DrawBagLog(f, view)
	f.empty:SetText(LOG_EMPTY_TEXT)
	f.empty:SetShown(rowCount == 0)
	return height, rowCount
end

local function refreshWindow(self, f)
	local view = currentView(self, f)
	local scan = scanView(self, view)
	self:SyncBagSelection(view, scan.items)
	local totals = self.BagLogic.BagTotals(scan.bags)
	local showRow = isRowShown(self, view)
	f:SetWidth(view.innerWidth + 2 * PAD)
	local hasTabs = refreshTabs(self, f, view)
	refreshModes(self, f, view)
	local draw = view.mode == "log" and drawLog or drawItems
	local contentHeight, itemCount = draw(self, f, view, scan, totals)
	refreshTexts(self, f, view, totals, itemCount)
	refreshRowButton(self, f, view, showRow)
	if f.kind == "bags" then
		self:RefreshBagStashButton(f)
	end
	applyLayout(self, f, view, {
		hasTabs = hasTabs, hasBar = self:RefreshBagSelectBar(f.selectBar), showRow = showRow, contentHeight = contentHeight,
		bags = scan.bags,
	})
end

--- Redraw the bag window, and the bank window beside it, from the bags or the saved lists. A
--- hidden window is left alone.
function Tradewright:RefreshBagWindow()
	for _, f in ipairs(self:GetBagWindows()) do
		if f:IsShown() then
			refreshWindow(self, f)
		end
	end
	self:UpdateBagCatcher()
end

--- The windows built so far, in a fixed order: the bank window first, then the bag window.
function Tradewright:GetBagWindows()
	local windows = {}
	for _, f in ipairs({ self.ui.bankWindow or false, self.ui.bagWindow or false }) do
		if f then
			windows[#windows + 1] = f
		end
	end
	return windows
end

--- Redraw on the next frame, once, however many events asked for it.
function Tradewright:RequestBagWindowRefresh()
	local bags, bank = self.ui.bagWindow, self.ui.bankWindow
	if refreshPending or not ((bags and bags:IsShown()) or (bank and bank:IsShown())) then
		return
	end
	refreshPending = true
	C_Timer.After(0, function()
		refreshPending = false
		Tradewright:RefreshBagWindow()
	end)
end

-- With a controller the marker starts on the first bag slot.
local function isBagSlot(control)
	return control.gamepadSecureClick == true
end

--- Show or hide the window. Opening always starts on the logged-in character's bags.
function Tradewright:SetBagWindowShown(shown)
	local f = self.ui.bagWindow
	if not shown then
		if f then
			f:Hide()
		end
		return
	end
	f = self:EnsureBagWindow()
	local opening = not f:IsShown()
	if opening then
		f.view.tab, f.view.mode, f.view.hoverBag = self:GetCharacterKey(), "bags", nil
		f.scroll:SetVerticalScroll(0)
		f:Show()
	end
	self:RefreshBagWindow()
	if opening and self.FocusGamepadWindow then
		self:FocusGamepadWindow(f, isBagSlot)
	end
end

--- The bank was opened: show the window on the logged-in character's Bank view.
function Tradewright:ShowBagBank()
	self:SetBagWindowShown(true)
	local f = self.ui.bagWindow
	f.view.tab, f.view.mode = self:GetCharacterKey(), "bank"
	f.scroll:SetVerticalScroll(0)
	self:RefreshBagWindow()
end

--- The bank was closed: a view of the bank goes back to the bags.
function Tradewright:LeaveBagBank()
	local f = self.ui.bagWindow
	if f and f.view.place ~= "bags" and f.view.live then
		f.view.tab, f.view.mode = self:GetCharacterKey(), "bags"
	end
	self:RequestBagWindowRefresh()
end

--- Light the items of one bag in window `f` (its bag or bank row is hovered), or none with nil.
function Tradewright:SetBagHover(f, bag)
	if f.view.hoverBag ~= bag then
		f.view.hoverBag = bag
		self:RequestBagWindowRefresh()
	end
end
