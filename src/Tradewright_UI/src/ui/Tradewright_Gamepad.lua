local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Controller navigation in the Tradewright windows: the Tradewright window, and windows added with
-- AddGamepadWindow (the bag and bank windows). The d-pad moves a gold marker between controls, also
-- from one window to the next; other buttons click, go back, change tab, switch window and scroll.
-- Buttons not listed here, and buttons pressed with Shift, Ctrl or Alt held, go on to the game.

local GamepadLogic, GamepadTargets = Tradewright.GamepadLogic, Tradewright.GamepadTargets

local REPEAT_DELAY_SEC = 0.35
local REPEAT_INTERVAL_SEC = 0.08
local PAGE_FRACTION = 0.8 -- of the scroll area's height, so some rows stay in view
local MARKER_THICKNESS = 2
local SECURE_CLICK_NAME = "TradewrightGamepadSecureClick"

local navigator -- the frame that listens to the controller
local marker -- gold outline around the focused control
local focused -- target (see GamepadTargets.Collect) the marker is on
local addedWindows = {} -- { frame, cycleTab } from AddGamepadWindow
local updateHints, hideHints -- the button hints, defined further down

-- ---------- clicks only the player may make ----------

-- The game's own bag slots (`gamepadSecureClick = true`) use items, and a click from addon code
-- gets that blocked. While the marker is on one, A and X are bound to a hidden secure button that
-- clicks the slot for the player. The game drops the bindings as combat starts, from secure code:
-- the navigator stops listening then and could not do it itself.
local bindingOwner = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
bindingOwner:SetAttribute("_onstate-combat", [[ if newstate == "on" then self:ClearBindings() end ]])
RegisterStateDriver(bindingOwner, "combat", "[combat] on; off")

local secureClick = CreateFrame("Button", SECURE_CLICK_NAME, UIParent, "SecureActionButtonTemplate")
secureClick:Hide()
secureClick:SetAttribute("type", "click")
-- One click direction only, the one key bindings use, so a press is one click.
secureClick:RegisterForClicks(GetCVarBool("ActionButtonUseKeyDown") and "AnyDown" or "AnyUp")

local boundTo -- the slot A and X are bound to now

local function bindSecureClick(frame)
	if frame == boundTo or InCombatLockdown() then
		return
	end
	boundTo = frame
	if frame then
		secureClick:SetAttribute("clickbutton", frame)
		SetOverrideBindingClick(bindingOwner, true, "PAD1", SECURE_CLICK_NAME, "LeftButton")
		SetOverrideBindingClick(bindingOwner, true, "PAD3", SECURE_CLICK_NAME, "RightButton")
	else
		ClearOverrideBindings(bindingOwner)
		secureClick:SetAttribute("clickbutton", nil)
	end
end

local function isSecureFocus()
	return focused ~= nil and focused.frame.gamepadSecureClick == true
end

-- ---------- the marker ----------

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
	-- The marker hides and shows with its control, also when the game closes or opens the window:
	-- A and X go back to the game meanwhile.
	f:SetScript("OnHide", function()
		bindSecureClick(nil)
		hideHints()
	end)
	f:SetScript("OnShow", function()
		bindSecureClick(isSecureFocus() and focused.frame or nil)
		if focused then
			updateHints()
		end
	end)
	return f
end

-- A secure slot's own OnEnter and OnLeave run the game's code, which must not run as addon code.
local function enter(frame)
	if frame.gamepadSecureClick then
		bindSecureClick(frame)
		if frame.gamepadTooltip then
			frame.gamepadTooltip(frame)
		end
	else
		runScript(frame, "OnEnter") -- the tooltip, as under the mouse
	end
end

local function leave(frame)
	if not frame.gamepadSecureClick then
		return runScript(frame, "OnLeave")
	end
	bindSecureClick(nil)
	if GameTooltip:IsOwned(frame) then
		GameTooltip:Hide()
	end
end

-- ---------- button hints ----------

local hintBar -- under the window the marker is in: what each button does there
local HINT_PAD = 6

local function createHintBar()
	local bar = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	bar:SetFrameStrata("DIALOG")
	bar:SetClampedToScreen(true)
	Tradewright:StylePanel(bar, "surface2")
	bar.text = Tradewright:CreateText(bar, "GameFontHighlightSmall", "textPrimary", "LEFT")
	bar.text:SetPoint("LEFT", bar, "LEFT", HINT_PAD, 0)
	return bar
end

-- The game's own name for a controller button: "A" or "Cross", as set in its controller options.
local function buttonName(key)
	local text = GetBindingText(key)
	return Tradewright:Colorize(text ~= nil and text ~= "" and text or key, "gold")
end

-- `gamepadHints` on a control, a table or a function returning one, names what A and X do there.
local function ownHints(frame)
	local hints = frame.gamepadHints
	if type(hints) == "function" then
		hints = hints(frame)
	end
	return hints or {}
end

local function hintText(frame, window, windowCount)
	local own = ownHints(frame)
	local parts = { buttonName("PAD1") .. " " .. (own.PAD1 or L["Click"]) }
	if frame.gamepadSecureClick or frame.gamepadRightClick then
		parts[#parts + 1] = buttonName("PAD3") .. " " .. (own.PAD3 or L["Right-click"])
	end
	parts[#parts + 1] = buttonName("PAD2") .. " " .. L["Back"]
	if frame.gamepadMenu then
		parts[#parts + 1] = buttonName("PAD4") .. " " .. (own.PAD4 or L["Menu"])
	elseif windowCount > 1 then
		parts[#parts + 1] = buttonName("PAD4") .. " " .. L["Next window"]
	end
	if window and window.cycleTab then
		parts[#parts + 1] = buttonName("PADLSHOULDER") .. "/" .. buttonName("PADRSHOULDER") .. " " .. L["Tab"]
	end
	return table.concat(parts, "   ")
end

-- Shown under the window (or popup) that holds `frame`.
local function showHints(frame, window, windowCount, anchor)
	hintBar = hintBar or createHintBar()
	hintBar.text:SetText(hintText(frame, window, windowCount))
	hintBar:SetSize(hintBar.text:GetStringWidth() + 2 * HINT_PAD, hintBar.text:GetStringHeight() + 2 * HINT_PAD)
	hintBar:ClearAllPoints()
	hintBar:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)
	hintBar:Show()
end

function hideHints()
	if hintBar then
		hintBar:Hide()
	end
end

local function clearFocus()
	if not focused then
		return
	end
	local frame = focused.frame
	focused = nil
	hideHints()
	marker:Hide()
	marker:SetParent(navigator)
	leave(frame)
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
	enter(target.frame)
	updateHints()
end

-- ---------- windows ----------

local function isInside(frame, ancestor)
	while frame do
		if frame == ancestor then
			return true
		end
		frame = frame:GetParent()
	end
	return false
end

local function isInsideAny(frame, ancestors)
	for _, ancestor in ipairs(ancestors) do
		if isInside(frame, ancestor) then
			return true
		end
	end
	return false
end

-- A dropdown list opened from one of `roots`. The bag windows' menus hang off UIParent, so a menu
-- named like ours counts too.
local function openDropdown(roots)
	local list, menu = _G.DropDownList1, _G.UIDROPDOWNMENU_OPEN_MENU
	if not (list and list:IsShown() and menu) then
		return nil
	end
	local name = menu.GetName and menu:GetName() or ""
	return (isInsideAny(menu, roots) or string.find(name, "^Tradewright")) and list or nil
end

-- Windows opened from the Tradewright windows; while one is open the controller works in it.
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

local function cycleDashboardTab(step)
	Tradewright:CycleDashboardTab(step)
end

-- The windows the marker moves between, the Tradewright window first. It counts only while no game
-- window is in front of it.
local function shownWindows()
	local pe, shown = Tradewright, {}
	local main = pe.ui.mainFrame
	if main and main:IsShown() and pe:ShouldShowAddonForeground(pe:EnsureDynamicLayeringState()) then
		shown[1] = { frame = main, cycleTab = cycleDashboardTab }
	end
	for _, window in ipairs(addedWindows) do
		if window.frame:IsShown() then
			shown[#shown + 1] = window
		end
	end
	return shown
end

local function windowFrames(windows)
	local frames = {}
	for index, window in ipairs(windows) do
		frames[index] = window.frame
	end
	return frames
end

-- What the controller works in: an open popup or dropdown, else every shown window.
local function activeRoots()
	local popup = openPopup()
	local roots = popup and { popup } or windowFrames(shownWindows())
	local dropdown = openDropdown(roots)
	return dropdown and { dropdown } or roots
end

-- The window the marker is in, else the first one shown.
local function focusedWindow()
	local windows = shownWindows()
	for _, window in ipairs(windows) do
		if focused and isInside(focused.frame, window.frame) then
			return window
		end
	end
	return windows[1]
end

-- The hints for the marker's control, under the popup, dropdown or window it is in. Tab and the
-- next window are named only when they work from there.
function updateHints()
	local frame = focused.frame
	local windows = shownWindows()
	local window = nil
	for _, shown in ipairs(windows) do
		window = isInside(frame, shown.frame) and shown or window
	end
	local anchor = nil
	for _, root in ipairs(activeRoots()) do
		anchor = isInside(frame, root) and root or anchor
	end
	if openPopup() then
		return showHints(frame, nil, 1, anchor or frame)
	end
	showHints(frame, window, #windows, anchor or frame)
end

-- ---------- moving ----------

local function collectAll(roots)
	local targets = {}
	for _, root in ipairs(roots) do
		for _, target in ipairs(GamepadTargets.Collect(root)) do
			targets[#targets + 1] = target
		end
	end
	return targets
end

-- All targets now on offer. Rows are reused as lists change, so the focused one is looked up anew.
local function currentTargets()
	local targets = collectAll(activeRoots())
	local lastFrame = focused and focused.frame
	for _, target in ipairs(targets) do
		if target.frame == lastFrame then
			focused = target
			return targets, target
		end
	end
	return targets, nil
end

-- The control nearest the window's top left corner; `preferred(control)`, optional, picks the
-- controls to choose from.
local function focusFirstIn(frame, preferred)
	local targets = {}
	for _, target in ipairs(GamepadTargets.InView(GamepadTargets.Collect(frame))) do
		if not preferred or preferred(target.frame) then
			targets[#targets + 1] = target
		end
	end
	local box = GamepadTargets.Box(frame)
	local corner = box and { left = box.left, right = box.left, top = box.top, bottom = box.top }
	focus(corner and GamepadLogic.Nearest(corner, targets) or targets[1])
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
	local window = focusedWindow()
	if window and window.frame == Tradewright.ui.mainFrame and not openPopup() then
		return focusActiveTab(targets)
	end
	focus(GamepadTargets.InView(targets)[1])
end

-- Scrolling a table hands its row frames to other rows, so the focus is found by place, not by frame.
local function focusAt(box)
	focus(GamepadLogic.Nearest(box, GamepadTargets.InView(collectAll(activeRoots()))))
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

-- ---------- actions ----------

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

-- One step back: stop typing, close the dropdown, the popup, then the window the marker is in.
local function back()
	local popup = openPopup()
	local roots = popup and { popup } or windowFrames(shownWindows())
	local typingIn = GetCurrentKeyBoardFocus()
	local window = focusedWindow()
	if typingIn and isInsideAny(typingIn, roots) then
		typingIn:ClearFocus()
	elseif openDropdown(roots) then
		CloseDropDownMenus()
	elseif popup or window then
		(popup or window.frame):Hide()
	end
end

-- Scrolls the list the marker is in, else the window's first that has more to show.
local function scrollPage(direction)
	local _, current = currentTargets()
	local scroll = current and current.scroll
	if not scroll or scroll:GetVerticalScrollRange() < 1 then
		local window = focusedWindow()
		local root = openPopup() or (window and window.frame)
		scroll = root and GamepadTargets.FindScroll(root)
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

-- The shoulder buttons change tab in the window the marker is in.
local function changeTab(step)
	local window = not openPopup() and focusedWindow()
	if not (window and window.cycleTab) then
		return
	end
	window.cycleTab(step)
	if window.frame ~= Tradewright.ui.mainFrame and focused then
		focusAgain(collectAll(activeRoots()))
	end
end

local function nextWindow()
	local windows = shownWindows()
	if openPopup() or #windows < 2 then
		return
	end
	local frames = windowFrames(windows)
	local current = focusedWindow()
	focusFirstIn(GamepadLogic.Cycle(frames, current and current.frame, 1))
end

-- Y opens the menu of the control the marker is on (`gamepadMenu(frame)`, a bag slot's actions),
-- else moves the marker to the next window shown.
local function menuOrNextWindow()
	local _, current = currentTargets()
	if current and current.frame.gamepadMenu then
		return current.frame.gamepadMenu(current.frame)
	end
	nextWindow()
end

-- The game names buttons by place: PAD1 is A on Xbox and Cross on PlayStation. `secure`: on a
-- secure slot the press goes on to the game, where the slot's bindings take it.
local ACTIONS = {
	PADDUP = { run = function() move("up") end, repeats = true },
	PADDDOWN = { run = function() move("down") end, repeats = true },
	PADDLEFT = { run = function() move("left") end, repeats = true },
	PADDRIGHT = { run = function() move("right") end, repeats = true },
	PAD1 = { run = function() click("LeftButton") end, secure = true },
	PAD2 = { run = back },
	PAD3 = { run = function() click("RightButton") end, secure = true },
	PAD4 = { run = menuOrNextWindow },
	PADLSHOULDER = { run = function() changeTab(-1) end },
	PADRSHOULDER = { run = function() changeTab(1) end },
	PADLTRIGGER = { run = function() scrollPage(-1) end, repeats = true },
	PADRTRIGGER = { run = function() scrollPage(1) end, repeats = true },
}

-- ---------- listening ----------

-- The game's yes/no question is answered with the game's own controls.
local function isGameQuestionOpen()
	return _G.StaticPopup1 and _G.StaticPopup1:IsShown()
end

-- Not while a game window or question is in front, or while a key is being chosen in the settings.
local function isListening()
	local pe = Tradewright
	return pe:GetSetting("general.gamepadNavigation", true) and not pe.ui.keyCaptureButton and not isGameQuestionOpen()
		and (openPopup() ~= nil or #shownWindows() > 0)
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

-- The action for a press, or nil when it goes on to the game. Not listening drops the marker, so
-- A and X are not left bound to a slot while a game question waits for them.
local function actionFor(button)
	if IsModifierKeyDown() or Tradewright:IsGamepadModifier(button) then
		return nil
	end
	if not isListening() then
		clearFocus()
		return nil
	end
	local action = ACTIONS[button]
	if action and action.secure and isSecureFocus() then
		return nil
	end
	return action
end

local function onButtonDown(self, button)
	if InCombatLockdown() then
		return -- SetPropagateKeyboardInput is not allowed in combat
	end
	local action = actionFor(button)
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

--- Listens to the controller while one of the windows is open and the player is out of combat.
--- Called when the first of them is built; the navigator hangs off UIParent, so the windows added
--- with AddGamepadWindow work also when the Tradewright window was never opened.
function Tradewright:EnableGamepadNavigation()
	if navigator then
		return
	end
	navigator = CreateFrame("Frame", nil, UIParent)
	if not navigator.EnableGamePadButton then
		return
	end
	marker = createMarker()
	marker:Hide()
	navigator:SetScript("OnGamePadButtonDown", onButtonDown)
	navigator:SetScript("OnGamePadButtonUp", onButtonUp)
	navigator:SetScript("OnHide", reset)
	navigator:SetScript("OnEvent", function(self, event)
		if event == "CURSOR_CHANGED" then
			return focused and updateHints() -- A picks up or puts down
		end
		reset()
		if event == "PLAYER_REGEN_ENABLED" then
			boundTo = nil -- the state driver dropped the bindings in combat
		end
		self:EnableGamePadButton(event == "PLAYER_REGEN_ENABLED")
	end)
	navigator:RegisterEvent("CURSOR_CHANGED")
	navigator:RegisterEvent("PLAYER_REGEN_DISABLED")
	navigator:RegisterEvent("PLAYER_REGEN_ENABLED")
	navigator:EnableGamePadButton(not InCombatLockdown())
end

--- Lets the controller work in `frame`, a window beside the Tradewright window, while it is shown.
--- `cycleTab(step)`, optional, is what the shoulder buttons do in it.
function Tradewright:AddGamepadWindow(frame, cycleTab)
	addedWindows[#addedWindows + 1] = { frame = frame, cycleTab = cycleTab }
	self:EnableGamepadNavigation()
end

-- The game's own controller mode: the player plays with a controller, not only has one plugged in.
local function isControllerMode()
	return InputUtil ~= nil and InputUtil.IsGamepadUIEnabled ~= nil and InputUtil.IsGamepadUIEnabled() == true
end

--- Puts the marker in window `frame` as it opens, in the game's controller mode, so the button
--- hints show at once. `preferred(control)`, optional, picks the controls to start on.
function Tradewright:FocusGamepadWindow(frame, preferred)
	if not navigator or InCombatLockdown() or not isControllerMode() or not isListening() then
		return
	end
	if not (focused and isInside(focused.frame, frame)) then
		focusFirstIn(frame, preferred)
	end
end
