-- Run with: lua5.1 tests/test_gamepad.lua (from Tradewright root)
-- Which controller buttons the Tradewright window takes, and which go on to the game.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."

local inCombat, modifierDown, inForeground, navigationOn = false, false, true, true
_G.InCombatLockdown = function() return inCombat end
_G.IsModifierKeyDown = function() return modifierDown end
_G.GetCurrentKeyBoardFocus = function() return nil end
_G.wipe = function(t) for k in pairs(t) do t[k] = nil end end

-- A frame that remembers its scripts; every other method does nothing.
local function newFrame()
	local frame = { scripts = {}, shown = true }
	function frame:SetScript(name, handler) self.scripts[name] = handler end
	function frame:GetScript(name) return self.scripts[name] end
	function frame:SetPropagateKeyboardInput(propagate) self.propagates = propagate end
	function frame:EnableGamePadButton(enabled) self.listens = enabled end
	function frame:IsShown() return self.shown end
	function frame:Hide() self.shown = false end
	function frame:GetParent() return nil end
	function frame:CreateTexture() return newFrame() end
	return setmetatable(frame, { __index = function() return function() end end })
end

local created = {}
_G.CreateFrame = function()
	created[#created + 1] = newFrame()
	return created[#created]
end

local shownTab = "overview"
local window = newFrame()
local pe = {
	ui = { mainFrame = window, tabButtons = {} },
	DASHBOARD_TABS = { { id = "overview" }, { id = "export" }, { id = "settings" } },
}
function pe:GetSetting() return navigationOn end
function pe:EnsureDynamicLayeringState() return {} end
function pe:ShouldShowAddonForeground() return inForeground end
function pe:ColorTexture() end
function pe:IsGamepadModifier(button) return button == "PADLTRIGGER" end
function pe:IsDashboardTabShown(id) return id ~= "export" end
function pe:GetActiveMainTab() return shownTab end
function pe:ShowDashboardTab(id) shownTab = id end

for _, path in ipairs({ "/src/util/Tradewright_GamepadLogic.lua", "/../Tradewright_UI/src/ui/Tradewright_GamepadTargets.lua",
	"/../Tradewright_UI/src/ui/Tradewright_Gamepad.lua" }) do
	local chunk, err = loadfile(root .. path)
	assert(chunk, err)
	chunk("Tradewright_UI", pe)
end
pe:EnableGamepadNavigation(window)
local navigator = created[1]

local function press(button)
	navigator.propagates = "not set"
	navigator.scripts.OnGamePadButtonDown(navigator, button)
	return navigator.propagates
end
local function release(button)
	navigator.scripts.OnGamePadButtonUp(navigator, button)
	return navigator.propagates
end

assert(press("PADRSHOULDER") == false and shownTab == "settings", "next tab, past one not on offer")
assert(release("PADRSHOULDER") == false, "its release is taken too")
assert(press("PAD4") == true, "other buttons go to the game")
assert(release("PAD4") == true, "and so does their release")

press("PADRSHOULDER")
assert(release("PAD4") == true, "a game button let go while one of ours is held")
assert(release("PADRSHOULDER") == false)

local function expectPassedOn(why)
	local before = shownTab
	assert(press("PADRSHOULDER") ~= false and shownTab == before, why)
	release("PADRSHOULDER")
end
assert(press("PADLTRIGGER") == true, "a button acting as Shift, Ctrl or Alt")
release("PADLTRIGGER")
modifierDown = true
expectPassedOn("with Shift, Ctrl or Alt held")
modifierDown, inForeground = false, false
expectPassedOn("behind a game window")
inForeground, navigationOn = true, false
expectPassedOn("switched off")
navigationOn, pe.ui.keyCaptureButton = true, {}
expectPassedOn("while a key is being chosen")
pe.ui.keyCaptureButton = nil

inCombat = true
assert(press("PADRSHOULDER") == "not set", "in combat the protected call is not made")
inCombat = false
navigator.scripts.OnEvent(navigator, "PLAYER_REGEN_DISABLED")
assert(navigator.listens == false, "combat starts: stops listening")
navigator.scripts.OnEvent(navigator, "PLAYER_REGEN_ENABLED")
assert(navigator.listens == true, "combat ends: listens again")

local popup = newFrame()
_G.Tradewright_UIDashboard = window
_G.Tradewright_UICartPasteWindow = popup
_G.TradewrightBags = newFrame()
local tabBefore = shownTab
press("PADRSHOULDER")
assert(shownTab == tabBefore, "tabs stay put under a popup")
press("PAD2")
assert(not popup.shown and window.shown, "back closes the popup first")
press("PAD2")
assert(not window.shown and _G.TradewrightBags.shown, "then the window, and nothing else")

-- The bar still holds an earlier scroll's value: setting it again must still move the list.
local scroll = { offset = 0, ScrollBar = { SetValue = function() end } }
function scroll:GetEffectiveScale() return 2 end
function scroll:GetVerticalScroll() return self.offset end
function scroll:GetVerticalScrollRange() return 100 end
function scroll:SetVerticalScroll(offset) self.offset = offset end
assert(pe.GamepadTargets.ScrollBy(scroll, 80) == 80 and scroll.offset == 40, "scrolls in screen pixels")
assert(pe.GamepadTargets.ScrollBy(scroll, 999) == 120 and scroll.offset == 100, "stops at the end")
assert(pe.GamepadTargets.ScrollBy(scroll, 10) == 0, "no room left")
print("OK  gamepad")
