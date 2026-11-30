local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Settings, Protected items: every protection rule as a table row (item, who it is for, what it
-- protects from, keep amount, restock), edited in the row. Items are added by name, item ID or
-- link, or by dropping one on the + button. The rules are ProtectionLogic's; the Protect window
-- edits the same ones.

local FROM_CHOICES = {
	{ value = "mail", label = L["Mail"] }, { value = "post", label = L["Auction house"] },
	{ value = "both", label = L["Mail and auction house"] }, { value = "none", label = L["Not protected"] },
}
local EVERY_CHARACTER = "every"
local INTRO = L["Items, or some of them, kept out of mail or the auction house, for all characters or one."]
	.. L[" Also set with a right-click in the bags or the mail review."]

local function characterLabel(pe, scope)
	if scope == pe.PROTECT_ALL then
		return L["All characters"]
	end
	return tostring(scope):match("^[^%-]+") or tostring(scope)
end

-- "All characters", then this realm's characters and any other character a rule names.
local function scopeChoices(pe)
	local choices, seen = { { value = pe.PROTECT_ALL, label = L["All characters"] } }, {}
	local keys = pe.GetRealmCharacterKeys and pe:GetRealmCharacterKeys() or { pe:GetCharacterKey() }
	for _, row in ipairs(pe:ListItemProtectionRules()) do
		keys[#keys + 1] = row.scope
	end
	for _, key in ipairs(keys) do
		if key ~= pe.PROTECT_ALL and not seen[key] then
			seen[key] = true
			choices[#choices + 1] = { value = key, label = characterLabel(pe, key) }
		end
	end
	return choices
end

-- How many of the item the rule's character holds (bags and bank, as last saved), or all characters.
local function ownedFor(pe, itemID, scope)
	local total = 0
	for characterKey, held in pairs(pe:GetItemHoldings()) do
		if scope == pe.PROTECT_ALL or scope == characterKey then
			total = total + pe.ProtectionLogic.HeldBy(held, itemID)
		end
	end
	return total
end

-- Moves a row's rule to another character (or to all of them), replacing a rule already there.
local function moveRule(pe, row, scope)
	if scope == row.scope then
		return
	end
	local rule = pe:GetItemProtectionRule(row.scope, row.itemID)
	pe:SetItemProtectionRule(row.scope, row.itemID, nil)
	pe:SetItemProtectionRule(scope, row.itemID, rule)
end

-- Cells fill their column edge to edge; editable ones are drawn this much narrower, so neighbours
-- do not touch.
local CELL_GAP = 8

-- A small control (a checkbox) centred in its column. The table has just placed `control` at the
-- column's left edge, as wide as the column. Flex columns start at fractions of a pixel; the 1px
-- border of a box placed there can vanish, so the position is rounded to a whole pixel.
local function centerInColumn(control, size)
	local _, relativeTo, _, x = control:GetPoint(1)
	local columnWidth = control:GetWidth()
	control:SetSize(size, size)
	control:ClearAllPoints()
	control:SetPoint("LEFT", relativeTo, "LEFT", math.floor(x + (columnWidth - size) / 2 + 0.5), 0)
end

-- A dropdown column that shares the table's spare width with the item column (`flex`).
local function dropdownColumn(pe, id, label, minWidth, spec)
	return {
		id = id, label = label, width = minWidth, minWidth = minWidth, flex = spec.flex,
		tooltipTitle = spec.tooltip and label, tooltipText = spec.tooltip,
		createCell = function(rowFrame)
			-- The dropdown reads its value once while it is being made, before `holder` is set.
			local holder
			holder = pe:CreateSingleSelectDropdown(rowFrame, {
				width = minWidth, getOptions = spec.options,
				getValue = function() return holder and holder.row and spec.value(holder.row) end,
				setValue = function(value) spec.choose(holder.row, value) end,
			})
			return holder
		end,
		updateCell = function(holder, row)
			holder:SetSize(holder:GetWidth() - CELL_GAP, holder.button:GetHeight())
			holder.row = row
			holder:RefreshText()
		end,
	}
end

local function keepColumn(pe)
	return {
		id = "keep", label = L["Keep"], justifyH = "RIGHT", width = 80,
		tooltipTitle = L["Keep"], tooltipText = L["Empty: every one is protected. A number: only what is above it can go."],
		createCell = function(rowFrame)
			local box = CreateFrame("EditBox", nil, rowFrame, "InputBoxTemplate")
			box:SetAutoFocus(false)
			box:SetNumeric(true)
			box:SetMaxLetters(6)
			box:SetJustifyH("RIGHT")
			pe:SkinEditBox(box)
			box:SetScript("OnEnterPressed", box.ClearFocus)
			box:SetScript("OnEscapePressed", box.ClearFocus)
			box:SetScript("OnEditFocusLost", function(self)
				local keep = tonumber(self:GetText())
				if self.row and keep ~= self.row.keep then
					-- A first keep amount on a character restocks it unless the player turns that off.
					local restock = self.row.restock or (self.row.keep == nil and self.row.scope ~= pe.PROTECT_ALL)
					pe:UpdateItemProtectionRule(self.row.scope, self.row.itemID, { keep = keep or false, restock = restock })
				end
			end)
			return box
		end,
		updateCell = function(box, row)
			box:SetSize(box:GetWidth() - CELL_GAP, 18)
			if not box:HasFocus() then
				box.row = row
				box:SetText(row.keep and tostring(row.keep) or "")
			end
		end,
	}
end

local function restockColumn(pe)
	return {
		id = "restock", label = L["Restock"], width = 100,
		tooltipTitle = L["Restock"], tooltipText = L["The bank character mails this character up to its keep amount."],
		createCell = function(rowFrame)
			local check = CreateFrame("CheckButton", nil, rowFrame, "UICheckButtonTemplate")
			pe:SkinCheckButton(check)
			check:SetScript("OnClick", function(self)
				pe:UpdateItemProtectionRule(self.row.scope, self.row.itemID, { restock = self:GetChecked() == true })
			end)
			return check
		end,
		updateCell = function(check, row)
			check.row = row
			-- The size SkinCheckButton draws its box for.
			centerInColumn(check, 22)
			check:SetShown(row.scope ~= pe.PROTECT_ALL and row.keep ~= nil and row.mail)
			check:SetChecked(row.restock)
		end,
	}
end

local function showRowTooltip(pe, owner, row)
	local from = { mail = L["Mail"], post = L["Auction house"], both = L["Mail and auction house"] }
	-- The full item tooltip, AH price and owners included, then the rule.
	pe:ShowItemTooltip(owner, row.itemID, {
		{ L["For"], characterLabel(pe, row.scope) },
		{ L["Protected from"], from[pe.ProtectionLogic.ProtectedFrom(row)] or "-" },
		{ L["Keep"], row.keep and pe:FormatNumberGrouped(row.keep) or L["All of them"] },
		{ L["Restock"], row.restock and L["Yes"] or L["No"] },
	}, L["Change a rule in its row. Not protected removes it."])
end

local function createTable(pe, view)
	view.table = pe:CreateReusableTable(view, {
		autoFitToScroll = true, rowHeight = 26, footer = true,
		onRowEnter = function(rowFrame, row) showRowTooltip(pe, rowFrame, row) end,
		onRowLeave = GameTooltip_Hide,
		emptyTitle = L["No protected items"],
		emptyHint = L["Add an item above, or right-click one in your bags or the mail review."],
	})
	view.table:SetColumns({
		pe:ItemColumn({ minWidth = 160, flex = 1, sortable = false }),
		dropdownColumn(pe, "scope", L["For"], 150, { flex = 0.6,
			tooltip = L["Moving a rule to a character that already has one for this item replaces that one."],
			options = function() return scopeChoices(pe) end,
			value = function(row) return row.scope end,
			choose = function(row, scope) moveRule(pe, row, scope) end,
		}),
		dropdownColumn(pe, "from", L["Protected from"], 200, { flex = 0.8,
			options = function() return FROM_CHOICES end,
			value = function(row) return pe.ProtectionLogic.ProtectedFrom(row) end,
			choose = function(row, from) pe:UpdateItemProtectionRule(row.scope, row.itemID, pe.ProtectionLogic.FromChoice(from)) end,
		}),
		keepColumn(pe), restockColumn(pe),
		{ id = "owned", label = L["Owned"], justifyH = "RIGHT", width = 80,
			getText = function(row) return pe:FormatNumberGrouped(row.owned) end },
	})
end

-- A new rule is for the characters the table shows, and protects from both until changed.
local function addItem(pe, view, itemID)
	local scope = view.filter == EVERY_CHARACTER and pe.PROTECT_ALL or view.filter
	if not pe:GetItemProtectionRule(scope, itemID) then
		pe:SetItemProtectionRule(scope, itemID, { mail = true, post = true })
	end
end

-- The items that have rules are offered too, so a rule's item can be found again.
local function ruleItemIDs(pe)
	local ids = {}
	for _, row in ipairs(pe:ListItemProtectionRules()) do
		ids[#ids + 1] = row.itemID
	end
	return ids
end

local function createFilter(pe, view)
	view.filter = EVERY_CHARACTER
	view.filterDropdown = pe:CreateSingleSelectDropdown(view, {
		width = 160, tooltip = L["Show the rules that apply to one character"],
		getOptions = function()
			local options = { { value = EVERY_CHARACTER, label = L["All rules"] } }
			for index, choice in ipairs(scopeChoices(pe)) do
				if index > 1 then
					options[#options + 1] = choice
				end
			end
			return options
		end,
		getValue = function() return view.filter end,
		setValue = function(value) view.filter = value end,
		onChanged = function() pe:RefreshProtectedItemsView() end,
	})
end

--- The Protected items view of the Settings tab, inside `parent`.
function Tradewright:CreateProtectedItemsView(parent)
	local view = CreateFrame("Frame", nil, parent)
	view.heading = self:CreateHeading(view, L["Protected items"])
	view.heading:SetPoint("TOPLEFT")
	view.heading:SetPoint("TOPRIGHT")
	view.intro = self:CreateText(view, "GameFontHighlightSmall", "textMuted")
	view.intro:SetPoint("TOPLEFT", view.heading, "BOTTOMLEFT", 0, -6)
	view.intro:SetPoint("RIGHT", view, "RIGHT")
	view.intro:SetJustifyH("LEFT")
	view.intro:SetText(INTRO)
	local picker = self:CreateItemPicker(view, {
		placeholder = L["Add an item: name, item ID or Shift-click a link"],
		onPick = function(itemID) addItem(self, view, itemID) end,
		extraIDs = function() return ruleItemIDs(self) end,
	})
	picker.drop:SetPoint("TOPLEFT", view.intro, "BOTTOMLEFT", 0, -10)
	createFilter(self, view)
	view.filterDropdown:SetPoint("TOPRIGHT", view.intro, "BOTTOMRIGHT", 0, -10)
	picker.search:SetPoint("LEFT", picker.drop, "RIGHT", 12, 0)
	picker.search:SetPoint("RIGHT", view.filterDropdown, "LEFT", -12, 0)
	createTable(self, view)
	view.table.frame:SetPoint("TOPLEFT", picker.drop, "BOTTOMLEFT", 0, -10)
	view.table.frame:SetPoint("BOTTOMRIGHT")
	view:SetScript("OnShow", function() Tradewright:RefreshProtectedItemsView() end)
	self.ui.protectedItemsView = view
	return view
end

-- The rows the filter shows, sorted by item name, then all-characters rules first.
local function visibleRows(pe, filter)
	local rows = {}
	for _, row in ipairs(pe:ListItemProtectionRules()) do
		if filter == EVERY_CHARACTER or row.scope == filter or row.scope == pe.PROTECT_ALL then
			row.name = pe:GetItemDisplayName(row.itemID)
			row.owned = ownedFor(pe, row.itemID, row.scope)
			rows[#rows + 1] = row
		end
	end
	table.sort(rows, function(a, b)
		if a.name ~= b.name then
			return a.name < b.name
		end
		return a.scope == pe.PROTECT_ALL and b.scope ~= pe.PROTECT_ALL
	end)
	return rows
end

function Tradewright:RefreshProtectedItemsView()
	local view = self.ui and self.ui.protectedItemsView
	if not (view and view:IsVisible()) then
		return
	end
	view.filterDropdown:RefreshText()
	local rows = visibleRows(self, view.filter)
	local items = {}
	for _, row in ipairs(rows) do
		items[row.itemID] = true
	end
	local itemCount = 0
	for _ in pairs(items) do
		itemCount = itemCount + 1
	end
	view.table:SetRows(rows)
	view.table:Refresh()
	view.table:SetFooterText(string.format(L["%d rules · %d items"], #rows, itemCount),
		L["Keep empty: every one. Restock: the bank character mails up to Keep."])
end
