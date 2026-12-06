-- Item and currency info: descriptors from the item API, auction tradeability, expansion filter tags and vendor prices.
local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
--- Profession crafting tier (1+) embedded in item hyperlink; matches default tooltip quality diamond.
function Tradewright:ParseProfessionQualityTierFromItemLink(link)
	if type(link) ~= "string" or link == "" then
		return nil
	end
	local expPart, tierStr = string.match(link, "\124A:Professions%-ChatIcon%-Quality([%-%d]*)%-Tier(%d+)")
	if not tierStr then
		return nil
	end
	local tier = tonumber(tierStr)
	if not tier or tier < 1 then
		return nil
	end
	if expPart and expPart ~= "" and tonumber(expPart) then
		tier = tier + 10
	end
	if tier > 10 then
		tier = tier - 10
	end
	return tier
end

--- The game's name of an item, or nil while the client has not loaded it (asking loads it).
function Tradewright:GameItemName(itemID)
	local byID = C_Item and C_Item.GetItemNameByID
	local getItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
	local name = (byID and byID(itemID)) or (getItemInfo and getItemInfo(itemID))
	return name ~= "" and name or nil
end

function Tradewright:ItemDescriptorFromID(itemID)
	if not itemID then
		return nil
	end

	local name, link, quality, itemLevel, minLevel, itemType, itemSubType, stackCount, equipLoc, icon, sellPrice,
		classID, subclassID, bindType, expansionID, setID, isCraftingReagent
	local getItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
	if getItemInfo then
		name, link, quality, itemLevel, minLevel, itemType, itemSubType, stackCount, equipLoc, icon, sellPrice,
			classID, subclassID, bindType, expansionID, setID, isCraftingReagent = getItemInfo(itemID)
	end

	local getItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
	local instantItemID, instantItemType, instantItemSubType, instantEquipLoc, instantIcon, instantClassID, instantSubClassID
	if getItemInfoInstant then
		instantItemID, instantItemType, instantItemSubType, instantEquipLoc, instantIcon, instantClassID,
			instantSubClassID = getItemInfoInstant(itemID)
	end

	return {
		itemID = itemID,
		name = name,
		link = link,
		quality = quality,
		itemLevel = itemLevel,
		minLevel = minLevel,
		itemType = itemType or instantItemType,
		itemSubType = itemSubType or instantItemSubType,
		stackCount = stackCount,
		equipLoc = equipLoc or instantEquipLoc,
		icon = icon or instantIcon,
		sellPrice = sellPrice,
		classID = classID or instantClassID,
		subclassID = subclassID or instantSubClassID,
		bindType = bindType,
		expansionID = expansionID,
		setID = setID,
		isCraftingReagent = isCraftingReagent,
		instantItemID = instantItemID,
	}
end

function Tradewright:ResolveItemDescriptor(itemID)
	if not itemID then
		return nil
	end
	local cache = self._itemDescCache
	if not cache then
		return self:ItemDescriptorFromID(itemID)
	end
	local existing = cache[itemID]
	if existing ~= nil then
		return existing
	end
	local desc = self:ItemDescriptorFromID(itemID)
	cache[itemID] = desc
	return desc
end

-- Enum.ItemBind members that keep an item off the auction house. Clients without a member skip it.
local UNTRADEABLE_BIND_TYPE_NAMES = {
	"OnAcquire", "Quest", "ToWoWAccount", "ToBnetAccount", "ToWoWAccountUntilEquipped", "ToBnetAccountUntilEquipped",
	"ToWarband",
}

local function isUntradeableBindType(bindType)
	local bindTypes = Enum and Enum.ItemBind
	if bindTypes then
		for _, name in ipairs(UNTRADEABLE_BIND_TYPE_NAMES) do
			if bindTypes[name] == bindType then
				return true
			end
		end
	end
	-- Older clients name only these two, as globals.
	return bindType == LE_ITEM_BIND_ON_ACQUIRE or bindType == LE_ITEM_BIND_QUEST
end

--- Uses static C_Item.GetItemInfo bind type only (not whether your stack is actually soulbound).
function Tradewright:IsItemLikelyTradeableOnAuctionByStaticInfo(itemID)
	itemID = tonumber(itemID)
	if not itemID or itemID <= 0 then
		return false
	end
	local desc = self:ResolveItemDescriptor(itemID)
	if not desc or not desc.name then
		return false
	end
	local bindType = tonumber(desc.bindType)
	return bindType == nil or not isUntradeableBindType(bindType)
end

--- Expansion filter tag of an item ("tww", "classic", ...), nil when unknown. The shipped data from
--- the game's item table comes first, as it needs no cached item; the item API covers items newer
--- than that data.
function Tradewright:GetItemExpansionTag(itemID)
	local ExpansionLogic = self.ExpansionLogic
	local expansion = ExpansionLogic.ItemExpansion(self.EXPANSION_DATA, itemID)
	if expansion == nil and tonumber(itemID) then
		local desc = self:ResolveItemDescriptor(tonumber(itemID))
		expansion = desc and desc.expansionID
	end
	return ExpansionLogic.TagOf(expansion)
end

-- English expansion names, for clients without the game's own EXPANSION_NAME<n> strings.
local EXPANSION_NAMES = {
	L["Classic"], L["The Burning Crusade"], L["Wrath of the Lich King"], L["Cataclysm"], L["Mists of Pandaria"],
	L["Warlords of Draenor"], L["Legion"], L["Battle for Azeroth"], L["Shadowlands"], L["Dragonflight"],
	L["The War Within"], L["Midnight"],
}

--- Display name of an expansion filter tag, nil for an unknown tag.
function Tradewright:GetExpansionTagName(tag)
	for index, known in ipairs(self.ExpansionLogic.TAGS) do
		if known == tag then
			return _G["EXPANSION_NAME" .. (index - 1)] or EXPANSION_NAMES[index]
		end
	end
	return nil
end

--- Expansion filter choices, newest first.
function Tradewright:GetExpansionFilterOptions()
	local options = { { value = "all", label = L["All expansions"] } }
	local tags = self.ExpansionLogic.TAGS
	for index = #tags, 1, -1 do
		options[#options + 1] = { value = tags[index], label = self:GetExpansionTagName(tags[index]) }
	end
	return options
end

function Tradewright:ResolveCurrencyDescriptor(currencyID)
	if not currencyID then
		return nil
	end
	local cache = self._currencyDescCache
	if not cache then
		return self:CurrencyDescriptorFromID(currencyID)
	end
	local existing = cache[currencyID]
	if existing ~= nil then
		return existing
	end
	local desc = self:CurrencyDescriptorFromID(currencyID)
	cache[currencyID] = desc
	return desc
end

function Tradewright:CurrencyDescriptorFromID(currencyID)
	if not currencyID then
		return nil
	end

	local info = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(currencyID)
	return self:SanitizeValue(info)
end

--- Copper to buy one item from a vendor (Retail C_Item); nil if not sold by vendors.
function Tradewright:GetItemVendorPurchaseCopper(itemID)
	itemID = tonumber(itemID)
	if not itemID then
		return nil
	end
	if C_Item and C_Item.GetItemVendorPrice then
		local c = tonumber(C_Item.GetItemVendorPrice(itemID))
		if c and c > 0 then
			return c
		end
	end
	return nil
end

--- Whether the item can be worn (gear): the game's own Ctrl-click tries it on.
function Tradewright:IsGearItem(itemID)
	local isEquippable = C_Item and C_Item.IsEquippableItem or IsEquippableItem
	return isEquippable ~= nil and isEquippable(itemID) == true
end

--- Vendor sell (to NPC) price per item; nil if unknown.
function Tradewright:GetItemVendorSellCopper(itemID)
	itemID = tonumber(itemID)
	if not itemID then
		return nil
	end
	if C_Item and C_Item.GetItemInfo then
		local _, _, _, _, _, _, _, _, _, _, sellPrice = C_Item.GetItemInfo(itemID)
		sellPrice = tonumber(sellPrice)
		if sellPrice and sellPrice > 0 then
			return sellPrice
		end
	end
	return nil
end
