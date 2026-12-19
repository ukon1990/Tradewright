-- Run with: lua5.1 tests/test_bag_buttons.lua (from Tradewright root); npm test runs it too.
-- Live bag slots are the game's own item buttons. The game's click code reads their bag and slot
-- from frame IDs, and an ID addon code set is tainted: protected uses (food, Pick Lock on a
-- lockbox) get blocked. So addon code must never set those IDs itself; only the secure handler
-- snippet does, and never in combat.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."

local failed = 0
local function check(name, cond, detail)
	if cond then
		print("OK  " .. name)
	else
		failed = failed + 1
		print("FAIL " .. name .. (detail and (" — " .. tostring(detail)) or ""))
	end
end

-- The frame and texture calls BagButtons makes that need no result; any other missing key is nil.
local NO_OP = {}
for _, name in ipairs({ "SetAllPoints", "SetPoint", "ClearAllPoints", "SetTexCoord", "SetAlpha",
	"SetColorTexture", "SetTexture", "SetSize", "Hide", "Show", "HookScript", "RegisterEvent" }) do
	NO_OP[name] = function() end
end

local function noOpMethods(methods)
	return function(_, key)
		return methods[key] or NO_OP[key]
	end
end

local function newTexture()
	return setmetatable({}, { __index = noOpMethods({}) })
end

local inSecureSnippet = false
local idsSetByAddon = 0
local eventFrames = {}

-- A frame stub: IDs, attributes and fields land on the table, so the test can read them back.
local function newFrame(name, parent, template)
	local frame = { name = name, parent = parent, template = template, attributes = {}, shown = true }
	local methods = {
		SetID = function(self, id)
			if not inSecureSnippet then
				idsSetByAddon = idsSetByAddon + 1
			end
			rawset(self, "id", id)
		end,
		GetID = function(self) return rawget(self, "id") or 0 end,
		SetAttribute = function(self, key, value) self.attributes[key] = value end,
		GetAttribute = function(self, key) return self.attributes[key] end,
		GetParent = function(self) return rawget(self, "parent") end,
		SetParent = function(self, newParent) rawset(self, "parent", newParent) end,
		GetName = function(self) return rawget(self, "name") end,
		SetBagID = function(self, bag) rawset(self, "bagID", bag) end,
		Show = function(self) self.shown = true end,
		Hide = function(self) self.shown = false end,
		SetScript = function(self, script, handler)
			if script == "OnEvent" then
				eventFrames[#eventFrames + 1] = self
			end
			rawset(self, script, handler)
		end,
		CreateTexture = newTexture,
		CreateFontString = newTexture,
	}
	return setmetatable(frame, { __index = noOpMethods(methods) })
end

_G.CreateFrame = function(_, name, parent, template)
	return newFrame(name, parent, template)
end
_G.UIParent = newFrame("UIParent")

local inCombat = false
_G.InCombatLockdown = function() return inCombat end

-- The game's secure handler API, as the snippet in BagButtons uses it: copy the attributes into IDs.
local frameRefs = {}
_G.SecureHandlerSetFrameRef = function(_, label, frame) frameRefs[label] = frame end
_G.SecureHandlerExecute = function(_, body)
	assert(not inCombat, "the secure handler API refuses to run in combat")
	assert(body:find("SetID"), "snippet sets the IDs")
	inSecureSnippet = true
	local slot = frameRefs.slot
	slot:SetID(slot:GetAttribute("tradewright-slot"))
	local parent = slot:GetParent()
	parent:SetID(parent:GetAttribute("tradewright-bag"))
	inSecureSnippet = false
end

_G.C_Container = { GetContainerNumSlots = function(bag) return ({ [0] = 2, [3] = 8 })[bag] or 0 end }

local pe = { IsBagWindowEnabled = function() return true end, GetLastBagIndex = function() return 4 end }
for _, path in ipairs({ "/src/util/Tradewright_ThemeLogic.lua", "/src/ui/Tradewright_Theme.lua",
	"/../Tradewright_Bags/src/Tradewright_BagButtons.lua" }) do
	local chunk, err = loadfile(root .. path)
	assert(chunk, err)
	chunk("Tradewright_Bags", pe)
end
_G.Tradewright = pe

local function fire(event)
	for _, frame in ipairs(eventFrames) do
		frame.OnEvent(frame, event)
	end
end

local content = newFrame(nil, nil)
local button = pe:AcquireLiveBagSlot(content, 3, 7)
check("Live slot uses the game's item button template", button.template == "ContainerFrameItemButtonTemplate")
check("Live slot ID is the slot", button:GetID() == 7)
check("Live slot's parent ID is the bag", button:GetParent():GetID() == 3)
check("Addon never writes the bag ID onto the game's button", rawget(button, "bagID") == nil)
check("Same slot gives the same button", pe:AcquireLiveBagSlot(content, 3, 7) == button)
check("A new slot stays hidden until a window places it", button.shown == false)

inCombat = true
local inFight = pe:AcquireLiveBagSlot(content, 2, 5)
check("A slot made in combat has no IDs yet", inFight:GetID() == 0)
inCombat = false
fire("PLAYER_REGEN_ENABLED")
check("Its IDs are set when combat ends", inFight:GetID() == 5 and inFight:GetParent():GetID() == 2)

fire("PLAYER_ENTERING_WORLD")
local made = pe:AcquireLiveBagSlot(nil, 0, 2)
check("Carried bags' slots are made ahead", made:GetID() == 2 and made:GetParent():GetID() == 0)
check("Making slots ahead leaves a placed bag in its window", button:GetParent():GetParent() == content)

check("Addon code never sets an ID itself", idsSetByAddon == 0, idsSetByAddon .. " set outside the snippet")

if failed > 0 then
	print(failed .. " bag button check(s) failed")
	os.exit(1)
end
print("All bag button checks passed")
