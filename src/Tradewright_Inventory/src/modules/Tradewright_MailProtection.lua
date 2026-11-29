local _, Tradewright = ...

-- Protected items in the mail: reagents held back from crafters are marked, and the bank character
-- restocks the other characters up to their keep amounts (ProtectionLogic.BuildRestockPlan).

--- Marks the missing items of mail destinations that protection rules hold back (`protected`), so
--- the panel says why they stay. Returns `plan`.
function Tradewright:MarkMailProtected(plan)
	for _, dest in ipairs(plan) do
		for _, item in ipairs(dest.missing or {}) do
			item.protected = self:GetItemProtectionKeep(item.itemID, "mail") ~= nil or nil
		end
	end
	return plan
end

-- What this character can give for restocks: sellable bag items above its own rules and above what
-- the other mail rows (`held`) already take.
local function spareForRestock(pe, bags, held)
	local spare = {}
	for itemID, bag in pairs(bags) do
		if bag.sellable then
			spare[itemID] = math.max(0, pe:GetItemProtectionSpare(itemID, "mail", bag.quantity) - (held[itemID] or 0))
		end
	end
	return spare
end

--- On the bank character: adds a "restock" destination to `plan` for each character below the keep
--- amount of a rule with Restock ticked, filled from the bags.
function Tradewright:AddRestockDestinations(plan, bags, held)
	local PL = self.ProtectionLogic
	local store, holdings = self:GetItemProtectionStore(), self:GetItemHoldings()
	PL.ForgetArrivedRestocks(store, holdings, time())
	local restocks = PL.BuildRestockPlan(store, holdings, spareForRestock(self, bags, held), self:GetCharacterKey())
	for _, dest in ipairs(self:SetMailRecipients(restocks)) do
		dest.kind, dest.complete, dest.missing = "restock", true, {}
		for _, item in ipairs(dest.items) do
			item.name = bags[item.itemID] and bags[item.itemID].name or self:GetItemDisplayName(item.itemID)
		end
		plan[#plan + 1] = dest
	end
end

--- A restock parcel went: it counts as held by its character until it arrives.
function Tradewright:NoteMailRestockSent(parcel)
	local PL = self.ProtectionLogic
	local store, holdings = self:GetItemProtectionStore(), self:GetItemHoldings()
	local record = holdings[parcel.characterKey]
	for _, item in ipairs(parcel.items) do
		local before = PL.HeldBy(record, item.itemID)
		PL.NoteRestockSent(store, parcel.characterKey, { itemID = item.itemID, quantity = item.quantity, before = before }, time())
	end
end
