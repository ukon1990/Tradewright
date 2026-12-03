local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The Supplies tab: the supply list grouped by the character who needs each item, with how many it
-- has got, how to get the rest and its price, and the selected row in the side pane
-- (Tradewright_SupplyDetailPane.lua). The rows come from GetSupplyRows (saved rows plus restock
-- rows); the Add to supplies window adds them.
local SL = Tradewright.SupplyListLogic

local PAD = 12
local GAP = 8
local PANE_WIDTH = 300
local ANYONE = "anyone"
local STATUS_BADGE = {
	open = { L["Open"], "textMuted" }, partly = { L["Partly done"], "info" }, sent = { L["Sent"], "gold" },
	stocked = { L["Stocked up"], "success" },
}
local STATUS_FILTERS = {
	{ value = "open", label = L["Not stocked up"] }, { value = "stocked", label = L["Stocked up"] }, { value = "all", label = L["All"] },
}

local function characterName(characterKey)
	return tostring(characterKey):match("^[^%-]+") or tostring(characterKey)
end

--- "Brannoc", or "Brannoc (you)" for the logged-in character.
function Tradewright:SupplyCharacterName(characterKey)
	local name = characterName(characterKey)
	return characterKey == self:GetCharacterKey() and string.format(L["%s (you)"], name) or name
end

--- How the row's item is got, for the list and the side pane: "Vendor", "Craft · Brannoc", "Bånkey has 24".
function Tradewright:SupplyPlaceText(place)
	if not place then
		return "-"
	elseif place.kind == "here" then
		return L["In your bags"]
	elseif place.kind == "character" then
		return string.format(L["%s has %s"], characterName(place.characterKey), self:FormatNumberGrouped(place.quantity))
	elseif place.kind == "craft" then
		return string.format(L["Craft · %s"], characterName(place.characterKey))
	end
	return place.kind == "vendor" and L["Vendor"] or L["Auction house"]
end

-- How many the character has or will have: ready in these bags, in the mail to it, or stocked up.
local function gotCount(row)
	return math.min(row.quantity or 0, (row.here or 0) + SL.Done(row))
end

-- The item cell's second line: who added the row and when, or that it is a restock row.
local function addedText(pe, row)
	if row.restock then
		return L["Restock · from Settings › Protected items"]
	end
	local age = pe.TooltipLogic.AgeText(math.max(0, time() - (row.addedAt or 0)))
	return string.format(L["Added on %s · %s"], characterName(row.addedBy or row.forCharacter), age)
end

-- The item column; group rows ("For Brannoc · 3 items") show in gold in place of an item.
local function itemColumn(pe)
	local column = pe:ItemColumn({ minWidth = 180, flex = 1, sortable = false,
		getDetail = function(row) return not row.group and addedText(pe, row) or nil end })
	local update = column.updateCell
	column.updateCell = function(cell, row)
		cell.icon:SetShown(not row.group)
		if not row.group then
			return update(cell, row)
		end
		cell.name:SetText(string.format(L["For %s · %d %s"], row.label, row.count, pe:Plural(row.count, "item")))
		Tradewright:ColorText(cell.name, pe:GetTheme().gold)
		cell.detail:Hide()
	end
	return column
end

-- The status as a badge, left in its cell.
local function statusColumn(pe)
	return { id = "status", label = L["Status"], width = 96, sortable = false,
		createCell = function(rowFrame)
			local cell = CreateFrame("Frame", nil, rowFrame)
			cell.badge = pe:CreateBadge(cell)
			cell.badge:SetPoint("LEFT", cell, "LEFT", 4, 0)
			return cell
		end,
		updateCell = function(cell, row)
			local badge = not row.group and STATUS_BADGE[SL.Status(row)]
			cell.badge:SetBadge(badge and badge[1] or nil, badge and badge[2] or nil)
		end,
	}
end

local function textColumn(id, label, width, text)
	return { id = id, label = label, width = width, sortable = false,
		getText = function(row) return row.group and "" or text(row) end }
end

local function numberColumn(pe, id, label, value)
	return { id = id, label = label, width = 48, justifyH = "RIGHT", sortable = false,
		getText = function(row) return row.group and "" or pe:FormatNumberGrouped(value(row)) end }
end

local function eachText(pe, row)
	local place = row.place
	if not (place and place.price) then
		return "-"
	end
	local money = place.price == 0 and L["free"] or pe:FormatCopperShort(math.ceil(place.price))
	return place.atLeast and string.format(L["at least %s"], money) or money
end

local function createTable(pe, panel)
	panel.table = pe:CreateReusableTable(panel, {
		autoFitToScroll = true, rowHeight = 30, footer = true,
		onRowEnter = function(rowFrame, row) if row and not row.group then pe:ShowSupplyRowTooltip(rowFrame, row) end end,
		onRowLeave = GameTooltip_Hide,
		onRowClick = function(_, row) if row and not row.group then pe:SelectSupplyRow(row) end end,
		isRowSelected = function(row) return row ~= nil and row == panel.selected end,
		emptyTitle = L["No supplies needed"],
		emptyHint = L["Add an item, or Shift-Ctrl-click one anywhere in the game."],
	})
	panel.table:SetColumns({
		itemColumn(pe),
		numberColumn(pe, "quantity", L["Want"], function(row) return row.quantity end),
		numberColumn(pe, "got", L["Got"], gotCount),
		textColumn("place", L["Get it by"], 130, function(row)
			local text = pe:SupplyPlaceText(row.place)
			return row.place and row.place.kind == "craft" and pe:Colorize(text, "gold") or text
		end),
		textColumn("each", L["Each"], 80, function(row) return eachText(pe, row) end),
		statusColumn(pe),
	})
end

local function characterOptions(pe)
	local options = { { value = ANYONE, label = L["Needed by anyone"] } }
	for _, characterKey in ipairs(pe:GetRealmCharacterKeys()) do
		options[#options + 1] = { value = characterKey, label = characterName(characterKey) }
	end
	return options
end

local function filterDropdown(pe, panel, field, width, options)
	return pe:CreateSingleSelectDropdown(panel, {
		width = width,
		getOptions = type(options) == "function" and options or function() return options end,
		getValue = function() return panel[field] end,
		setValue = function(value) panel[field] = value end,
		onChanged = function() pe:RefreshSuppliesTab() end,
	})
end

local function resetFilters(pe, panel)
	panel.filter, panel.status, panel.search = ANYONE, "open", ""
	panel.searchBox:SetText("")
	pe:RefreshSuppliesTab()
end

local function createToolbar(pe, panel)
	panel.filter, panel.status, panel.search = ANYONE, "open", ""
	panel.addButton = pe:CreateButton(panel, L["Add item"], function() pe:ShowSupplyWindow() end, { primary = true })
	panel.addButton:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, -PAD)
	panel.resetButton = pe:CreateButton(panel, L["Reset"], function() resetFilters(pe, panel) end)
	panel.resetButton:SetPoint("RIGHT", panel.addButton, "LEFT", -GAP, 0)
	panel.statusDropdown = filterDropdown(pe, panel, "status", 130, STATUS_FILTERS)
	panel.statusDropdown:SetPoint("RIGHT", panel.resetButton, "LEFT", -GAP, 0)
	panel.filterDropdown = filterDropdown(pe, panel, "filter", 150, function() return characterOptions(pe) end)
	panel.filterDropdown:SetPoint("RIGHT", panel.statusDropdown, "LEFT", -GAP, 0)
	panel.searchBox = pe:CreateSearchBox(panel, L["Search item or character"], function(text)
		panel.search = text
		pe:RefreshSuppliesTab()
	end)
	panel.searchBox:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD + 4, -PAD - 2)
	panel.searchBox:SetPoint("RIGHT", panel.filterDropdown, "LEFT", -GAP, 0)
end

function Tradewright:EnsureSuppliesPanel(container)
	local ui = self.ui
	if ui.suppliesPanel then
		return ui.suppliesPanel
	end
	local panel = CreateFrame("Frame", nil, container)
	panel:SetAllPoints()
	ui.suppliesPanel = panel
	createToolbar(self, panel)
	panel.pane = self:CreateSupplyDetailPane(panel)
	panel.pane:SetWidth(PANE_WIDTH)
	panel.pane:SetPoint("TOPRIGHT", panel.addButton, "BOTTOMRIGHT", 0, -10)
	panel.pane:SetPoint("BOTTOM", panel, "BOTTOM", 0, PAD)
	createTable(self, panel)
	panel.table.frame:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -PAD - 36)
	panel.table.frame:SetPoint("BOTTOMRIGHT", panel.pane, "BOTTOMLEFT", -GAP, 0)
	return panel
end

-- The panel is anchored once in EnsureSuppliesPanel; a theme change has nothing to move.
function Tradewright:LayoutSuppliesPanel()
end

local function matchesFilters(panel, row)
	local stocked = SL.IsStocked(row)
	if panel.status == "open" and stocked or panel.status == "stocked" and not stocked then
		return false
	elseif panel.filter ~= ANYONE and row.forCharacter ~= panel.filter then
		return false
	end
	local search = (panel.search or ""):lower()
	return search == "" or row.name:lower():find(search, 1, true) ~= nil
		or characterName(row.forCharacter):lower():find(search, 1, true) ~= nil
end

local function sortByCharacterThenName(a, b)
	if a.forCharacter ~= b.forCharacter then
		return a.forCharacter < b.forCharacter
	end
	return a.name < b.name
end

-- The rows that pass the filters, each with its place and facts, sorted by character and name.
local function matchingRows(pe, panel)
	local rows = {}
	for _, row in ipairs(pe:GetSupplyRows(panel.status ~= "open")) do
		row.name = pe:GetItemDisplayName(row.itemID)
		if matchesFilters(panel, row) then
			if not SL.IsStocked(row) then
				row.place, row.facts = pe:GetSupplyPlace(row)
			end
			rows[#rows + 1] = row
		end
	end
	table.sort(rows, sortByCharacterThenName)
	return rows
end

-- The rows with a group row before each character's: { group = true, label, count }.
local function withGroupRows(pe, rows)
	local shown, group = {}, nil
	for _, row in ipairs(rows) do
		if not group or group.forCharacter ~= row.forCharacter then
			group = { group = true, forCharacter = row.forCharacter, label = pe:SupplyCharacterName(row.forCharacter), count = 0 }
			shown[#shown + 1] = group
		end
		group.count = group.count + 1
		shown[#shown + 1] = row
	end
	return shown
end

-- What crafting saves on the rest of a row, 0 when it is not crafted.
local function craftSaving(row)
	local perUnit = row.facts and SL.CraftSaving(row.place, row.facts)
	return (perUnit or 0) * SL.Outstanding(row)
end

-- "N still needed · N ready to mail from here", and what crafting saves on the open rows.
local function footerTexts(pe, rows)
	local open, ready, saving = 0, 0, 0
	for _, row in ipairs(rows) do
		open = open + (SL.IsStocked(row) and 0 or 1)
		ready = ready + ((row.here or 0) > 0 and 1 or 0)
		saving = saving + craftSaving(row)
	end
	local left = string.format(L["%d still needed · %d ready to mail from here"], open, ready)
	local right = saving > 0 and string.format(L["Saving %s by crafting"], pe:FormatCopperShort(math.floor(saving))) or ""
	return left, right
end

-- Rows are new copies at every refresh: the selection follows its saved row (restock rows by item
-- and character), or is dropped when that row is gone.
local function findSameRow(rows, selected)
	if not selected then
		return nil
	end
	for _, row in ipairs(rows) do
		local same = selected.saved and row.saved == selected.saved
			or (selected.restock and row.restock and row.itemID == selected.itemID and row.forCharacter == selected.forCharacter)
		if same then
			return row
		end
	end
	return nil
end

function Tradewright:RefreshSuppliesTab()
	local panel = self.ui and self.ui.suppliesPanel
	if not (panel and panel:IsVisible()) then
		return
	end
	panel.filterDropdown:RefreshText()
	panel.statusDropdown:RefreshText()
	local rows = matchingRows(self, panel)
	panel.selected = findSameRow(rows, panel.selected)
	panel.table:SetRows(withGroupRows(self, rows))
	panel.table:Refresh()
	panel.table:SetFooterText(footerTexts(self, rows))
	self:RefreshSupplyDetailPane(panel.pane, panel.selected)
end

function Tradewright:SelectSupplyRow(row)
	local panel = self.ui.suppliesPanel
	panel.selected = row
	panel.table:Refresh()
	self:RefreshSupplyDetailPane(panel.pane, row)
end

function Tradewright:RemoveSelectedSupplyRow()
	local row = self.ui.suppliesPanel.selected
	if row and not row.restock then
		self:RemoveSupplyRow(row)
	end
end

function Tradewright:MarkSelectedSupplyRowDone()
	local row = self.ui.suppliesPanel.selected
	if row and not row.restock then
		self:MarkSupplyRowDone(row)
	end
end

-- Who else holds the item, as "Bånkey 24 · Tindra 3".
local function holdersText(pe, itemID)
	local parts = {}
	for _, holder in ipairs(pe:GetItemHoldersOnOtherCharacters(itemID)) do
		parts[#parts + 1] = string.format("%s %s", characterName(holder.characterKey), pe:FormatNumberGrouped(holder.quantity))
	end
	return #parts > 0 and table.concat(parts, " · ") or "-"
end

--- The item tooltip with the row's facts and every place to get the rest.
function Tradewright:ShowSupplyRowTooltip(owner, row)
	local facts = row.facts or self:GetSupplyPlaceFacts(row.itemID)
	local money = function(copper) return copper and self:FormatCopperShort(math.ceil(copper)) or "-" end
	self:ShowItemTooltip(owner, row.itemID, {
		{ L["For"], self:SupplyCharacterName(row.forCharacter) },
		{ L["Still needed"], self:FormatNumberGrouped(SL.Outstanding(row)) },
		{ L["Vendor"], facts.soldByVendor and money(facts.vendorPrice) or L["Not known"] },
		{ L["Auction house"], money(facts.auctionPrice) },
		{ L["Craft"], facts.crafter and money(facts.craftCost) or L["No recipe"] },
		{ L["Other characters"], holdersText(self, row.itemID) },
	}, row.restock and L["Restock: the bank character cannot fill this character up to its keep amount."]
		or L["At a mailbox, the mail panel sends what your bags hold of it."])
end

--- Opens the Tradewright window on the Supplies tab.
function Tradewright:OpenSuppliesTab()
	if not self.ui.mainFrame then
		self:CreateDashboardFrame()
	end
	self.ui.mainFrame:Show()
	self:ShowDashboardTab("supplies")
end

-- The character key whose first name is `name` (any case), the logged-in character when nil.
local function characterByName(pe, name)
	if not name then
		return pe:GetCharacterKey()
	end
	for _, characterKey in ipairs(pe:GetRealmCharacterKeys()) do
		if characterName(characterKey):lower() == name:lower() then
			return characterKey
		end
	end
	return nil
end

--- `/tw supplies` opens the tab; `/tw supplies add <item> [count] [character]` puts an item on the list.
function Tradewright:HandleSuppliesSlash(rest)
	local command, args = tostring(rest or ""):match("^(%S*)%s*(.-)$")
	if command:lower() ~= "add" then
		self:OpenSuppliesTab()
		return
	end
	local parsed = SL.ParseAddCommand(args)
	local forCharacter = parsed and characterByName(self, parsed.characterName)
	if not parsed then
		self:PrintMessage(L["Usage: /tw supplies add <item link or ID> [count] [character]"])
	elseif not forCharacter then
		self:PrintMessage(string.format(L["No character called %s on this realm."], parsed.characterName))
	elseif self:AddSupplyItem(parsed.itemID, parsed.quantity, forCharacter) then
		self:PrintMessage(string.format(L["Supplies: %s × %s for %s."], self:GetItemDisplayName(parsed.itemID),
			self:FormatNumberGrouped(parsed.quantity), characterName(forCharacter)))
	end
end
