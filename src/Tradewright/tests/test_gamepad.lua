-- Run with: lua5.1 tests/test_gamepad.lua (from Tradewright root)
-- Which controller buttons the Tradewright window takes, and which go on to the game.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."

local inCombat, modifierDown, inForeground, navigationOn = false, false, true, true
_G.InCombatLockdown = function() return inCombat end
_G.IsModifierKeyDown = function() return modifierDown end
_G.GetCurrentKeyBoardFocus = function() return nil end
_G.wipe = function(t) for k in pairs(t) do t[k] = nil end end
_G.GetCVarBool = function() return false end
_G.GetBindingText = function(key) return key end
_G.RegisterStateDriver = function() end
local bound = {}
_G.SetOverrideBindingClick = function(_, _, key, name, mouseButton) bound[key] = name .. ":" .. mouseButton end
_G.ClearOverrideBindings = function() for key in pairs(bound) do bound[key] = nil end end

-- A frame that remembers its scripts; every other method does nothing.
local function newFrame()
	local frame = { scripts = {}, shown = true }
	function frame:SetScript(name, handler) self.scripts[name] = handler end
	function frame:GetScript(name) return self.scripts[name] end
	function frame:SetPropagateKeyboardInput(propagate) self.propagates = propagate end
	function frame:EnableGamePadButton(enabled) self.listens = enabled end
	function frame:IsShown() return self.shown end
	function frame:Hide() self.shown = false end
	function frame:GetParent() return self.parent end
	function frame:SetParent(parent) self.parent = parent end
	function frame:Show() self.shown = true end
	function frame:CreateTexture() return newFrame() end
	return setmetatable(frame, { __index = function() return function() end end })
end

local created = {}
_G.CreateFrame = function()
	created[#created + 1] = newFrame()
	return created[#created]
end
_G.UIParent = newFrame()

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
function pe:StylePanel() end
function pe:CreateText()
	local text = newFrame()
	function text:GetStringWidth() return 100 end
	function text:GetStringHeight() return 12 end
	return text
end
function pe:Colorize(text) return text end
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
pe:EnableGamepadNavigation()
local navigator
for _, frame in ipairs(created) do
	navigator = frame.scripts.OnGamePadButtonDown and frame or navigator
end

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
assert(press("PADBACK") == true, "other buttons go to the game")
assert(release("PADBACK") == true, "and so does their release")

press("PADRSHOULDER")
assert(release("PADBACK") == true, "a game button let go while one of ours is held")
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
local bagWindow = newFrame()
pe:AddGamepadWindow(bagWindow)
assert(press("PADRSHOULDER") == false, "the bag window takes the controller while the Tradewright window is behind")
release("PADRSHOULDER")
bagWindow.shown = false
expectPassedOn("no window of ours shown")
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

-- A bag slot of the game's: A and X reach it through a binding, never as an addon click.
local slot = newFrame()
slot.gamepadSecureClick, slot.gamepadSkip, slot.parent = true, false, bagWindow
function slot:GetObjectType() return "Button" end
function slot:IsVisible() return true end
function slot:IsForbidden() return false end
function slot:IsProtected() return false end
function slot:IsMouseEnabled() return true end
function slot:IsEnabled() return true end
function slot:GetRect() return 10, 10, 30, 30 end
function slot:GetEffectiveScale() return 1 end
function slot:GetFrameLevel() return 1 end
function slot:GetChildren() end
function slot:Click() error("a bag slot must not be clicked from addon code") end
function bagWindow:GetChildren() return slot end
function bagWindow:GetRect() return 0, 0, 100, 100 end
function bagWindow:GetEffectiveScale() return 1 end
bagWindow.shown, popup.shown = true, false
_G.StaticPopup1 = newFrame()
_G.GameTooltip = newFrame()
_G.StaticPopup1.shown = false
press("PADDRIGHT")
release("PADDRIGHT")
assert(bound.PAD1 == "TradewrightGamepadSecureClick:LeftButton" and bound.PAD3, "the marker on a slot binds A and X")
assert(press("PAD1") == true and release("PAD1") == true, "A goes on to the binding")
local hintBar
for _, frame in ipairs(created) do
	hintBar = rawget(frame, "text") and frame or hintBar
end
assert(hintBar and hintBar.shown, "the hints show while the marker is on a slot")
_G.StaticPopup1.shown = true
assert(press("PAD1") == true and next(bound) == nil, "a game question drops the marker and its bindings")
release("PAD1")
_G.StaticPopup1.shown = false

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
