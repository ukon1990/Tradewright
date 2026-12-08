local _, Tradewright = ...

-- Controller navigation in the Tradewright window: the d-pad moves a gold marker between controls,
-- other buttons click, go back, change tab and scroll. Buttons not listed here, and buttons pressed
-- with Shift, Ctrl or Alt held, go on to the game.

local GamepadLogic, GamepadTargets = Tradewright.GamepadLogic, Tradewright.GamepadTargets

local REPEAT_DELAY_SEC = 0.35
local REPEAT_INTERVAL_SEC = 0.08
local PAGE_FRACTION = 0.8 -- of the scroll area's height, so some rows stay in view
local MARKER_THICKNESS = 2

local navigator -- the frame that listens to the controller
local marker -- gold outline around the focused control
local focused -- target (see GamepadTargets.Collect) the marker is on

local function runScript(frame, name)
	local handler = frame:GetScript(name)
	if handler then
		handler(frame)
	end
end

local function createMarker()
	local f = CreateFrame("Frame")
	for _, edge in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
		local line = f:CreateTexture(nil, "OVERLAY")
		Tradewright:ColorTexture(line, "gold", 1)
		if edge == "TOP" or edge == "BOTTOM" then
			line:SetPoint(edge .. "LEFT")
			line:SetPoint(edge .. "RIGHT")
			line:SetHeight(MARKER_THICKNESS)
		else
			line:SetPoint("TOP" .. edge)
			line:SetPoint("BOTTOM" .. edge)
			line:SetWidth(MARKER_THICKNESS)
		end
	end
	return f
end

local function clearFocus()
	if not focused then
		return
	end
	local frame = focused.frame
	focused = nil
	marker:Hide()
	marker:SetParent(navigator)
	runScript(frame, "OnLeave")
end

-- The marker becomes a child of the control, so it hides, scrolls and is clipped with it.
local function focus(target)
	clearFocus()
	if not target then
		return
	end
	focused = target
	marker:SetParent(target.frame)
	marker:ClearAllPoints()
	marker:SetAllPoints(target.frame)
	marker:SetFrameLevel(target.frame:GetFrameLevel() + 5)
	marker:Show()
	runScript(target.frame, "OnEnter") -- the tooltip, as under the mouse
end

local function isInside(frame, ancestor)
	while frame do
		if frame == ancestor then
			return true
		end
		frame = frame:GetParent()
	end
	return false
end

-- A dropdown list opened from the window or one of its popups.
local function openDropdown(window)
	local list = _G.DropDownList1
	if not (list and list:IsShown()) then
		return nil
	end
	return isInside(_G.UIDROPDOWNMENU_OPEN_MENU, window) and list or nil
end

-- Windows opened from the Tradewright window; while one is open the controller works in it.
local POPUP_NAMES = {
	"TradewrightCopyFrame",
	"Tradewright_UIAppInfoWindow",
	"Tradewright_UICartPasteWindow",
	"Tradewright_UIItemDetails",
	"Tradewright_UIProtectWindow",
	"Tradewright_UISupplyWindow",
}

local function openPopup()
	for _, name in ipairs(POPUP_NAMES) do
		local frame = _G[name]
		if frame and frame:IsShown() then
			return frame
		end
	end
	return nil
end

local function activeRoot()
	local window = Tradewright.ui.mainFrame
	local front = openPopup() or window
	return openDropdown(front) or front
end

-- All targets now on offer. Rows are reused as lists change, so the focused one is looked up anew.
local function currentTargets()
	local targets = GamepadTargets.Collect(activeRoot())
	local lastFrame = focused and focused.frame
	for _, target in ipairs(targets) do
		if target.frame == lastFrame then
			focused = target
			return targets, target
		end
	end
	return targets, nil
end

local function focusActiveTab(targets)
	local tabButton = Tradewright.ui.tabButtons[Tradewright:GetActiveMainTab()]
	for _, target in ipairs(targets) do
		if target.frame == tabButton then
			return focus(target)
		end
	end
	focus(GamepadTargets.InView(targets)[1])
end

-- Where the marker starts, or starts over when its control is gone.
local function focusAgain(targets)
	if focused then
		return focus(GamepadLogic.Nearest(focused.box, GamepadTargets.InView(targets)))
	end
	focusActiveTab(targets)
end

-- Scrolling a table hands its row frames to other rows, so the focus is found by place, not by frame.
local function focusAt(box)
	focus(GamepadLogic.Nearest(box, GamepadTargets.InView(GamepadTargets.Collect(activeRoot()))))
end

local function focusAndReveal(target)
	local view = target.scroll and GamepadTargets.Box(target.scroll)
	local pixels = view and GamepadLogic.ScrollToReveal(target.box, view) or 0
	if pixels == 0 then
		return focus(target)
	end
	local moved = GamepadTargets.ScrollBy(target.scroll, pixels)
	local box = target.box
	focusAt({ left = box.left, right = box.right, top = box.top + moved, bottom = box.bottom + moved })
end

-- Up and down stay in the list the marker is in until its end.
local function moveInScroll(targets, current, direction)
	local target = GamepadLogic.PickTarget(current.box, GamepadTargets.InScroll(targets, current.scroll), direction)
	if target then
		focusAndReveal(target)
		return true
	end
	local height = current.box.top - current.box.bottom
	if math.abs(GamepadTargets.ScrollBy(current.scroll, direction == "down" and height or -height)) < 1 then
		return false
	end
	focusAt(current.box)
	return true
end

local function move(direction)
	local targets, current = currentTargets()
	if not current then
		return focusAgain(targets)
	end
	local vertical = direction == "up" or direction == "down"
	if vertical and current.scroll and moveInScroll(targets, current, direction) then
		return
	end
	local target = GamepadLogic.PickTarget(current.box, GamepadTargets.InView(targets), direction)
	if target then
		focusAndReveal(target)
	end
end

local function click(mouseButton)
	local targets, current = currentTargets()
	if not current then
		return focusAgain(targets)
	end
	if current.frame:GetObjectType() == "EditBox" then
		current.frame:SetFocus()
	elseif mouseButton == "LeftButton" or current.frame.gamepadRightClick then
		-- Click runs OnClick for any mouse button, and most handlers would take a right click as a left one.
		current.frame:Click(mouseButton)
	end
end

-- One step back: stop typing, close the dropdown, the popup, then the window.
local function back()
	local window = Tradewright.ui.mainFrame
	local typingIn = GetCurrentKeyBoardFocus()
	local popup = openPopup()
	if typingIn and (isInside(typingIn, window) or isInside(typingIn, popup)) then
		typingIn:ClearFocus()
	elseif openDropdown(popup or window) then
		CloseDropDownMenus()
	else
		(popup or window):Hide()
	end
end

-- Scrolls the list the marker is in, else the window's first that has more to show.
local function scrollPage(direction)
	local _, current = currentTargets()
	local scroll = current and current.scroll
	if not scroll or scroll:GetVerticalScrollRange() < 1 then
		scroll = GamepadTargets.FindScroll(activeRoot())
	end
	if not scroll then
		return
	end
	GamepadTargets.ScrollBy(scroll, direction * PAGE_FRACTION * scroll:GetHeight() * scroll:GetEffectiveScale())
	if current and current.scroll == scroll then
		focusAt(current.box)
	end
end

--- Shows the next (`step` 1) or previous (-1) tab of the Tradewright window.
function Tradewright:CycleDashboardTab(step)
	local window = self.ui and self.ui.mainFrame
	if not (window and window:IsShown()) then
		return
	end
	local shown = {}
	for _, tab in ipairs(self.DASHBOARD_TABS) do
		if self:IsDashboardTabShown(tab.id) then
			shown[#shown + 1] = tab.id
		end
	end
	self:ShowDashboardTab(GamepadLogic.Cycle(shown, self:GetActiveMainTab(), step))
	if focused then
		focusActiveTab(GamepadTargets.Collect(window))
	end
end

local function changeTab(step)
	if not openPopup() then
		Tradewright:CycleDashboardTab(step)
	end
end

-- The game names buttons by place: PAD1 is A on Xbox and Cross on PlayStation.
local ACTIONS = {
	PADDUP = { run = function() move("up") end, repeats = true },
	PADDDOWN = { run = function() move("down") end, repeats = true },
	PADDLEFT = { run = function() move("left") end, repeats = true },
	PADDRIGHT = { run = function() move("right") end, repeats = true },
	PAD1 = { run = function() click("LeftButton") end },
	PAD2 = { run = back },
	PAD3 = { run = function() click("RightButton") end },
	PADLSHOULDER = { run = function() changeTab(-1) end },
	PADRSHOULDER = { run = function() changeTab(1) end },
	PADLTRIGGER = { run = function() scrollPage(-1) end, repeats = true },
	PADRTRIGGER = { run = function() scrollPage(1) end, repeats = true },
}

-- The game's yes/no question is answered with the game's own controls.
local function isGameQuestionOpen()
	return _G.StaticPopup1 and _G.StaticPopup1:IsShown()
end

-- Not while a game window or question is in front, or while a key is being chosen in the settings.
local function isListening()
	local pe = Tradewright
	return pe:GetSetting("general.gamepadNavigation", true) and not pe.ui.keyCaptureButton and not isGameQuestionOpen()
		and pe:ShouldShowAddonForeground(pe:EnsureDynamicLayeringState())
end

local function stopRepeat()
	navigator:SetScript("OnUpdate", nil)
end

local function startRepeat(action)
	local wait = REPEAT_DELAY_SEC
	navigator:SetScript("OnUpdate", function(_, elapsed)
		wait = wait - elapsed
		if wait <= 0 then
			wait = REPEAT_INTERVAL_SEC
			action.run()
		end
	end)
end

local pressed = {} -- buttons taken on the way down, so their release is taken too

local function onButtonDown(self, button)
	if InCombatLockdown() then
		return -- SetPropagateKeyboardInput is not allowed in combat
	end
	local heldForGame = IsModifierKeyDown() or Tradewright:IsGamepadModifier(button)
	local action = not heldForGame and isListening() and ACTIONS[button] or nil
	self:SetPropagateKeyboardInput(not action)
	stopRepeat()
	if not action then
		return
	end
	pressed[button] = true
	if action.repeats then
		startRepeat(action)
	end
	action.run()
end

local function onButtonUp(self, button)
	stopRepeat()
	if not InCombatLockdown() then
		self:SetPropagateKeyboardInput(not pressed[button])
	end
	pressed[button] = nil
end

local function reset()
	stopRepeat()
	wipe(pressed)
	clearFocus()
end

--- Listens to the controller while `window` is open and the player is out of combat.
function Tradewright:EnableGamepadNavigation(window)
	if navigator then
		return
	end
	navigator = CreateFrame("Frame", nil, window)
	if not navigator.EnableGamePadButton then
		return
	end
	marker = createMarker()
	marker:Hide()
	navigator:SetScript("OnGamePadButtonDown", onButtonDown)
	navigator:SetScript("OnGamePadButtonUp", onButtonUp)
	navigator:SetScript("OnHide", reset)
	navigator:SetScript("OnEvent", function(self, event)
		reset()
		self:EnableGamePadButton(event == "PLAYER_REGEN_ENABLED")
	end)
	navigator:RegisterEvent("PLAYER_REGEN_DISABLED")
	navigator:RegisterEvent("PLAYER_REGEN_ENABLED")
	navigator:EnableGamePadButton(not InCombatLockdown())
end
