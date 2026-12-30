-- Shows every text tagged "Translated" in the player's language: German, otherwise English.
-- For testing: LocalPlayer:SetAttribute("Language", "de" or "en")
local CollectionService = game:GetService("CollectionService")
local LocalizationService = game:GetService("LocalizationService")
local player = game:GetService("Players").LocalPlayer

local TAG = "Translated"

local function language()
	return player:GetAttribute("Language")
		or if LocalizationService.RobloxLocaleId:lower():sub(1, 2) == "de" then "de" else "en"
end

local function update(label)
	local text = label:GetAttribute(language())
	if text then
		label.Text = text
	end
end

local function watch(label)
	label:GetAttributeChangedSignal("de"):Connect(function() update(label) end)
	label:GetAttributeChangedSignal("en"):Connect(function() update(label) end)
	update(label)
end

local function updateAll()
	for _, label in CollectionService:GetTagged(TAG) do
		update(label)
	end
end

CollectionService:GetInstanceAddedSignal(TAG):Connect(watch)
for _, label in CollectionService:GetTagged(TAG) do
	watch(label)
end
LocalizationService:GetPropertyChangedSignal("RobloxLocaleId"):Connect(updateAll)
player:GetAttributeChangedSignal("Language"):Connect(updateAll)
