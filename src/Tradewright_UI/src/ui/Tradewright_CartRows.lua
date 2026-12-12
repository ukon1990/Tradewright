local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The rows and columns of the Cart tab (Tradewright_CartTab.lua): the current auction house's cart
-- lines grouped by character (this character, then the others, then any character) and by group,
-- with a group row showing its budget, what was spent and what is left, and a craft line's reagents
-- under it. Row kinds: "character" and "group" (headings), "line", "reagent".
local CL = Tradewright.CartLogic

local COPPER_PER_GOLD = 10000
local BUDGET_BOX_WIDTH = 80

local function characterOrder(pe, characterName)
	if characterName == nil then
		return 3
	end
	return characterName:lower() == pe:GetCharacterKey():lower() and 1 or 2
end

local function groupName(cart, line)
	local group = line.groupUid and cart.groups[line.groupUid]
	return group and group.name or ""
end

local function sortLines(pe, cart, lines)
	table.sort(lines, function(a, b)
		local aOrder, bOrder = characterOrder(pe, a.characterName), characterOrder(pe, b.characterName)
		if aOrder ~= bOrder then
			return aOrder < bOrder
		elseif (a.characterName or "") ~= (b.characterName or "") then
			return (a.characterName or "") < (b.characterName or "")
		elseif groupName(cart, a) ~= groupName(cart, b) then
			return groupName(cart, a) < groupName(cart, b)
		end
		return (a.name or "") < (b.name or "")
	end)
end

--- "Ane (you)", "Mirelle", or "Any character" for a line without one.
function Tradewright:CartCharacterLabel(characterName)
	if characterName == nil then
		return L["Any character"]
	end
	return self:SupplyCharacterName(characterName)
end

local function characterRow(pe, line)
	return { kind = "character", characterName = line.characterName, label = pe:CartCharacterLabel(line.characterName), count = 0 }
end

local function groupRow(cart, line)
	local group = cart.groups[line.groupUid]
	return { kind = "group", group = group, spent = CL.GroupSpent(cart, group.uid), room = CL.BudgetRoom(cart, group.uid) }
end

local function addReagentRows(rows, line)
	for _, reagent in ipairs(type(line.reagents) == "table" and line.reagents or {}) do
		local itemID = tonumber(reagent.itemId)
		if itemID then
			rows[#rows + 1] = { kind = "reagent", itemID = itemID, quantity = tonumber(reagent.quantity) or 0,
				characterName = line.characterName, done = CL.IsDone(line) }
		end
	end
end

-- Whether `line` starts a new character or group block after `previous`.
local function startsCharacter(previous, line)
	return not previous or (previous.characterName or ""):lower() ~= (line.characterName or ""):lower()
end

-- Whether `line` starts a group block: it has a group, and `previous` (nil at a new character) another.
local function startsGroup(cart, previous, line)
	return line.groupUid ~= nil and cart.groups[line.groupUid] ~= nil and (not previous or previous.groupUid ~= line.groupUid)
end

--- The rows of the Cart tab for `cart`: every line not removed, done ones included.
function Tradewright:BuildCartRows(cart)
	local lines = {}
	for _, line in pairs(cart and cart.lines or {}) do
		if not line.removedAt then
			lines[#lines + 1] = line
		end
	end
	sortLines(self, cart, lines)
	local rows, previous, headingIndex = {}, nil, nil
	for _, line in ipairs(lines) do
		local newCharacter = startsCharacter(previous, line)
		if newCharacter then
			rows[#rows + 1] = characterRow(self, line)
			headingIndex = #rows
		end
		if startsGroup(cart, newCharacter and nil or previous, line) then
			rows[#rows + 1] = groupRow(cart, line)
		end
		rows[headingIndex].count = rows[headingIndex].count + 1
		rows[#rows + 1] = { kind = "line", line = line, itemID = line.itemId, characterName = line.characterName }
		addReagentRows(rows, line)
		previous = line
	end
	return rows
end

-- ---------- Columns ----------

local function isHeading(row)
	return row.kind == "character" or row.kind == "group"
end

-- "Flips under 70% · spent 50g · 150g left", or "· no budget".
local function groupText(pe, row)
	local name = row.group.name or L["Group"]
	if not row.room then
		return string.format(L["%s · spent %s · no budget"], name, pe:FormatCopperShort(row.spent))
	end
	return string.format(L["%s · spent %s · %s left"], name, pe:FormatCopperShort(row.spent), pe:FormatCopperShort(row.room))
end

--- A Cart tab row as the vendor rules read it (GetCartVendorAdvice): its item and its market price
--- (GetItemMarketPrice, the one the craft costs compare the vendor with).
function Tradewright:CartRowPriceRow(row)
	local price = self.GetItemMarketPrice and (self:GetItemMarketPrice(row.itemID))
	return { itemID = row.itemID, estimatedUnitPrice = price }
end

-- "Cheaper at a vendor: 40c · right-click for the way", or the plain vendor price; nil without one.
local function vendorNote(pe, row)
	local note = pe.GetVendorNote and pe:GetVendorNote(pe:CartRowPriceRow(row))
	return note and (note .. L[" · right-click for the way"]) or nil
end

local function lineDetail(pe, row)
	local parts = {}
	if row.kind == "reagent" then
		parts[1] = L["Reagent"]
	else
		local line = row.line
		local tag = line.kind == "craft" and L["Craft"] or L["Buy"]
		parts[1] = pe:Colorize(tag, line.kind == "craft" and "gold" or "info")
		parts[2] = line.origin == "game" and L["added in game"] or L["from the website"]
	end
	parts[#parts + 1] = vendorNote(pe, row)
	return table.concat(parts, " · ")
end

-- The budget of a group row in whole gold; Enter saves it, empty is no limit.
local function createBudgetBox(pe, cell)
	local box = CreateFrame("EditBox", nil, cell, "InputBoxTemplate")
	box:SetSize(BUDGET_BOX_WIDTH, 20)
	box:SetAutoFocus(false)
	box:SetNumeric(true)
	box:SetMaxLetters(7)
	box:SetJustifyH("RIGHT")
	pe:SkinEditBox(box)
	box:SetPoint("RIGHT", cell, "RIGHT", -10, 0)
	box.label = pe:CreateText(cell, "GameFontHighlightSmall", "textMuted")
	box.label:SetPoint("RIGHT", box, "LEFT", -10, 0)
	box.label:SetText(L["Budget (gold)"])
	box:SetScript("OnEnterPressed", function(self)
		local gold = tonumber(self:GetText())
		self:ClearFocus()
		pe:SetCartGroupBudget(self.groupUid, gold and gold > 0 and gold * COPPER_PER_GOLD or nil)
	end)
	box:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
		pe:RefreshCartTab()
	end)
	return box
end

local function showBudgetBox(pe, cell, row)
	cell.budget = cell.budget or createBudgetBox(pe, cell)
	local shown = row.kind == "group"
	cell.budget:SetShown(shown)
	cell.budget.label:SetShown(shown)
	if shown and not cell.budget:HasFocus() then
		cell.budget.groupUid = row.group.uid
		local budget = tonumber(row.group.budgetCopper)
		cell.budget:SetText(budget and tostring(math.floor(budget / COPPER_PER_GOLD)) or "")
	end
end

-- A heading's text starts at the cell's edge, where the icon would be, and ends before a group's
-- budget box.
local function anchorHeading(cell, isGroup)
	cell.name:ClearAllPoints()
	cell.name:SetPoint("LEFT", cell, "LEFT", 5, 0)
	if isGroup then
		cell.name:SetPoint("RIGHT", cell.budget.label, "LEFT", -8, 0)
	else
		cell.name:SetPoint("RIGHT", cell, "RIGHT", -5, 0)
	end
end

local function itemColumn(pe)
	local column = pe:ItemColumn({ minWidth = 200, flex = 1, sortable = false,
		getDetail = function(row) return not isHeading(row) and lineDetail(pe, row) or nil end })
	local update = column.updateCell
	column.updateCell = function(cell, row)
		showBudgetBox(pe, cell, row)
		cell.icon:SetShown(not isHeading(row))
		if not isHeading(row) then
			return update(cell, row)
		end
		local text = row.kind == "group" and groupText(pe, row)
			or string.format(row.count == 1 and L["%s · %d line"] or L["%s · %d lines"], row.label, row.count)
		anchorHeading(cell, row.kind == "group")
		cell.name:SetText(text)
		Tradewright:ColorText(cell.name, pe:GetTheme()[row.kind == "group" and "textPrimary" or "gold"])
		cell.detail:Hide()
	end
	return column
end

local function textColumn(id, label, width, text)
	return { id = id, label = label, width = width, justifyH = "RIGHT", sortable = false,
		getText = function(row) return isHeading(row) and "" or text(row) end }
end

-- What the row's character holds of the item (this character for lines of any character).
local function inBags(pe, row)
	local characterKey = row.characterName or pe:GetCharacterKey()
	return pe.GetCharacterItemTotal and pe:GetCharacterItemTotal(characterKey, row.itemID) or 0
end

-- The AH price this account last saw in game (not the website's).
local function ahPrice(pe, row)
	local price = pe.GetLatestObservedAhPrice and pe:GetLatestObservedAhPrice(row.itemID, { requireFresh = false })
	return price and pe:FormatCopperShort(price) or "-"
end

-- The done tick of a line row; heading and reagent rows have none.
local function doneColumn(pe)
	return { id = "done", label = L["Done"], width = 44, sortable = false,
		createCell = function(rowFrame)
			local cell = CreateFrame("Frame", nil, rowFrame)
			cell.check = CreateFrame("CheckButton", nil, cell, "UICheckButtonTemplate")
			pe:SkinCheckButton(cell.check)
			cell.check:SetPoint("CENTER", 0, 0)
			cell.check:SetScript("OnClick", function(button)
				if cell.line then
					pe:SetCartLineDone(cell.line, button:GetChecked() == true)
				end
			end)
			return cell
		end,
		updateCell = function(cell, row)
			cell.line = row.kind == "line" and row.line or nil
			cell.check:SetShown(cell.line ~= nil)
			cell.check:SetChecked(cell.line ~= nil and CL.IsDone(cell.line))
		end,
	}
end

--- The Cart tab's columns.
function Tradewright:BuildCartColumns()
	local pe = self
	local number = function(value) return pe:FormatNumberGrouped(value) end
	return {
		itemColumn(pe),
		textColumn("need", L["Need"], 56, function(row) return number(row.kind == "line" and row.line.quantity or row.quantity) end),
		textColumn("bought", L["Bought"], 56, function(row) return row.kind == "line" and number(row.line.bought or 0) or "" end),
		textColumn("bags", L["In bags"], 56, function(row) return number(inBags(pe, row)) end),
		textColumn("maxEach", L["Max each"], 80, function(row)
			local maxEach = row.kind == "line" and row.line.maxPriceCopper
			return maxEach and pe:FormatCopperShort(maxEach) or "-"
		end),
		textColumn("ahPrice", L["AH price"], 80, function(row) return ahPrice(pe, row) end),
		doneColumn(pe),
	}
end
