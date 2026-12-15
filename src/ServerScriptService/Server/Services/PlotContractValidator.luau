--!strict
-- Boot-time 3D PlotTemplate contract validator.
-- Verifies PlotSpawn, CollectPad, and Slot_01..Slot_20 tags & required attributes
-- so missing or misnamed 3D anchors fail loudly in plain Portuguese/English text on boot.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)

local PlotContractValidator = {}

local function hasTag(inst: Instance, tag: string): boolean
	local ok, result = pcall(function()
		return CollectionService:HasTag(inst, tag)
	end)
	if ok then
		return result
	end
	return false
end

local function checkCommonAnchorAttributes(
	inst: Instance,
	expectedAnchorType: string,
	errors: { string }
): ()
	if not inst:IsA("BasePart") then
		table.insert(
			errors,
			string.format(
				"[PlotContract] Âncora '%s' precisa ser BasePart / Anchor '%s' must be a BasePart (got %s).",
				inst:GetFullName(),
				inst.Name,
				inst.ClassName
			)
		)
	end

	if not hasTag(inst, "PlotAnchor") then
		table.insert(
			errors,
			string.format(
				"[PlotContract] Âncora '%s' sem tag 'PlotAnchor' / Missing 'PlotAnchor' tag on '%s'.",
				inst.Name,
				inst:GetFullName()
			)
		)
	end

	local anchorType = inst:GetAttribute("AnchorType")
	if anchorType ~= expectedAnchorType then
		table.insert(
			errors,
			string.format(
				"[PlotContract] Atributo 'AnchorType' inválido em '%s': esperado '%s', encontrado '%s' / Invalid AnchorType.",
				inst.Name,
				expectedAnchorType,
				tostring(anchorType)
			)
		)
	end

	local slotName = inst:GetAttribute("SlotName")
	if type(slotName) ~= "string" or #slotName == 0 then
		table.insert(
			errors,
			string.format(
				"[PlotContract] Atributo 'SlotName' ausente ou vazio em '%s' / Missing 'SlotName' attribute.",
				inst.Name
			)
		)
	end

	local slotIndex = inst:GetAttribute("SlotIndex")
	if type(slotIndex) ~= "number" or slotIndex ~= math.floor(slotIndex) then
		table.insert(
			errors,
			string.format(
				"[PlotContract] Atributo 'SlotIndex' inválido em '%s' (esperado inteiro) / Invalid integer 'SlotIndex'.",
				inst.Name
			)
		)
	end
end

function PlotContractValidator.validate(template: Instance?): (boolean, { string })
	local errors: { string } = {}

	if not template then
		table.insert(
			errors,
			"[PlotContract] ServerStorage.PlotTemplate não encontrado / Missing ServerStorage.PlotTemplate."
		)
		return false, errors
	end

	if not template:IsA("Model") then
		table.insert(
			errors,
			string.format(
				"[PlotContract] PlotTemplate precisa ser um Model (encontrado %s) / Must be a Model.",
				template.ClassName
			)
		)
	else
		local model = template :: Model
		if not model.PrimaryPart then
			table.insert(
				errors,
				"[PlotContract] PlotTemplate.PrimaryPart não definido / Missing PrimaryPart on PlotTemplate."
			)
		end
	end

	local spawnCount = 0
	local collectPadCount = 0
	local foundSlots: { [number]: Instance } = {}

	for _, desc in template:GetDescendants() do
		if hasTag(desc, "PlotSpawn") then
			spawnCount += 1
			checkCommonAnchorAttributes(desc, "PlotSpawn", errors)
		end

		if hasTag(desc, "CollectPad") then
			collectPadCount += 1
			checkCommonAnchorAttributes(desc, "CollectPad", errors)
		end

		if hasTag(desc, "PlotSlot") then
			checkCommonAnchorAttributes(desc, "PlotSlot", errors)
			local idx = desc:GetAttribute("SlotIndex")
			if type(idx) == "number" and idx == math.floor(idx) then
				if idx < 1 or idx > GameConfig.SLOTS_PER_PLOT then
					table.insert(
						errors,
						string.format(
							"[PlotContract] Slot '%s' com SlotIndex=%d fora do intervalo 1..%d / Out of range.",
							desc.Name,
							idx,
							GameConfig.SLOTS_PER_PLOT
						)
					)
				elseif foundSlots[idx] then
					table.insert(
						errors,
						string.format(
							"[PlotContract] SlotIndex=%d duplicado em '%s' e '%s' / Duplicate SlotIndex.",
							idx,
							foundSlots[idx].Name,
							desc.Name
						)
					)
				else
					foundSlots[idx] = desc
					local expectedName = string.format("Slot_%02d", idx)
					local slotName = desc:GetAttribute("SlotName")
					if desc.Name ~= expectedName then
						table.insert(
							errors,
							string.format(
								"[PlotContract] Nome esperado '%s' para SlotIndex=%d (encontrado '%s') / Name mismatch.",
								expectedName,
								idx,
								desc.Name
							)
						)
					end
					if slotName ~= expectedName then
						table.insert(
							errors,
							string.format(
								"[PlotContract] Atributo SlotName esperado '%s' em '%s' (encontrado '%s').",
								expectedName,
								desc.Name,
								tostring(slotName)
							)
						)
					end
					local displayFrame = desc:FindFirstChild("DisplayFrame")
					if not displayFrame or not displayFrame:IsA("BasePart") then
						table.insert(
							errors,
							string.format(
								"[PlotContract] '%s' sem filho BasePart 'DisplayFrame' / Missing DisplayFrame part.",
								expectedName
							)
						)
					end
				end
			end
		end
	end

	if spawnCount == 0 then
		table.insert(
			errors,
			"[PlotContract] Âncora 'PlotSpawn' ausente (tag 'PlotSpawn') / Missing PlotSpawn anchor."
		)
	elseif spawnCount > 1 then
		table.insert(
			errors,
			string.format(
				"[PlotContract] Múltiplas âncoras 'PlotSpawn' (%d) — esperado exatamente 1 / Expected 1 PlotSpawn.",
				spawnCount
			)
		)
	end

	if collectPadCount == 0 then
		table.insert(
			errors,
			"[PlotContract] Âncora 'CollectPad' ausente (tag 'CollectPad') / Missing CollectPad anchor."
		)
	elseif collectPadCount > 1 then
		table.insert(
			errors,
			string.format(
				"[PlotContract] Múltiplas âncoras 'CollectPad' (%d) — esperado exatamente 1 / Expected 1 CollectPad.",
				collectPadCount
			)
		)
	end

	for slotIndex = 1, GameConfig.SLOTS_PER_PLOT do
		if not foundSlots[slotIndex] then
			local expectedName = string.format("Slot_%02d", slotIndex)
			table.insert(
				errors,
				string.format(
					"[PlotContract] Slot ausente: '%s' (tag 'PlotSlot', SlotIndex=%d) / Missing slot.",
					expectedName,
					slotIndex
				)
			)
		end
	end

	return #errors == 0, errors
end

function PlotContractValidator.logReport(template: Instance?): (boolean, { string })
	local ok, errors = PlotContractValidator.validate(template)
	if ok then
		print(string.format("[PlotContractValidator] OK — PlotTemplate validado (%d slots).", GameConfig.SLOTS_PER_PLOT))
	else
		warn(string.format("[PlotContractValidator] FALHA — %d erro(s) encontrados no PlotTemplate:", #errors))
		for _, msg in errors do
			warn("  " .. msg)
		end
	end
	return ok, errors
end

return PlotContractValidator
