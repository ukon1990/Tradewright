local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Item picker: a "+" button to drop an item on, and a search box that takes a name (with a list of
-- matches), an item ID or a Shift-clicked link. Used by Settings › Protected items and the Add to
-- supplies window.

local SUGGESTIONS = 6
local SUGGESTION_HEIGHT = 20
-- The list stays a moment after the box loses focus, so a click on a match still lands.
local HIDE_DELAY_SEC = 0.2
-- Matching is cheap once the names are read, so the list follows typing closely.
local SEARCH_DELAY_SEC = 0.05

-- Every item the search can name: items any character holds, every item of the last auction house
-- scan, and `extraIDs()`. Names come from the game's item cache when searched.
local function addHeldItems(pe, add)
	for _, held in pairs(pe:GetItemHoldings()) do
		for _, counts in ipairs({ held.bags or {}, held.bank or {} }) do
			for itemID in pairs(counts) do add(itemID) end
		end
	end
end

-- The name the game has loaded for an item, or nil. Read straight from the item cache: the full
-- item lookup is too slow for the thousands of items an auction house scan holds.
local function loadedItemName(itemID)
	local name
	if C_Item and C_Item.GetItemNameByID then
		name = C_Item.GetItemNameByID(itemID)
	else
		name = GetItemInfo(itemID)
	end
	return name ~= "" and name or nil
end

local function searchableItemIDs(pe, extraIDs)
	local ids, seen = {}, {}
	local function add(itemID)
		if itemID and not seen[itemID] then
			seen[itemID] = true
			ids[#ids + 1] = itemID
		end
	end
	addHeldItems(pe, add)
	local snapshot = pe:InitAuctionDB().snapshot
	for _, root in ipairs({ snapshot.commodities, snapshot.items, pe:GetServerListings() }) do
		for storageKey in pairs(root) do add(pe.ForeverLogic.ParseItemIDFromStorageKey(storageKey)) end
	end
	for _, itemID in ipairs(extraIDs and extraIDs() or {}) do
		add(itemID)
	end
	return ids
end

-- Every searchable item's name, read once when the box gets focus, so typing only filters a list.
-- Items the game has not loaded yet are left out. Returns the item IDs and their names.
local function searchableNames(pe, extraIDs)
	local ids, names = {}, {}
	for _, itemID in ipairs(searchableItemIDs(pe, extraIDs)) do
		local name = loadedItemName(itemID)
		if name then
			ids[#ids + 1], names[itemID] = itemID, name
		end
	end
	return ids, names
end

local function pick(picker, itemID)
	if not itemID then
		return
	end
	picker.search:SetText("")
	picker.search:ClearFocus()
	picker.suggestions:Hide()
	picker.onPick(itemID)
end

local function createSuggestions(pe, picker, parent)
	local list = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	list:SetFrameStrata("DIALOG")
	list:SetToplevel(true)
	list:SetPoint("TOPLEFT", picker.search, "BOTTOMLEFT", -4, -2)
	list:SetPoint("TOPRIGHT", picker.search, "BOTTOMRIGHT", 4, -2)
	pe:StyleWindow(list)
	list.buttons = {}
	for index = 1, SUGGESTIONS do
		local button = CreateFrame("Button", nil, list)
		button:SetHeight(SUGGESTION_HEIGHT)
		button:SetPoint("TOPLEFT", 4, -4 - (index - 1) * SUGGESTION_HEIGHT)
		button:SetPoint("TOPRIGHT", -4, -4 - (index - 1) * SUGGESTION_HEIGHT)
		button:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
		button:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)
		button.text = pe:CreateText(button, "GameFontHighlightSmall")
		button.text:SetPoint("LEFT", 4, 0)
		button.text:SetPoint("RIGHT", -4, 0)
		button:SetScript("OnClick", function(self) pick(picker, self.itemID) end)
		list.buttons[index] = button
	end
	list:Hide()
	picker.suggestions = list
end

local function showSuggestions(pe, picker, text)
	local list = picker.suggestions
	local names = picker.searchNames or {}
	local matches = pe.ProtectionLogic.MatchItems(picker.searchIDs or {}, function(itemID)
		return names[itemID]
	end, text, SUGGESTIONS)
	picker.firstMatch = matches[1] and matches[1].itemID
	for index, button in ipairs(list.buttons) do
		local match = matches[index]
		button.itemID = match and match.itemID
		button.text:SetText(match and string.format("%s  %s", match.name, pe:Colorize(tostring(match.itemID), "textMuted")) or "")
		button:SetShown(match ~= nil)
	end
	list:SetHeight(8 + #matches * SUGGESTION_HEIGHT)
	list:SetShown(#matches > 0)
end

-- An item dropped on the + button (or clicked onto it while on the cursor) is picked.
local function createDropButton(pe, picker, parent)
	local function take()
		local kind, itemID = GetCursorInfo()
		if kind == "item" then
			ClearCursor()
			pick(picker, tonumber(itemID))
		end
	end
	picker.drop = pe:CreateButton(parent, "+", take, { width = 26, tooltip = L["Drop an item from your bags here to add it."] })
	picker.drop:SetScript("OnReceiveDrag", take)
end

-- Typing searches names; Enter picks the typed item ID or link, else the first match. A Shift-click
-- on an item link while the box has focus pastes the link in.
local function createSearch(pe, picker, parent, spec)
	picker.search = pe:CreateSearchBox(parent, spec.placeholder, function(text)
		showSuggestions(pe, picker, text)
	end, SEARCH_DELAY_SEC)
	picker.search:HookScript("OnEditFocusGained", function()
		picker.searchIDs, picker.searchNames = searchableNames(pe, spec.extraIDs)
	end)
	-- Replaces the search box's own Enter (which only drops focus): nothing found keeps the text to fix.
	picker.search:SetScript("OnEnterPressed", function(box)
		pick(picker, pe.ProtectionLogic.ParseItemInput(box:GetText()) or picker.firstMatch)
	end)
	picker.search:HookScript("OnEditFocusLost", function()
		C_Timer.After(HIDE_DELAY_SEC, function() picker.suggestions:Hide() end)
	end)
	if ChatEdit_InsertLink then
		hooksecurefunc("ChatEdit_InsertLink", function(link)
			if picker.search:HasFocus() and link then
				picker.search:SetText(link)
			end
		end)
	end
end

--- A drop button and a search box in `parent`; the caller places `picker.drop` and `picker.search`.
--- `spec`: placeholder (search box text), onPick(itemID), extraIDs() (more items to offer, optional).
function Tradewright:CreateItemPicker(parent, spec)
	local picker = { onPick = spec.onPick }
	createDropButton(self, picker, parent)
	createSearch(self, picker, parent, spec)
	createSuggestions(self, picker, parent)
	return picker
end
