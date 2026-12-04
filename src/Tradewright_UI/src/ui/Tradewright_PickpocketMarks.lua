local _, Tradewright = ...

-- For a rogue: the Pick Pocket icon above the nameplate of each enemy whose pocket can be picked
-- (Tradewright:IsPickpocketable), greyed once its pocket was picked. Only draws a texture on the
-- plate; it never targets or casts. Plates the game forbids addons to touch are left alone.
-- Forever can keep a unit's guid secret: then the creature type alone says whether it has a
-- pocket, and a pick is remembered on its nameplate (forgotten when the plate goes away).

local PICK_POCKET_SPELL = 921
local ICON = "Interface\\Icons\\INV_Misc_Bag_11"
local ICON_SIZE = 16
local markByPlate, pickedPlates = {}, {}

local function plateOf(unit)
	local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit(unit)
	if plate and not (plate.IsForbidden and plate:IsForbidden()) then
		return plate
	end
	return nil
end

local function markOn(plate)
	local mark = markByPlate[plate]
	if not mark then
		-- Own frame above the plate's, so a nameplate addon's frames do not cover it.
		local holder = CreateFrame("Frame", nil, plate)
		holder:SetAllPoints()
		holder:SetFrameLevel(plate:GetFrameLevel() + 20)
		mark = holder:CreateTexture(nil, "OVERLAY")
		mark:SetSize(ICON_SIZE, ICON_SIZE)
		mark:SetPoint("BOTTOM", plate, "TOP", 0, 2)
		mark:SetTexture(ICON)
		markByPlate[plate] = mark
	end
	return mark
end

-- A value the client gave in the clear, else nil.
local function readable(pe, value)
	return not pe:IsSecret(value) and value or nil
end

-- The unit's npc id and guid; both nil when the guid is secret.
local function creatureOf(pe, unit)
	local guid = readable(pe, UnitGUID(unit))
	local kind, npcID = pe.SourceLogic.SourceOfGUID(guid)
	return kind == "npc" and npcID or nil, guid
end

-- Whether the game lets Pick Pocket aim at the unit: the range check answers nil for a unit the
-- spell cannot be cast on (no pocket) and true/false (in reach or not) for one it can. Used when
-- the creature type is secret. nil when the client gives no clear answer.
local function pickPocketAims(pe, unit)
	local inRange
	if C_Spell and C_Spell.IsSpellInRange then
		inRange = C_Spell.IsSpellInRange(PICK_POCKET_SPELL, unit)
	elseif IsSpellInRange and GetSpellInfo then
		inRange = IsSpellInRange(GetSpellInfo(PICK_POCKET_SPELL), unit)
	end
	if pe:IsSecret(inRange) then
		return nil
	end
	return inRange ~= nil
end

local function isEnemyCreature(pe, unit)
	return readable(pe, UnitCanAttack("player", unit)) and not readable(pe, UnitPlayerControlled(unit))
end

-- From the records and creature type when the client shows them, else from Pick Pocket's aim.
local function hasPocket(pe, unit, npcID)
	local typeID = tonumber(readable(pe, select(2, UnitCreatureType(unit))))
	if npcID or typeID then
		return pe:IsPickpocketable(npcID, typeID)
	end
	return pickPocketAims(pe, unit)
end

local function update(pe, unit)
	local plate = plateOf(unit)
	if not plate then
		return
	end
	local npcID, guid = creatureOf(pe, unit)
	if not (isEnemyCreature(pe, unit) and hasPocket(pe, unit, npcID)) then
		if markByPlate[plate] then
			markByPlate[plate]:Hide()
		end
		return
	end
	local picked = pickedPlates[plate] or (guid ~= nil and pe:WasPocketPicked(guid))
	local mark = markOn(plate)
	mark:SetDesaturated(picked)
	mark:SetAlpha(picked and 0.5 or 1)
	mark:Show()
end

local function forget(unit)
	local plate = plateOf(unit)
	if plate then
		pickedPlates[plate] = nil
		if markByPlate[plate] then
			markByPlate[plate]:Hide()
		end
	end
end

-- Pick Pocket is cast on the target: grey its plate's mark.
local function onCast(pe, unit, spellID)
	if unit == "player" and readable(pe, spellID) == PICK_POCKET_SPELL then
		local plate = plateOf("target")
		if plate then
			pickedPlates[plate] = true
			update(pe, "target")
		end
	end
end

-- After a pocket is picked (seen from the loot), grey that creature's mark.
function Tradewright:OnPocketPicked(guid)
	for _, plate in ipairs(C_NamePlate and C_NamePlate.GetNamePlates and C_NamePlate.GetNamePlates() or {}) do
		local unit = plate.namePlateUnitToken
		if unit and readable(self, UnitGUID(unit)) == guid then
			update(self, unit)
		end
	end
end

local HANDLERS = {
	NAME_PLATE_UNIT_ADDED = function(pe, unit) update(pe, unit) end,
	NAME_PLATE_UNIT_REMOVED = function(_, unit) forget(unit) end,
	UNIT_SPELLCAST_SUCCEEDED = function(pe, unit, _, spellID) onCast(pe, unit, spellID) end,
}

-- The class is checked on each event: at load the game may not know it yet. A failed draw is
-- reported once, so a broken mark shows instead of silently drawing nothing.
local reported = false
local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
	if not Tradewright.db or select(2, UnitClass("player")) ~= "ROGUE" then
		return
	end
	local ok, problem = pcall(HANDLERS[event], Tradewright, ...)
	if not ok and not reported then
		reported = true
		print("Tradewright: pickpocket mark failed: " .. tostring(problem))
	end
end)
for event in pairs(HANDLERS) do
	frame:RegisterEvent(event)
end
