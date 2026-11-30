local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The Supplies tab: the supply list, one row per item and character who needs it, with how much is
-- ready in these bags, sent and stocked up, and the best place to get the rest. The rows come from
-- GetSupplyRows (saved rows plus restock rows); the Add to supplies window adds them.
local SL = Tradewright.SupplyListLogic

local PAD = 12
local ANYONE = "anyone"
local STATUS_TEXT = {
	open = { L["Open"], "textMuted" }, partly = { L["Partly done"], "info" }, sent = { L["Sent"], "gold" },
	stocked = { L["Stocked up"], "success" },
}

local function characterName(characterKey)
	return tostring(characterKey):match("^[^%-]+") or tostring(characterKey)
end

local function auctionPrice(pe, itemID)
	return pe.GetNativeAhPrice and pe:GetNativeAhPrice(itemID) or nil
end

-- What is known about getting an item: who holds it, a vendor and its price, the auction price.
local function placeFacts(pe, itemID)
	local facts = { holders = pe:GetItemHoldersOnOtherCharacters(itemID), auctionPrice = auctionPrice(pe, itemID) }
	local advice = pe.GetCartVendorAdvice and pe:GetCartVendorAdvice({ itemID = itemID, estimatedUnitPrice = facts.auctionPrice })
	facts.soldByVendor, facts.vendorPrice = advice ~= nil, advice and advice.price
	return facts
end

local function placeText(pe, place)
	if not place then
		return "-"
	elseif place.kind == "here" then
		return L["In your bags"]
	elseif place.kind == "character" then
		return string.format(L["%s has %s"], characterName(place.characterKey), pe:FormatNumberGrouped(place.quantity))
	end
	local label = place.kind == "vendor" and L["Vendor"] or L["Auction house"]
	return place.price and string.format("%s · %s", label, pe:FormatCopperShort(math.ceil(place.price))) or label
end

local function statusText(pe, row)
	local status = STATUS_TEXT[SL.Status(row)]
	return pe:Colorize(status[1], status[2])
end

local function forText(pe, row)
	local name = characterName(row.forCharacter)
	if row.forCharacter == pe:GetCharacterKey() then
		name = string.format(L["%s (you)"], name)
	end
	return row.restock and string.format(L["%s · restock"], name) or name
end

local function numberColumn(pe, id, label, value)
	return pe:NumberColumn({ id = id, label = label, width = 60, value = value,
		format = function(number) return pe:FormatNumberGrouped(number) end })
end

local function createTable(pe, panel)
	panel.table = pe:CreateReusableTable(panel, {
		autoFitToScroll = true, rowHeight = 26, footer = true,
		onRowEnter = function(rowFrame, row) pe:ShowSupplyRowTooltip(rowFrame, row) end,
		onRowLeave = GameTooltip_Hide,
		onRowClick = function(_, row) pe:SelectSupplyRow(row) end,
		emptyTitle = L["No supplies needed"],
		emptyHint = L["Add an item, or Shift-Ctrl-click one anywhere in the game."],
	})
	panel.table:SetColumns({
		pe:ItemColumn({ minWidth = 180, flex = 1 }),
		{ id = "for", label = L["For"], width = 130, getText = function(row) return forText(pe, row) end },
		numberColumn(pe, "quantity", L["Want"], function(row) return row.quantity end),
		numberColumn(pe, "here", L["In bags"], function(row) return row.here end),
		numberColumn(pe, "sent", L["Sent"], function(row) return row.sent end),
		numberColumn(pe, "stocked", L["Stocked"], function(row) return row.stocked end),
		{ id = "place", label = L["Best place"], width = 150, getText = function(row) return placeText(pe, row.place) end },
		{ id = "status", label = L["Status"], width = 90, getText = function(row) return statusText(pe, row) end },
	})
end

local function characterOptions(pe)
	local options = { { value = ANYONE, label = L["Needed by anyone"] } }
	for _, characterKey in ipairs(pe:GetRealmCharacterKeys()) do
		options[#options + 1] = { value = characterKey, label = characterName(characterKey) }
	end
	return options
end

local function createToolbar(pe, panel)
	panel.addButton = pe:CreateButton(panel, L["Add item"], function() pe:ShowSupplyWindow() end, { primary = true })
	panel.addButton:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -PAD)
	panel.filter = ANYONE
	panel.filterDropdown = pe:CreateSingleSelectDropdown(panel, {
		width = 170,
		getOptions = function() return characterOptions(pe) end,
		getValue = function() return panel.filter end,
		setValue = function(value) panel.filter = value end,
		onChanged = function() pe:RefreshSuppliesTab() end,
	})
	panel.filterDropdown:SetPoint("LEFT", panel.addButton, "RIGHT", 12, 0)
	panel.showStocked = pe:CreateCheckbox(panel, L["Show stocked up"], function() pe:RefreshSuppliesTab() end)
	panel.showStocked:SetPoint("LEFT", panel.filterDropdown, "RIGHT", 12, 0)
	panel.intro = pe:CreateText(panel, "GameFontHighlightSmall", "textMuted")
	panel.intro:SetPoint("LEFT", panel.showStocked, "RIGHT", 120, 0)
	panel.intro:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
	panel.intro:SetJustifyH("RIGHT")
	panel.intro:SetText(L["Buy anywhere; the mail panel sends it on."])
end

local function createActions(pe, panel)
	panel.removeButton = pe:CreateButton(panel, L["Remove"], function() pe:RemoveSelectedSupplyRow() end)
	panel.removeButton:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -PAD, PAD)
	panel.doneButton = pe:CreateButton(panel, L["Mark as stocked up"], function() pe:MarkSelectedSupplyRowDone() end)
	panel.doneButton:SetPoint("RIGHT", panel.removeButton, "LEFT", -8, 0)
	panel.vendorButton = pe:CreateButton(panel, L["Way to a vendor"], function()
		local row = panel.selected
		if row then
			pe:ShowVendorWaypoint(row.itemID)
		end
	end)
	panel.vendorButton:SetPoint("RIGHT", panel.doneButton, "LEFT", -8, 0)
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
	createActions(self, panel)
	createTable(self, panel)
	panel.table.frame:SetPoint("TOPLEFT", panel.addButton, "BOTTOMLEFT", 0, -10)
	panel.table.frame:SetPoint("BOTTOMRIGHT", panel.removeButton, "TOPRIGHT", 0, 10)
	panel.table.frame:SetPoint("LEFT", panel, "LEFT", PAD, 0)
	return panel
end

-- The panel is anchored once in EnsureSuppliesPanel; a theme change has nothing to move.
function Tradewright:LayoutSuppliesPanel()
end

local function visibleRows(pe, panel)
	local rows = {}
	for _, row in ipairs(pe:GetSupplyRows(panel.showStocked.check:GetChecked())) do
		if panel.filter == ANYONE or row.forCharacter == panel.filter then
			row.name = pe:GetItemDisplayName(row.itemID)
			row.place = not SL.IsStocked(row) and SL.BestPlace(row, placeFacts(pe, row.itemID)) or nil
			rows[#rows + 1] = row
		end
	end
	table.sort(rows, function(a, b)
		if a.forCharacter ~= b.forCharacter then
			return a.forCharacter < b.forCharacter
		end
		return a.name < b.name
	end)
	return rows
end

local function footerText(rows)
	local open, ready = 0, 0
	for _, row in ipairs(rows) do
		open = open + (SL.IsStocked(row) and 0 or 1)
		ready = ready + ((row.here or 0) > 0 and 1 or 0)
	end
	return string.format(L["%d still needed · %d ready to mail from here"], open, ready)
end

local function refreshActions(panel)
	local row = panel.selected
	local saved = row ~= nil and not row.restock
	panel.removeButton:SetEnabled(saved)
	panel.doneButton:SetEnabled(saved and not SL.IsStocked(row))
	panel.vendorButton:SetEnabled(row ~= nil and row.place ~= nil and row.place.kind == "vendor")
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
	local rows = visibleRows(self, panel)
	panel.selected = findSameRow(rows, panel.selected)
	panel.table:SetRows(rows)
	panel.table:SetSelectedRow(panel.selected)
	panel.table:Refresh()
	panel.table:SetFooterText(footerText(rows), L["Restock rows come from Settings › Protected items."])
	refreshActions(panel)
end

function Tradewright:SelectSupplyRow(row)
	local panel = self.ui.suppliesPanel
	panel.selected = row
	panel.table:SetSelectedRow(row)
	refreshActions(panel)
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
	local facts = placeFacts(self, row.itemID)
	local money = function(copper) return copper and self:FormatCopperShort(math.ceil(copper)) or "-" end
	self:ShowItemTooltip(owner, row.itemID, {
		{ L["For"], forText(self, row) },
		{ L["Still needed"], self:FormatNumberGrouped(SL.Outstanding(row)) },
		{ L["Vendor"], facts.soldByVendor and money(facts.vendorPrice) or L["Not known"] },
		{ L["Auction house"], money(facts.auctionPrice) },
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
