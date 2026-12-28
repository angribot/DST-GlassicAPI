local strings = {
	UI = {
		RARITY = {
			Glassic = "Glassic",
		},
	},
	SKIN_TAG_CATEGORIES = {
		COLLECTION = {
			GLASSIC = "Glassic Collection",
		},
	},
}

local Strings = require("glassicapi").Strings
Strings.Merge(strings)
Strings.LoadPO(MODROOT .. "languages")
