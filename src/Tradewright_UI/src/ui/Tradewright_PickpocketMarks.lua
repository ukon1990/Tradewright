local _, Tradewright = ...

-- For a rogue: a greyed Pick Pocket icon above the nameplate of each enemy whose pocket was
-- picked, so the ones still worth robbing are those without it. Only draws a texture on the
-- plate; it never targets or casts. Plates the game forbids addons to touch are left alone.
-- Forever keeps a unit's guid and creature type secret, so whether a mob has a pocket at all
-- cannot be read; a pick is remembered on its nameplate (forgotten when the plate goes away)
-- and, where the guid is readable, by the creature itself.

local PICK_POCKET_SPELL = 921
local ICON = "Interface\\Icons\\INV_Misc_Bag_11"
local ICON_SIZE = 16
local SHOW_SETTING = "farm.pickpocketMarks"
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

local function isEnemyCreature(pe, unit)
	return readable(pe, UnitCanAttack("player", unit)) and not readable(pe, UnitPlayerControlled(unit))
end

local function update(pe, unit)
	local plate = plateOf(unit)
	if not plate then
		return
	end
	local guid = readable(pe, UnitGUID(unit))
	local picked = pickedPlates[plate] or (guid ~= nil and pe:WasPocketPicked(guid))
	if not (picked and pe:GetSetting(SHOW_SETTING, true) == true and isEnemyCreature(pe, unit)) then
		if markByPlate[plate] then
			markByPlate[plate]:Hide()
		end
		return
	end
	local mark = markOn(plate)
	mark:SetDesaturated(true)
	mark:SetAlpha(0.7)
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

local function markTargetPicked(pe)
	local plate = plateOf("target")
	if plate then
		pickedPlates[plate] = true
		update(pe, "target")
	end
end

-- Pick Pocket is cast on the target: grey its plate's mark.
local function onCast(pe, unit, spellID)
	if unit == "player" and readable(pe, spellID) == PICK_POCKET_SPELL then
		markTargetPicked(pe)
	end
end

-- The game's "already had its pockets picked" error: someone (maybe on another visit) robbed the
-- target before. Matched against the game's own string; the event gives (type, message), older
-- clients only the message.
local function onErrorMessage(pe, first, second)
	local message = readable(pe, type(second) == "string" and second or first)
	if message and message == ERR_ALREADY_PICKPOCKETED then
		markTargetPicked(pe)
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
	UI_ERROR_MESSAGE = onErrorMessage,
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
