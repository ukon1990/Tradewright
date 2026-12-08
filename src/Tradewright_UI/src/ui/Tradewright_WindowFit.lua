local _, Tradewright = ...

-- Keeps the Tradewright window inside the screen. The saved size and scale may come from a larger screen;
-- they are only limited while shown, so they apply again in full where there is room.

local WindowFit = {
	MIN_WIDTH = 860, MIN_HEIGHT = 580,
	MAX_WIDTH = 1400, MAX_HEIGHT = 980,
	SCREEN_MARGIN = 10, -- left free in total, across both sides
}
Tradewright.WindowFit = WindowFit

local function clamp(value, low, high)
	return math.max(low, math.min(value, high))
end

--- `wanted` and the result: { width, height, scale }; the result also has maxWidth and maxHeight.
--- The size gives way first, so text stays readable; the scale only drops when the smallest size has no room.
function WindowFit.Fit(wanted, screenWidth, screenHeight)
	local roomWidth = screenWidth - WindowFit.SCREEN_MARGIN
	local roomHeight = screenHeight - WindowFit.SCREEN_MARGIN
	local scale = math.min(wanted.scale, roomWidth / WindowFit.MIN_WIDTH, roomHeight / WindowFit.MIN_HEIGHT)
	local maxWidth = clamp(roomWidth / scale, WindowFit.MIN_WIDTH, WindowFit.MAX_WIDTH)
	local maxHeight = clamp(roomHeight / scale, WindowFit.MIN_HEIGHT, WindowFit.MAX_HEIGHT)
	return {
		scale = scale,
		width = clamp(wanted.width, WindowFit.MIN_WIDTH, maxWidth),
		height = clamp(wanted.height, WindowFit.MIN_HEIGHT, maxHeight),
		maxWidth = maxWidth,
		maxHeight = maxHeight,
	}
end

local function setResizeLimits(frame, maxWidth, maxHeight)
	if frame.SetResizeBounds then
		frame:SetResizeBounds(WindowFit.MIN_WIDTH, WindowFit.MIN_HEIGHT, maxWidth, maxHeight)
	elseif frame.SetMinResize and frame.SetMaxResize then
		frame:SetMinResize(WindowFit.MIN_WIDTH, WindowFit.MIN_HEIGHT)
		frame:SetMaxResize(maxWidth, maxHeight)
	end
end

--- Gives the window its saved size and scale, as far as the screen has room for them.
function Tradewright:ApplyWindowScale()
	local frame = self.ui and self.ui.mainFrame
	if not frame then
		return
	end
	local fit = WindowFit.Fit({
		width = tonumber(self:GetSetting("appearance.windowWidth", 940)) or 940,
		height = tonumber(self:GetSetting("appearance.windowHeight", 640)) or 640,
		scale = tonumber(self:GetSetting("appearance.windowScale", 1)) or 1,
	}, UIParent:GetWidth(), UIParent:GetHeight())
	frame:SetScale(fit.scale)
	setResizeLimits(frame, fit.maxWidth, fit.maxHeight)
	frame:SetSize(fit.width, fit.height)
end

--- Fits the window whenever it opens and when the game's resolution or UI scale changes.
function Tradewright:KeepWindowOnScreen(frame)
	local function fit()
		self:ApplyWindowScale()
	end
	frame:HookScript("OnShow", fit)
	local watcher = CreateFrame("Frame")
	watcher:RegisterEvent("DISPLAY_SIZE_CHANGED")
	watcher:RegisterEvent("UI_SCALE_CHANGED")
	watcher:SetScript("OnEvent", fit)
end
