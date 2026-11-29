local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The Disenchant window: a list of items to disenchant and one button that disenchants the next one.
-- The game starts a disenchant only from a real click or key press, so each press does one item;
-- the addon only aims the button. It is a secure button running a macro ("/cast Disenchant",
-- "/use <bag> <slot>"), and secure buttons can't change in combat, so it is aimed out of combat only.
-- Filled from the Destroying tab (right-click a row), the bag menu, or /tw destroy.
--
-- The macro's /use equips the item if the cast before it failed, so the macro is cleared whenever a
-- press could fail: while a disenchant is under way, while loot is open, in combat, and when the
-- character does not know Disenchant. The list lives for the session only.

local SalvageQueueLogic = Tradewright.SalvageQueueLogic
local SalvageLogLogic = Tradewright.SalvageLogLogic

local ACTION = "disenchant"
local DISENCHANT_SPELL = 13262
-- Bindings.xml clicks the button by this name.
local BUTTON_NAME = "TradewrightSalvageButton"
local KEY_BINDING = "CLICK " .. BUTTON_NAME .. ":LeftButton"
local PAD, WIDTH = 12, 320
local LIST_ROWS, ROW_HEIGHT = 8, 22
local SKIP_TEXT = { protected = L["Protected"], refused = L["The game refused it"], unknown = L["Can't be disenchanted"] }
local EVENTS = {
	"BAG_UPDATE_DELAYED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "LOOT_OPENED", "LOOT_CLOSED",
	"UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
}

local queue = {}
-- Items a press failed on (skill too low, and the like): kept on the list, passed over.
local refused = {}
local state = { casting = false, lootOpen = false, pressed = nil, sessionStart = nil }

local function bagSlots(pe)
	local slots = {}
	pe:ForEachBagSlot(nil, function(bag, slot, info)
		if info and info.itemID then
			slots[#slots + 1] = { bag = bag, slot = slot, itemID = info.itemID, count = info.stackCount or 1, locked = info.isLocked }
		end
	end)
	return slots
end

local function skipReason(pe, itemID)
	if pe.IsItemProtected and pe:IsItemProtected(itemID) then
		return "protected"
	elseif refused[itemID] then
		return "refused"
	elseif not pe:CanDestroy(ACTION, itemID) then
		return "unknown"
	end
	return nil
end

local function currentRows(pe)
	return SalvageQueueLogic.Rows(queue, bagSlots(pe), function(itemID) return skipReason(pe, itemID) end)
end

local function spellName()
	if C_Spell and C_Spell.GetSpellName then
		return C_Spell.GetSpellName(DISENCHANT_SPELL)
	end
	return GetSpellInfo and (GetSpellInfo(DISENCHANT_SPELL))
end

-- What the button says, and the row it disenchants (nil: it does nothing now).
local function buttonState(pe, rows)
	if not IsPlayerSpell(DISENCHANT_SPELL) then
		return L["You don't know Disenchant"]
	elseif InCombatLockdown() or UnitAffectingCombat("player") then
		return L["In combat, wait"]
	elseif state.casting or state.lootOpen then
		return L["Disenchanting…"]
	end
	local nextRow = SalvageQueueLogic.Next(rows)
	if not nextRow then
		return #rows == 0 and L["Nothing on the list"] or L["Nothing to disenchant now"]
	end
	return string.format(L["Disenchant %s"], pe:GetItemDisplayName(nextRow.itemID)), nextRow
end

-- Aims the secure button at `nextRow`, or clears it. Only out of combat: the game refuses it in combat.
local function aimButton(button, label, nextRow)
	if InCombatLockdown() then
		return
	end
	local name = nextRow and spellName()
	button:SetAttribute("type", name and "macro" or nil)
	button:SetAttribute("macrotext", name and SalvageQueueLogic.MacroText(name, nextRow.bag, nextRow.slot) or nil)
	button.itemID = name and nextRow.itemID or nil
	button:SetText(label)
	button:SetEnabled(name ~= nil)
end

-- ---------- building the window ----------

local function createSecureButton(pe, f)
	local button = CreateFrame("Button", BUTTON_NAME, f, "SecureActionButtonTemplate,UIPanelButtonTemplate")
	pe:SkinButton(button)
	pe:SetButtonPrimary(button, true)
	button:SetHeight(40)
	-- A key binding clicks on key down when the game is set so; one direction only, so a press is one cast.
	button:RegisterForClicks(GetCVarBool("ActionButtonUseKeyDown") and "AnyDown" or "AnyUp")
	button:HookScript("PreClick", function(self) state.pressed = self.itemID end)
	return button
end

local function createListRow(pe, f, index)
	local row = CreateFrame("Button", nil, f)
	row:SetHeight(ROW_HEIGHT)
	row.icon = pe:CreateItemIcon(row)
	row.icon:SetPoint("LEFT")
	row.remove = pe:CreateButton(row, "×", function() pe:RemoveFromSalvageQueue(row.itemID) end, { small = true, width = 20 })
	row.remove:SetPoint("RIGHT")
	row.note = pe:CreateText(row, "GameFontHighlightSmall", "textMuted", "RIGHT")
	row.note:SetPoint("RIGHT", row.remove, "LEFT", -6, 0)
	row.name = pe:CreateText(row, "GameFontHighlightSmall", nil, "LEFT")
	row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
	row.name:SetPoint("RIGHT", row.note, "LEFT", -6, 0)
	row.name:SetWordWrap(false)
	-- The item's own game tooltip with the Tradewright block, and why a skipped item is passed over.
	row:SetScript("OnEnter", function(self)
		local lines = self.skipped and { { L["Passed over"], SKIP_TEXT[self.skipped] } } or nil
		pe:ShowItemTooltip(self, self.itemID, lines, self.skipped == "refused" and L["Click to try it again"] or nil)
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
	-- A click gives a refused item another try.
	row:SetScript("OnClick", function(self)
		refused[self.itemID] = nil
		pe:RefreshSalvageWindow()
	end)
	row:SetPoint("TOPLEFT", f.listTop, "BOTTOMLEFT", 0, -(index - 1) * ROW_HEIGHT)
	row:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
	return row
end

local function createHeader(pe, f)
	local theme = pe:GetTheme()
	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("RIGHT", f, "TOPRIGHT", -6, -(theme.size.header / 2))
	pe:SkinCloseButton(close)
	close:SetScript("OnClick", function() pe:HideSalvageWindow() end)
	f.title = pe:CreateText(f, "GameFontNormalLarge", "gold")
	f.title:SetPoint("LEFT", f, "TOPLEFT", PAD, -(theme.size.header / 2) - 1)
	f.title:SetText(L["Disenchant"])
	f.meta = pe:CreateText(f, "GameFontHighlightSmall", "textMuted", "RIGHT")
	f.meta:SetPoint("RIGHT", close, "LEFT", -4, 0)
end

local function createBody(pe, f)
	local top = -(pe:GetTheme().size.header + PAD)
	f.button = createSecureButton(pe, f)
	f.button:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, top)
	f.button:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, top)
	f.keyHint = pe:CreateText(f, "GameFontHighlightSmall", "textMuted", "LEFT")
	f.keyHint:SetPoint("TOPLEFT", f.button, "BOTTOMLEFT", 0, -6)
	f.keyHint:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
	f.listTop = pe:CreateHeading(f, L["On the list"])
	f.listTop:SetPoint("TOPLEFT", f.keyHint, "BOTTOMLEFT", 0, -10)
	f.listTop:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
	f.rows = {}
	for index = 1, LIST_ROWS do
		f.rows[index] = createListRow(pe, f, index)
	end
	f.empty = pe:CreateParagraph(f)
	f.empty:SetPoint("TOPLEFT", f.listTop, "BOTTOMLEFT", 0, -8)
	f.empty:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
	f.empty:SetText(L["Right-click items in the Destroying tab, or pick Add to the disenchant list in the bag menu."])
end

local function createFooter(pe, f)
	f.session = pe:CreateText(f, "GameFontHighlightSmall", "textMuted", "LEFT")
	f.session:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, PAD + 34)
	f.session:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
	f.addBest = pe:CreateButton(f, L["Add what's best disenchanted"], function() pe:AddBestDisenchantedToQueue() end)
	f.addBest:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, PAD)
	f.history = pe:CreateButton(f, L["History"], function() pe:OpenSalvageHistory() end)
	f.history:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, PAD)
end

-- A press that fails before a cast starts (skill too low, and the like) marks its item refused.
local function onDisenchantCast(event)
	if event == "UNIT_SPELLCAST_START" then
		state.casting, state.pressed = true, nil
	elseif event == "UNIT_SPELLCAST_FAILED" and not state.casting and state.pressed then
		refused[state.pressed] = true
	else
		state.casting = false
	end
end

local function onEvent(_, event, unit, _, spellID)
	if event:match("^UNIT_SPELLCAST") then
		if unit ~= "player" or spellID ~= DISENCHANT_SPELL then
			return
		end
		onDisenchantCast(event)
	elseif event == "LOOT_OPENED" or event == "LOOT_CLOSED" then
		state.lootOpen = event == "LOOT_OPENED"
	end
	Tradewright:RefreshSalvageWindow()
end

local function ensureWindow(pe)
	if pe._salvageWindow then
		return pe._salvageWindow
	end
	local f = CreateFrame("Frame", "TradewrightSalvageWindow", UIParent, "BackdropTemplate")
	f:SetSize(WIDTH, pe:GetTheme().size.header + 170 + LIST_ROWS * ROW_HEIGHT)
	f:SetPoint("CENTER", UIParent, "CENTER", 300, 0)
	f:SetFrameStrata("DIALOG")
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	pe:StyleWindow(f)
	createHeader(pe, f)
	createBody(pe, f)
	createFooter(pe, f)
	f:SetScript("OnEvent", onEvent)
	f:SetScript("OnShow", function(self) for _, event in ipairs(EVENTS) do self:RegisterEvent(event) end end)
	f:SetScript("OnHide", function(self) self:UnregisterAllEvents() end)
	f:Hide()
	pe._salvageWindow = f
	return f
end

-- ---------- drawing ----------

local function showRow(pe, row, entry)
	row.itemID, row.skipped = entry.itemID, entry.skipped
	row.icon:SetItem(entry.itemID)
	local _, color = pe:GetItemLook(entry.itemID)
	row.name:SetText(pe:GetItemDisplayName(entry.itemID))
	pe:ColorText(row.name, entry.skipped and pe:GetTheme().textMuted or color)
	local worth = pe.GetSalvageValue and pe:GetSalvageValue(ACTION, pe:GetSalvageInput(ACTION, entry.itemID))
	row.note:SetText(entry.skipped and SKIP_TEXT[entry.skipped]
		or (entry.count > 1 and (entry.count .. " · ") or "") .. (worth and pe:FormatCopperShort(worth.value) or ""))
	row:Show()
end

local function showList(pe, f, rows)
	for index, row in ipairs(f.rows) do
		if rows[index] then
			showRow(pe, row, rows[index])
		else
			row:Hide()
		end
	end
	f.empty:SetShown(#rows == 0)
	local ready = 0
	for _, entry in ipairs(rows) do
		ready = ready + (entry.skipped and 0 or 1)
	end
	f.meta:SetText(#rows > LIST_ROWS and string.format(L["%d on the list, %d shown"], #rows, LIST_ROWS)
		or string.format(L["%d to go"], ready))
end

-- "This session: 6 disenchants · profit 41s 80", from the salvage log at the prices it holds.
local function sessionText(pe)
	local entries = state.sessionStart and pe.GetSalvageLogEntries and pe:GetSalvageLogEntries(ACTION, state.sessionStart) or {}
	if #entries == 0 then
		return ""
	end
	local summary = SalvageLogLogic.Summarize(entries)
	return string.format(L["This session: %d disenchants · profit %s"], summary.casts, pe:FormatCopperShort(summary.profit))
end

--- Redraws the Disenchant window and aims its button at the next item.
function Tradewright:RefreshSalvageWindow()
	local f = self._salvageWindow
	if not (f and f:IsShown()) then
		return
	end
	local rows = currentRows(self)
	aimButton(f.button, buttonState(self, rows))
	showList(self, f, rows)
	local key = GetBindingKey(KEY_BINDING)
	f.keyHint:SetText(key and string.format(L["Or press %s · one press, one disenchant"], GetBindingText(key))
		or L["Bind a key to it in Settings, Keybinds."])
	f.session:SetText(sessionText(self))
end

--- The macro that disenchants the next item, for the one key (Tradewright_ActionKey.lua); nil when
--- a press now could fail. Only while the window is shown: its events keep the cast state.
function Tradewright:GetSalvageMacroText()
	local f = self._salvageWindow
	if not (f and f:IsShown()) then
		return nil
	end
	local _, nextRow = buttonState(self, currentRows(self))
	local name = nextRow and spellName()
	return name and SalvageQueueLogic.MacroText(name, nextRow.bag, nextRow.slot) or nil
end

-- ---------- the list ----------

-- The window holds a secure button, so the game lets it show or hide out of combat only.
local function showWindow(pe)
	if InCombatLockdown() then
		pe:PrintMessage(L["The Disenchant window opens after combat."])
		return false
	end
	state.sessionStart = state.sessionStart or pe:Now()
	ensureWindow(pe):Show()
	pe:RefreshSalvageWindow()
	return true
end

--- Puts `itemIDs` on the disenchant list and shows the window. Returns how many were new.
function Tradewright:AddToSalvageQueue(itemIDs)
	local added = 0
	for _, itemID in ipairs(itemIDs) do
		if self:CanDestroy(ACTION, itemID) and SalvageQueueLogic.Add(queue, itemID) then
			added = added + 1
		end
	end
	showWindow(self)
	return added
end

function Tradewright:RemoveFromSalvageQueue(itemID)
	SalvageQueueLogic.Remove(queue, itemID)
	refused[itemID] = nil
	self:RefreshSalvageWindow()
end

function Tradewright:IsInSalvageQueue(itemID)
	return SalvageQueueLogic.Has(queue, itemID)
end

--- Adds every item in this character's bags that is worth more disenchanted than sold.
function Tradewright:AddBestDisenchantedToQueue()
	local itemIDs, me = {}, self:GetCharacterKey()
	for _, row in ipairs(self:GetSalvageHoldingRows(ACTION) or {}) do
		if row.characterKey == me and row.where == "bags" and row.bestUse == "salvage" then
			itemIDs[#itemIDs + 1] = row.itemID
		end
	end
	local added = self:AddToSalvageQueue(itemIDs)
	if added == 0 then
		self:PrintMessage(L["Nothing more in your bags is worth more disenchanted than sold."])
	end
end

--- Shows the window; an empty list is first filled with what's best disenchanted.
-- What to say on a character without Disenchant. On retail, milling and prospecting are recipes in
-- the profession window, which has its own list of what can be destroyed.
local OTHER_WAY = {
	mill = L["This character can't disenchant. Milling is in the Inscription window: open it and pick Milling."],
	prospect = L["This character can't disenchant. Prospecting is in the Jewelcrafting window: open it and pick Prospecting."],
}

local function sayCantDisenchant(pe)
	local me = pe:GetCharacterKey()
	for _, action in ipairs({ "mill", "prospect" }) do
		for _, character in ipairs(pe.IS_RETAIL and pe.GetSalvageCharacters and pe:GetSalvageCharacters(action) or {}) do
			if character.characterKey == me then
				return pe:PrintMessage(OTHER_WAY[action])
			end
		end
	end
	pe:PrintMessage(L["This character doesn't know Disenchant: the Disenchant window needs Enchanting."])
end

function Tradewright:OpenSalvageWindow()
	if not IsPlayerSpell(DISENCHANT_SPELL) then
		sayCantDisenchant(self)
	elseif #queue == 0 then
		self:AddBestDisenchantedToQueue()
	else
		showWindow(self)
	end
end

--- /tw destroy: shows or hides the window.
function Tradewright:ToggleSalvageWindow()
	local f = self._salvageWindow
	if f and f:IsShown() then
		self:HideSalvageWindow()
	else
		self:OpenSalvageWindow()
	end
end

function Tradewright:HideSalvageWindow()
	local f = self._salvageWindow
	if f and not InCombatLockdown() then
		f:Hide()
	end
end

--- Opens the Destroying tab on its History view.
function Tradewright:OpenSalvageHistory()
	self:SetSetting("salvage.view", "history")
	if not self.ui.mainFrame then
		self:CreateDashboardFrame()
	end
	self.ui.mainFrame:Show()
	self:ShowDashboardTab("salvage")
end
