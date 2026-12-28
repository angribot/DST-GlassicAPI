local function check_merge(strings, target)
	for key, value in pairs(strings) do
		if type(value) == "table" then
			local current = target[key]
			if type(current) == "string" then
				error("MERGE PROTECTION: Can not merge a table to a string!")
			elseif type(current) == "table" then
				check_merge(value, current)
			end
		end
	end
end

local function merge_into(strings, target, no_override)
	for key, value in pairs(strings) do
		if type(value) == "table" then
			if type(target[key]) ~= "table" then
				target[key] = {}
			end
			merge_into(value, target[key], no_override)
		elseif not no_override or target[key] == nil then
			target[key] = value
		end
	end
end

local function merge(strings, target, no_override)
	target = target or STRINGS
	if no_override then
		check_merge(strings, target)
	end
	merge_into(strings, target, no_override)
end

local function apply_translation(path, value)
	local rest = path:match("^STRINGS%.(.+)$")
	if not rest then
		return
	end
	local node, key = STRINGS, nil
	for part in rest:gmatch("[^.]+") do
		if key then
			node = node[key]
			if type(node) ~= "table" then
				return
			end
		end
		key = part
	end
	if type(node[key]) == "string" then
		node[key] = value
	end
end

local po_names = {
	zh = "chinese_s",
	zht = "chinese_t",
	chs = "chinese_s",
	cht = "chinese_t",
	sc = "chinese_s",
}

-- Pass an explicit directory, e.g. MODROOT .. "languages".
local function load_po(directory, lang)
	lang = lang or LanguageTranslator.defaultlang
	local name = po_names[lang]
	if not name then
		return
	end
	local path = directory .. "/" .. name .. ".po"
	if not resolvefilepath_soft(path) then
		print("Could not find a language file matching " .. path .. " in any of the search paths.")
		return
	end

	-- Vanilla LoadPOFile replaces a language and sets the default on its receiver.
	local translator = Translator()
	translator:LoadPOFile(path, lang)
	local translations = translator.languages[lang]
	local target = LanguageTranslator.languages[lang]
	if not (target and translations) then
		print("Glassic API: no loaded translation for " .. lang .. ", skip merging " .. path)
		return
	end

	merge_into(translations, target)
	-- Reapplying the whole language would undo other mods' changes to STRINGS.
	for key, value in pairs(translations) do
		apply_translation(key, value)
	end
end

return {
	shared = {
		Merge = merge,
		LoadPO = load_po,
	},
}
