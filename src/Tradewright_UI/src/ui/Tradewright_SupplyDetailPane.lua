local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The Supplies tab's side pane for the selected row: its counts, every way to get the rest with the
-- price of one (a click picks it; Cheapest follows prices), what crafting saves, and the row's buttons.
-- Hovering the craft line shows what each reagent costs at its own cheapest source.
local SL = Tradewright.SupplyListLogic

local PAD = 10
local REASONS = {
	noRecipe = L["None of your characters knows a recipe"], noPrice = L["No price in the last scan"],
	noVendor = L["No vendor you visited sells it"], noneHeld = L["No other character holds any"],
}
-- Where the crafts engine priced a reagent (CraftReagentPlan's priceSource).
local REAGENT_FROM = { Craft = L["Craft"], Vendor = L["Vendor"], Ledger = L["What you paid"], server = L["Server price"] }

local function characterName(characterKey)
	return tostring(characterKey):match("^[^%-]+") or tostring(characterKey)
end

local function money(pe, copper)
	return copper and pe:FormatCopperShort(math.ceil(copper)) or "-"
end

-- How many crafts make `units` of a craft source's item.
local function craftsFor(craft, units)
	return math.ceil(units / math.max(1, craft.outputQty or 1))
end

-- ---------- Craft cost tooltip ----------

local function reagentPlan(craft)
	local row = craft and craft.row
	local evaluation = row and row.perChar and row.perChar[row.bestCharacterKey]
	return evaluation and evaluation.reagentPlan or {}
end

-- One reagent line: "40 × Mageweave Cloth · Auction house" and its total; `indent` for a reagent of a reagent.
local function addReagentLine(pe, slot, crafts, indent)
	local units = (tonumber(slot.quantityRequired) or 0) * crafts
	local from = REAGENT_FROM[slot.priceSource] or L["Auction house"]
	local left = string.format("%s%s × %s · %s", indent and "    " or "", pe:FormatNumberGrouped(units),
		pe:GetItemDisplayName(slot.itemID), from)
	local total = slot.priceUnit and units * slot.priceUnit or nil
	local muted = pe:GetTheme().textMuted
	GameTooltip:AddDoubleLine(left, total and money(pe, total) or L["no price"], muted.r, muted.g, muted.b, 1, 1, 1)
	return units
end

-- The reagents of a craft, and one level down the reagents of those that are crafted themselves.
local function addReagentLines(pe, craft, crafts)
	for _, slot in ipairs(reagentPlan(craft)) do
		local units = addReagentLine(pe, slot, crafts, false)
		local sub = slot.priceSource == "Craft" and pe:GetCraftSource(slot.itemID)
		if sub then
			for _, subSlot in ipairs(reagentPlan(sub)) do
				addReagentLine(pe, subSlot, craftsFor(sub, units), true)
			end
		end
	end
end

local function showCraftCostTooltip(pe, owner, selected, option)
	local craft = selected.facts and selected.facts.craft
	if not craft then
		return
	end
	local units = SL.Outstanding(selected)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(string.format(L["Craft cost · %s × %s"], pe:FormatNumberGrouped(units), pe:GetItemDisplayName(selected.itemID)))
	GameTooltip:AddLine(string.format(L["Crafted by %s. Each reagent at its cheapest source."], characterName(option.characterKey)),
		nil, nil, nil, true)
	addReagentLines(pe, craft, craftsFor(craft, units))
	local total = money(pe, option.price and option.price * units)
	local gold = pe:GetTheme().gold
	GameTooltip:AddDoubleLine(L["Total"], option.atLeast and string.format(L["at least %s"], total) or total,
		gold.r, gold.g, gold.b, 1, 1, 1)
	GameTooltip:Show()
end

-- ---------- Source list ----------

local function optionLabel(pe, option)
	if option.kind == "cheapest" then
		return string.format(L["Cheapest · now %s"], pe:SupplyPlaceText(option.place))
	elseif option.kind == "craft" and option.available then
		return string.format(L["Craft · %s"], characterName(option.characterKey))
	elseif option.kind == "character" and option.available then
		return string.format(L["%s has %s"], characterName(option.characterKey), pe:FormatNumberGrouped(option.quantity))
	end
	local names = { craft = L["Craft"], auction = L["Auction house"], vendor = L["Vendor"], character = L["Other characters"] }
	return names[option.kind]
end

local function optionText(pe, option)
	local label = optionLabel(pe, option)
	if not option.available then
		return pe:Colorize(string.format("%s · %s", label, REASONS[option.reason] or ""), "textMuted")
	end
	return label
end

local function optionPrice(pe, option)
	if not (option.available and option.price) then
		return "-"
	end
	local text = option.price == 0 and L["free"] or money(pe, option.price)
	return option.atLeast and string.format(L["at least %s"], text) or text
end

-- Cheapest first, then every source in SupplyListLogic.SOURCES order.
local function sourceRows(selected)
	local cheapest = { kind = "cheapest", available = true, place = selected.place,
		price = selected.place and selected.place.price, atLeast = selected.place and selected.place.atLeast }
	local rows = { cheapest }
	for _, option in ipairs(SL.SourceOptions(selected, selected.facts or {})) do
		rows[#rows + 1] = option
	end
	return rows
end

local function pickSource(pe, pane, option)
	local selected = pane.selected
	if not (selected and option and option.available) or selected.restock then
		return
	end
	pe:SetSupplyRowSource(selected, option.kind ~= "cheapest" and option.kind or nil)
end

local function createSourceList(pe, pane, above)
	pane.sourceHeading = pe:CreateHeading(pane.body, L["Get it by"])
	pane.sourceHeading:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -12)
	pane.sourceHeading:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, -12)
	pane.sources = pe:CreateReusableTable(pane.body, {
		rowHeight = 22,
		isRowSelected = function(option)
			return pane.selected ~= nil and option ~= nil and option.kind == (pane.selected.source or "cheapest")
		end,
		onRowClick = function(_, option) pickSource(pe, pane, option) end,
		onRowEnter = function(rowFrame, option)
			if option and option.kind == "craft" and option.available then
				showCraftCostTooltip(pe, rowFrame, pane.selected, option)
			end
		end,
		onRowLeave = GameTooltip_Hide,
	})
	pane.sources:SetColumns({
		{ id = "source", label = L["Source"], flex = 1, minWidth = 120, sortable = false,
			getText = function(option) return optionText(pe, option) end },
		{ id = "each", label = L["Each"], width = 76, justifyH = "RIGHT", sortable = false,
			getText = function(option) return optionPrice(pe, option) end },
	})
	pane.sources.frame:SetPoint("TOPLEFT", pane.sourceHeading, "BOTTOMLEFT", 0, -6)
	pane.sources.frame:SetPoint("TOPRIGHT", pane.sourceHeading, "BOTTOMRIGHT", 0, -6)
	pane.sources.frame:SetHeight(6 * 22 + 24)
end

-- ---------- Buttons ----------

local function queueCraft(pe, pane)
	local selected = pane.selected
	local craft = selected and selected.facts and selected.facts.craft
	if craft then
		pe:AddCraftWithMaterialCraftsToQueue(craft.row, craftsFor(craft, SL.Outstanding(selected)))
	end
end

local function createButtons(pe, pane)
	pane.removeButton = pe:CreateButton(pane.body, L["Remove"], function() pe:RemoveSelectedSupplyRow() end, { small = true })
	pane.removeButton:SetPoint("BOTTOMRIGHT")
	pane.doneButton = pe:CreateButton(pane.body, L["Mark as done"], function() pe:MarkSelectedSupplyRowDone() end, { small = true })
	pane.doneButton:SetPoint("RIGHT", pane.removeButton, "LEFT", -6, 0)
	pane.vendorButton = pe:CreateButton(pane.body, L["Way to a vendor"], function()
		if pane.selected then
			pe:ShowVendorWaypoint(pane.selected.itemID)
		end
	end, { small = true })
	pane.vendorButton:SetPoint("BOTTOMLEFT")
	pane.queueButton = pe:CreateButton(pane.body, L["Queue crafts"], function() queueCraft(pe, pane) end, { primary = true })
	pane.queueButton:SetPoint("BOTTOMLEFT", pane.vendorButton, "TOPLEFT", 0, 8)
	pane.queueButton:SetPoint("BOTTOMRIGHT", pane.removeButton, "TOPRIGHT", 0, 8)
end

function Tradewright:CreateSupplyDetailPane(parent)
	local pane = self:CreateInset(parent)
	pane.empty = self:CreateEmptyState(pane)
	pane.empty:SetAllPoints()
	pane.empty:SetMessage(L["Select a row"], L["Click a supply to see how to get it and what each way costs."])
	pane.body = CreateFrame("Frame", nil, pane)
	pane.body:SetPoint("TOPLEFT", PAD, -PAD)
	pane.body:SetPoint("BOTTOMRIGHT", -PAD, PAD)
	pane.title = self:CreateText(pane.body, "GameFontHighlight")
	pane.title:SetPoint("TOPLEFT")
	pane.title:SetPoint("TOPRIGHT")
	pane.subtitle = self:CreateText(pane.body, "GameFontHighlightSmall", "textMuted")
	pane.subtitle:SetPoint("TOPLEFT", pane.title, "BOTTOMLEFT", 0, -2)
	pane.subtitle:SetPoint("TOPRIGHT", pane.title, "BOTTOMRIGHT", 0, -2)
	pane.counts = self:CreateKeyValueList(pane.body)
	pane.counts:SetPoint("TOPLEFT", pane.subtitle, "BOTTOMLEFT", 0, -10)
	pane.counts:SetPoint("TOPRIGHT", pane.subtitle, "BOTTOMRIGHT", 0, -10)
	pane.counts:SetHeight(4 * 16)
	createSourceList(self, pane, pane.counts)
	pane.totals = self:CreateKeyValueList(pane.body)
	pane.totals:SetPoint("TOPLEFT", pane.sources.frame, "BOTTOMLEFT", 0, -10)
	pane.totals:SetPoint("TOPRIGHT", pane.sources.frame, "BOTTOMRIGHT", 0, -10)
	createButtons(self, pane)
	return pane
end

-- ---------- Refresh ----------

local function countRows(pe, row)
	local n = function(value) return pe:FormatNumberGrouped(value or 0) end
	return {
		{ L["Needed"], n(row.quantity) },
		{ L["Ready in these bags"], n(row.here) },
		{ L["Sent or stocked up"], n(SL.Done(row)) },
		{ L["Still to get"], n(SL.Outstanding(row)), "gold" },
	}
end

-- Totals for what is still to get: crafted, from the cheaper shop, and what crafting saves.
local function totalRows(pe, row)
	local facts, units = row.facts or {}, SL.Outstanding(row)
	if not facts.crafter or units == 0 then
		return {}
	end
	local craftTotal = money(pe, facts.craftCost and facts.craftCost * units)
	local shop = SL.ShopPrice(facts)
	local rows = {
		{ string.format(L["Cost for %s, crafted"], pe:FormatNumberGrouped(units)),
			facts.craftMissingPrice and string.format(L["at least %s"], craftTotal) or craftTotal },
		{ string.format(L["Cost for %s, bought"], pe:FormatNumberGrouped(units)), money(pe, shop and shop * units) },
	}
	local saving = SL.CraftSaving({ kind = "craft", price = facts.craftCost, atLeast = facts.craftMissingPrice }, facts)
	if saving and saving > 0 then
		rows[#rows + 1] = { L["Crafting saves"], money(pe, saving * units), "gold" }
	end
	return rows
end

local function refreshButtons(pe, pane, row)
	local saved = not row.restock
	local craft = row.facts and row.facts.craft
	pane.removeButton:SetEnabled(saved)
	pane.doneButton:SetEnabled(saved and not SL.IsStocked(row))
	pane.vendorButton:SetEnabled(row.facts ~= nil and row.facts.soldByVendor == true)
	pane.queueButton:SetShown(craft ~= nil and SL.Outstanding(row) > 0)
	if craft then
		pane.queueButton:SetText(string.format(L["Queue %s on %s"],
			pe:FormatNumberGrouped(craftsFor(craft, SL.Outstanding(row))), characterName(craft.crafter)))
	end
end

--- Shows `row` (a Supplies tab row with `place` and `facts`), or the empty state when nil.
function Tradewright:RefreshSupplyDetailPane(pane, row)
	pane.selected = row
	pane.empty:SetShown(row == nil)
	pane.body:SetShown(row ~= nil)
	if not row then
		return
	end
	local _, color = self:GetItemLook(row.itemID)
	pane.title:SetText(self:GetItemDisplayName(row.itemID))
	self:ColorText(pane.title, color)
	pane.subtitle:SetText(string.format(L["For %s"], self:SupplyCharacterName(row.forCharacter)))
	pane.counts:SetRows(countRows(self, row))
	pane.sources:SetRows(sourceRows(row))
	pane.sources:Refresh()
	pane.totals:SetRows(totalRows(self, row))
	refreshButtons(self, pane, row)
end
