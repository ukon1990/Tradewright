local _, Tradewright = ...

-- What a controller can reach in a window: its visible buttons, checkboxes and text boxes, and the
-- scroll areas they sit in.

local GamepadLogic = Tradewright.GamepadLogic
local GamepadTargets = {}
Tradewright.GamepadTargets = GamepadTargets

local TARGET_KINDS = { Button = true, CheckButton = true, EditBox = true }

--- The frame's box in screen pixels, so frames of different scale compare; nil before it is laid out.
function GamepadTargets.Box(frame)
	local left, bottom, width, height = frame:GetRect()
	if not left or width < 1 or height < 1 then
		return nil
	end
	local scale = frame:GetEffectiveScale()
	return { left = left * scale, right = (left + width) * scale, top = (bottom + height) * scale, bottom = bottom * scale }
end

-- Protected buttons are left out: only the player's own click or key binding may press them.
local function isTarget(frame)
	return TARGET_KINDS[frame:GetObjectType()] and not frame.gamepadSkip and not frame:IsProtected()
		and frame:IsMouseEnabled() and frame:IsEnabled()
end

local function isScrollBar(frame, parent)
	return frame:GetObjectType() == "Slider" or frame == parent.ScrollBar
end

local function collect(parent, scroll, targets)
	for _, frame in ipairs({ parent:GetChildren() }) do
		if not frame:IsForbidden() and frame:IsVisible() and not isScrollBar(frame, parent) then
			local box = isTarget(frame) and GamepadTargets.Box(frame)
			if box then
				targets[#targets + 1] = { frame = frame, box = box, scroll = scroll }
			end
			collect(frame, frame:GetObjectType() == "ScrollFrame" and frame or scroll, targets)
		end
	end
	return targets
end

--- Every target in the window `root`, also those scrolled out of view: { frame, box, scroll }.
function GamepadTargets.Collect(root)
	return collect(root, nil, {})
end

--- The targets the player can see.
function GamepadTargets.InView(targets)
	local shown = {}
	for _, target in ipairs(targets) do
		local view = target.scroll and GamepadTargets.Box(target.scroll)
		if not view or GamepadLogic.IsCenterInside(target.box, view) then
			shown[#shown + 1] = target
		end
	end
	return shown
end

function GamepadTargets.InScroll(targets, scroll)
	local inside = {}
	for _, target in ipairs(targets) do
		if target.scroll == scroll then
			inside[#inside + 1] = target
		end
	end
	return inside
end

--- The first scroll area in `root` with more than it shows, also one holding only text; nil when none.
function GamepadTargets.FindScroll(root)
	for _, frame in ipairs({ root:GetChildren() }) do
		if not frame:IsForbidden() and frame:IsVisible() then
			if frame:GetObjectType() == "ScrollFrame" and frame:GetVerticalScrollRange() >= 1 then
				return frame
			end
			local scroll = GamepadTargets.FindScroll(frame)
			if scroll then
				return scroll
			end
		end
	end
	return nil
end

--- Scrolls down by screen pixels (negative: up), as far as there is room. Returns the pixels moved.
function GamepadTargets.ScrollBy(scroll, pixels)
	local scale = scroll:GetEffectiveScale()
	local before = scroll:GetVerticalScroll()
	local wanted = math.max(0, math.min(scroll:GetVerticalScrollRange(), before + pixels / scale))
	-- Through the scroll bar when there is one, so its thumb follows.
	if scroll.ScrollBar and scroll.ScrollBar.SetValue then
		scroll.ScrollBar:SetValue(wanted)
	end
	-- Also set here: a bar left at `wanted` by an earlier scroll does nothing when set to it again.
	scroll:SetVerticalScroll(wanted)
	return (scroll:GetVerticalScroll() - before) * scale
end
