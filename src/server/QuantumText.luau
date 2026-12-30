-- Bilingual texts. L(de, en) can be used like a string with .. and :format().
-- The server stores both languages as attributes, the LocalScript QuantumLanguage shows the right one.
local Text = {}
Text.__index = Text

local function pick(value, language)
	return if getmetatable(value) == Text then value[language] else value
end

function Text.new(de, en)
	return setmetatable({ de = de, en = en }, Text)
end

function Text.format(self, ...)
	local de, en = { ... }, { ... }
	for i = 1, select("#", ...) do
		de[i], en[i] = pick(de[i], "de"), pick(en[i], "en")
	end
	return Text.new(self.de:format(unpack(de)), self.en:format(unpack(en)))
end

function Text.__concat(a, b)
	return Text.new(pick(a, "de") .. pick(b, "de"), pick(a, "en") .. pick(b, "en"))
end

function Text.show(label, value)
	label:SetAttribute("de", pick(value, "de"))
	label:SetAttribute("en", pick(value, "en"))
end

return Text
