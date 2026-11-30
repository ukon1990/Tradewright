local _, Tradewright = ...

-- The Reagents slot of a salvage recipe (Prospecting, Milling) in the game's profession window:
-- which item it holds, and putting one there.
--
-- The game keeps the item to destroy in the recipe form's transaction and draws it in the form's
-- salvage slot. Its own item list sets both and then announces the change, which is what makes the
-- Mill or Prospect button follow. FillSalvageSlot does the same three steps. Nothing is cast: the
-- player still presses the game's button.

-- The open recipe form and its transaction while they can hold an item to salvage, or nil.
local function salvageForm()
	local page = Tradewright.IS_RETAIL and _G.ProfessionsFrame and _G.ProfessionsFrame.CraftingPage
	local form = page and page.SchematicForm
	local transaction = form and form.GetTransaction and form:GetTransaction()
	if transaction and type(transaction.GetSalvageAllocation) == "function" then
		return form, transaction
	end
	return nil
end

-- The event the game's form sends when an item is placed.
local function allocationsModifiedEvent()
	local formMixin = _G.ProfessionsRecipeSchematicFormMixin
	return formMixin and formMixin.Event and formMixin.Event.AllocationsModified
end

--- The item in the game's Reagents slot of the open salvage recipe, or nil.
function Tradewright:GetSalvageSlotItemID()
	local _, transaction = salvageForm()
	if not transaction then
		return nil
	end
	-- An item whose stack has since been used up can fail to answer.
	local ok, itemID = pcall(function()
		local item = transaction:GetSalvageAllocation()
		return item and item:GetItemID()
	end)
	return ok and tonumber(itemID) or nil
end

local function canMakeItemByGUID()
	return Item ~= nil and type(Item.CreateFromItemGUID) == "function"
		and ItemLocation ~= nil and C_Item ~= nil and type(C_Item.GetItemGUID) == "function"
end

--- Whether this client lets an item be put in the Reagents slot from here.
function Tradewright:CanFillSalvageSlot()
	local form, transaction = salvageForm()
	return form ~= nil and canMakeItemByGUID()
		and type(transaction.SetSalvageAllocation) == "function"
		and form.salvageSlot ~= nil and type(form.salvageSlot.SetItem) == "function"
		and type(form.TriggerEvent) == "function" and allocationsModifiedEvent() ~= nil
end

-- The stack in a bag slot as the game's item object, or nil for an empty slot. Made from the
-- stack's GUID, as the game's own item list does: once the stack is used up the game asks the placed
-- item for its GUID on every bag change, and an item made from a bag slot raises an error there.
local function itemOfBagSlot(bag, slot)
	local ok, itemGUID = pcall(C_Item.GetItemGUID, ItemLocation:CreateFromBagAndSlot(bag, slot))
	return ok and itemGUID and Item:CreateFromItemGUID(itemGUID) or nil
end

--- Puts the largest bag stack of `itemID` that holds at least `minimum` in the game's Reagents
--- slot. Returns whether it was placed.
function Tradewright:FillSalvageSlot(itemID, minimum)
	if not self:CanFillSalvageSlot() then
		return false
	end
	local bag, slot = self:FindLargestBagStack(itemID, minimum)
	if not bag then
		return false
	end
	local form, transaction = salvageForm()
	local item = itemOfBagSlot(bag, slot)
	return item ~= nil and (pcall(function()
		transaction:SetSalvageAllocation(item)
		form.salvageSlot:SetItem(item)
		form:TriggerEvent(allocationsModifiedEvent())
	end))
end
