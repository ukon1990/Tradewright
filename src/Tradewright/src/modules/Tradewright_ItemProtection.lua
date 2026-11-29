local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Protected items: the saved rules (settings.itemProtection, see ProtectionLogic) and what the mail,
-- auction and bag code asks of them for the logged-in character.
local PL = Tradewright.ProtectionLogic

Tradewright.PROTECT_ALL = PL.ALL
Tradewright.PROTECT_EVERY_UNIT = PL.EVERY_UNIT

-- The keep amounts of the mail review and the Ignore and Keep rules of the Sell tab were saved apart
-- before protection rules existed; each moves into the rules once. The auction rules wait until
-- the auction module is loaded: it is the one that saves them.
local function moveOldRules(pe, store)
	local moved = 0
	if not store.movedMailKeeps then
		moved = PL.MoveOldMailKeeps(store, pe:GetSetting("mail.keepByCharacter"))
		pe:SetSetting("mail.keepByCharacter", nil)
		store.movedMailKeeps = true
	end
	local auction = not store.movedAuctionRules and pe.InitAuctionDB and pe:InitAuctionDB()
	if auction then
		moved = moved + PL.MoveOldAuctionRules(store, auction.rules and auction.rules.byItemID)
		auction.rules = { byItemID = {} }
		store.movedAuctionRules = true
	end
	if moved > 0 then
		pe:DebugLog("Protect", "moved old keep and ignore rules", { string.format("rules=%d", moved) })
	end
end

function Tradewright:GetItemProtectionStore()
	local store = self:GetSetting("itemProtection")
	if type(store) ~= "table" then
		store = {}
		self:SetSetting("itemProtection", store)
	end
	-- Only once every module's saved data has loaded, so no old rule is missed.
	if not (store.movedMailKeeps and store.movedAuctionRules) and IsLoggedIn() then
		moveOldRules(self, store)
	end
	return store
end

--- How many of `itemID` the logged-in character (or `characterKey`) keeps from `kind` ("mail" or
--- "post"): nil when not protected, PROTECT_EVERY_UNIT when every unit is.
function Tradewright:GetItemProtectionKeep(itemID, kind, characterKey)
	return PL.KeepFor(self:GetItemProtectionStore(), characterKey or self:GetCharacterKey(), tonumber(itemID), kind)
end

--- How many of `quantity` may go by `kind` once the rules have kept theirs.
function Tradewright:GetItemProtectionSpare(itemID, kind, quantity)
	return PL.Spare(self:GetItemProtectionStore(), self:GetCharacterKey(), tonumber(itemID), kind, quantity)
end

--- The keep amounts that hold items back from `kind` on this character: { [itemID] = keep }.
function Tradewright:GetItemProtectionKeepAmounts(kind)
	return PL.KeepAmounts(self:GetItemProtectionStore(), self:GetCharacterKey(), kind)
end

--- Whether any rule keeps some of `itemID` out of mail or posting on this character.
function Tradewright:IsItemProtected(itemID)
	return self:GetItemProtectionKeep(itemID, "mail") ~= nil or self:GetItemProtectionKeep(itemID, "post") ~= nil
end

--- The rule of `itemID` for `scope` (PROTECT_ALL or a character key; nil is this character).
function Tradewright:GetItemProtectionRule(scope, itemID)
	return PL.GetRule(self:GetItemProtectionStore(), scope or self:GetCharacterKey(), itemID)
end

--- Saves a rule (nil, or one protecting from nothing, removes it) and redraws what shows rules.
function Tradewright:SetItemProtectionRule(scope, itemID, rule)
	PL.SetRule(self:GetItemProtectionStore(), scope or self:GetCharacterKey(), itemID, rule)
	self:OnItemProtectionChanged()
end

--- Protects `itemID` from `kind` ("mail" or "post") in `scope` keeping `keep` (a number, or
--- PROTECT_EVERY_UNIT), or stops protecting it from `kind` when `keep` is nil; the other kind stays
--- as it is. Says so in chat and returns false when the rule also protects from the other kind with
--- another keep amount: one rule has one keep amount.
function Tradewright:SetItemProtectionKeep(scope, itemID, kind, keep)
	local rule = PL.WithKindKeep(self:GetItemProtectionRule(scope, itemID), kind, keep)
	if not rule then
		self:PrintMessage(L["This item's rule keeps another amount for both mail and the auction house. Change it in Settings, Protected items."])
		return false
	end
	self:SetItemProtectionRule(scope, itemID, rule)
	return true
end

--- Changes some fields of a rule, keeping the others; creates the rule when there is none.
function Tradewright:UpdateItemProtectionRule(scope, itemID, changes)
	local rule = {}
	for field, value in pairs(self:GetItemProtectionRule(scope, itemID) or {}) do
		rule[field] = value
	end
	for field, value in pairs(changes) do
		rule[field] = value
	end
	self:SetItemProtectionRule(scope, itemID, rule)
end

function Tradewright:ListItemProtectionRules()
	return PL.ListRules(self:GetItemProtectionStore())
end

local redrawPending = false

local function isShown(frame)
	return frame ~= nil and frame:IsShown()
end

-- Redraws the mail panel, the auction house rows, the bag window and the Protected items view.
local function redrawAfterChange(self)
	redrawPending = false
	local ui = self.ui or {}
	if isShown(ui.mailPanel) then
		self:RefreshMailPanel()
	end
	if isShown(ui.auctionPanel) then
		self:PrimeAuctionPanelRows()
		self:RefreshAuctionHousePanel()
	end
	if self.RequestBagWindowRefresh then
		self:RequestBagWindowRefresh()
	end
	if self.RefreshProtectedItemsView then
		self:RefreshProtectedItemsView()
	end
end

--- Redraws everything that shows rules once, a frame after the last of a run of changes
--- ("Keep what I have now" changes one rule per item).
function Tradewright:OnItemProtectionChanged()
	if not redrawPending then
		redrawPending = true
		C_Timer.After(0, function() redrawAfterChange(Tradewright) end)
	end
end
