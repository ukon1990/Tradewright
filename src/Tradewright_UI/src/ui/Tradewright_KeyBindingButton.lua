local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- A button for one game key binding. It saves to the game's own key bindings, so the game's
-- Key Bindings window shows the same key.

local MODIFIER_KEYS = {
	LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true, LMETA = true, RMETA = true,
}

-- The game names a key with its modifiers in this order: ALT-CTRL-SHIFT-KEY.
local function pressedKey(key)
	return (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "")
		.. (IsShiftKeyDown() and "SHIFT-" or "") .. key
end

-- Unbinds every key bound to `binding` (GetBindingKey returns all of them).
local function clearBinding(binding)
	for _, key in ipairs({ GetBindingKey(binding) }) do
		SetBinding(key)
	end
end

-- The game's names for mouse buttons in a binding. Left and right are left out: while capturing
-- they restart the capture and clear the key.
local MOUSE_BUTTON_KEYS = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }

local function bindKey(binding, key)
	clearBinding(binding)
	-- SetBinding refuses a binding name the game has not read from Bindings.xml, which it reads only
	-- when the client starts: after an update that adds one, a /reload is not enough.
	if key and not SetBinding(key, binding) then
		Tradewright:PrintMessage(L["The game does not know this key binding yet. Restart the game, then set the key again."])
	end
	SaveBindings(GetCurrentBindingSet())
end

-- While `button` is capturing, the next key, wheel turn or middle / side mouse button becomes the
-- binding, with any Alt, Ctrl or Shift held. Escape ends the capture without a change.
local function listenForKeys(button, binding, stopCapture)
	local function capture(key)
		if key and not InCombatLockdown() then
			bindKey(binding, pressedKey(key))
		end
		stopCapture()
	end
	button:SetScript("OnKeyDown", function(_, key)
		if not MODIFIER_KEYS[key] then
			capture(key ~= "ESCAPE" and key or nil)
		end
	end)
	button:SetScript("OnMouseWheel", function(self, delta)
		if self.capturing then
			capture(delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN")
		end
	end)
	button:SetScript("OnMouseDown", function(self, mouseButton)
		if self.capturing and MOUSE_BUTTON_KEYS[mouseButton] then
			capture(MOUSE_BUTTON_KEYS[mouseButton])
		end
	end)
end

--- Shows the key bound to `binding`. A click takes the next key, mouse wheel turn or middle / side
--- mouse button pressed (see listenForKeys); a right-click clears it. Bindings can't change in
--- combat, so clicks then do nothing.
function Tradewright:CreateKeyBindingButton(parent, binding, width)
	local button = self:CreateButton(parent, "", nil, { width = width })
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	function button:Refresh()
		local key = GetBindingKey(binding)
		self:SetText(self.capturing and L["Press a key…"] or key and GetBindingText(key) or L["Not set"])
	end
	local function stopCapture()
		button.capturing = false
		button:EnableKeyboard(false)
		button:EnableMouseWheel(false) -- let the settings list scroll again
		button:Refresh()
	end
	button:SetScript("OnClick", function(self, mouseButton)
		if InCombatLockdown() then
			return
		end
		if mouseButton == "RightButton" then
			bindKey(binding, nil)
			return stopCapture()
		end
		self.capturing = true
		self:EnableKeyboard(true)
		self:SetPropagateKeyboardInput(false)
		self:EnableMouseWheel(true)
		self:Refresh()
	end)
	listenForKeys(button, binding, stopCapture)
	button:SetScript("OnHide", stopCapture)
	stopCapture()
	return button
end
