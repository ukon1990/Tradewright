local _, Tradewright = ...

--- Pure helper for moving a focus marker between controls with a controller's d-pad. No WoW API.
--- A box is { left, right, top, bottom } in screen pixels, counted up from the bottom left corner.
local GamepadLogic = {}
Tradewright.GamepadLogic = GamepadLogic

-- A control straight ahead wins over a nearer one off to the side.
local SIDEWAYS_WEIGHT = 3
-- Between controls equally far ahead (a table row and the buttons in it), the best lined up wins.
local ALIGNMENT_WEIGHT = 0.1
local MIN_STEP = 1

local DIRECTIONS = {
	up = { vertical = true, sign = 1 },
	down = { vertical = true, sign = -1 },
	left = { vertical = false, sign = -1 },
	right = { vertical = false, sign = 1 },
}

local function centerX(box)
	return (box.left + box.right) / 2
end

local function centerY(box)
	return (box.top + box.bottom) / 2
end

-- Empty space between two ranges, 0 where they overlap.
local function gap(lowA, highA, lowB, highB)
	return math.max(0, lowA - highB, lowB - highA)
end

-- How far `box` is from `from` in `direction`; nil when it is not that way at all. Lower is better.
local function distance(from, box, direction)
	local dx, dy = centerX(box) - centerX(from), centerY(box) - centerY(from)
	local ahead = (direction.vertical and dy or dx) * direction.sign
	if ahead < MIN_STEP then
		return nil
	end
	if direction.vertical then
		return ahead + SIDEWAYS_WEIGHT * gap(from.left, from.right, box.left, box.right) + ALIGNMENT_WEIGHT * math.abs(dx)
	end
	return ahead + SIDEWAYS_WEIGHT * gap(from.bottom, from.top, box.bottom, box.top) + ALIGNMENT_WEIGHT * math.abs(dy)
end

-- The target `score` gives the lowest number; targets it gives nil are left out.
local function lowest(targets, score)
	local best, bestScore
	for _, target in ipairs(targets) do
		local value = score(target)
		if value and (not bestScore or value < bestScore) then
			best, bestScore = target, value
		end
	end
	return best
end

--- The target to move to from the box `from`, or nil at the edge. Each target has a `box`;
--- `directionName` is "up", "down", "left" or "right".
function GamepadLogic.PickTarget(from, targets, directionName)
	local direction = DIRECTIONS[directionName]
	return lowest(targets, function(target)
		return distance(from, target.box, direction)
	end)
end

--- The target whose centre is closest to the centre of `box`.
function GamepadLogic.Nearest(box, targets)
	return lowest(targets, function(target)
		local dx, dy = centerX(target.box) - centerX(box), centerY(target.box) - centerY(box)
		return dx * dx + dy * dy
	end)
end

function GamepadLogic.IsCenterInside(box, area)
	local x, y = centerX(box), centerY(box)
	return x >= area.left and x <= area.right and y >= area.bottom and y <= area.top
end

--- Pixels to scroll down (negative: up) so `box` is inside `view`; 0 when it already is.
function GamepadLogic.ScrollToReveal(box, view)
	if box.top > view.top then
		return view.top - box.top
	end
	return math.max(0, view.bottom - box.bottom)
end

--- The entry `step` places after `current`, going round at the ends.
function GamepadLogic.Cycle(list, current, step)
	for index, entry in ipairs(list) do
		if entry == current then
			return list[(index - 1 + step) % #list + 1]
		end
	end
	return list[1]
end

return GamepadLogic
