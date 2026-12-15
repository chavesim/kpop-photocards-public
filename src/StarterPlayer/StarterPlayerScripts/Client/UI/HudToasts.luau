--!strict
-- Auto-fading toast notification stack for HudView.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

local HudToasts = {}

function HudToasts.createStack(parent: Instance): Frame
	local toasts = Instance.new("Frame")
	toasts.Name = "ToastStack"
	toasts.AnchorPoint = Vector2.new(0.5, 0)
	toasts.Position = UDim2.new(0.5, 0, 0, 74)
	toasts.Size = UDim2.new(0.86, 0, 0, 140)
	toasts.BackgroundTransparency = 1
	toasts.Parent = parent

	local toastLim = Instance.new("UISizeConstraint")
	toastLim.MaxSize = Vector2.new(440, 140)
	toastLim.Parent = toasts

	local toastList = Instance.new("UIListLayout")
	toastList.Padding = UDim.new(0, 6)
	toastList.HorizontalAlignment = Enum.HorizontalAlignment.Center
	toastList.Parent = toasts

	return toasts
end

function HudToasts.push(container: Frame?, payload: any): ()
	if not container then
		return
	end
	local msg = ""
	local kind = "info"
	if type(payload) == "string" then
		msg = payload
	elseif type(payload) == "table" then
		msg = tostring(payload.message or payload.text or "")
		local rawKind = if type(payload.kind) == "string" then payload.kind else payload.level
		if type(rawKind) == "string" then
			kind = rawKind
		end
	end
	if #msg == 0 then
		return
	end

	local count = 0
	for _, ch in container:GetChildren() do
		if ch:IsA("Frame") then
			count += 1
			if count >= 3 then
				ch:Destroy()
			end
		end
	end

	local accent = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan)
	if kind == "success" then
		accent = UIHelpers.rgbToColor3(UITheme.COLORS.success)
	elseif kind == "warning" then
		accent = UIHelpers.rgbToColor3(UITheme.COLORS.warning)
	elseif kind == "error" then
		accent = UIHelpers.rgbToColor3(UITheme.COLORS.danger)
	end

	local toast = Instance.new("Frame")
	toast.Name = "Toast"
	toast.Size = UDim2.new(1, 0, 0, 40)
	toast.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	toast.BackgroundTransparency = 0.08
	toast.BorderSizePixel = 0
	toast.Parent = container
	UIHelpers.addCorner(toast, UITheme.RADIUS.md)
	UIHelpers.addStroke(toast, accent, 1.5, 0.1)
	UIHelpers.addPadding(toast, 4, 12, 4, 12)

	local lbl = UIHelpers.createLabel(toast, msg, UDim2.fromScale(1, 1), UITheme.TEXT_SIZES.sm, "heading")
	lbl.TextXAlignment = Enum.TextXAlignment.Center
	lbl.TextWrapped = true

	task.delay(3.2, function()
		if toast.Parent then
			toast:Destroy()
		end
	end)
end

return HudToasts
