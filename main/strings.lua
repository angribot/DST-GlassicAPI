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

GlassicAPI.MergeStringsToGLOBAL(strings)
GlassicAPI.MergeTranslationFromPO(env.MODROOT .. "languages")

function GLOBAL.UpdateGlassicStrings()
	local file, errormsg = GLOBAL.io.open(env.MODROOT .. "languages/strings.pot", "w")
	if not file then
		print("Can't generate " .. env.MODROOT .. "languages/strings.pot" .. "\n" .. tostring(errormsg))
		return
	end
	GlassicAPI.MakePOTFromStrings(file, strings)
end
