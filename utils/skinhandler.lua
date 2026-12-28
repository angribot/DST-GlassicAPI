-- Injected 4.x interface only. Prefab declarations, lookups and hooks belong
-- to the same registry as require("glassicapi").Skins. Only the old API can
-- mutate its own policies or grant inventory items without a base prefab.
local skins = require("glassicapi/internal/skins")
local runtime = require("glassicapi/internal/runtime")
local legacy = skins.legacy
local entries = legacy.declarations
local affinity = require("skin_affinity_info")
local official = {}
local pending = {}
local pairs, ipairs, type = GLOBAL.pairs, GLOBAL.ipairs, GLOBAL.type

for _, list in pairs(GLOBAL.PREFAB_SKINS) do
	for _, name in pairs(list) do
		official[name] = true
	end
end

-- Vanilla builds its recipes before LoadMods. An old grant may still
-- unlock a mod product, but must not satisfy a vanilla entitlement.
for _, recipe in pairs(GLOBAL.AllRecipes) do
	if recipe.unlocks_from_skin then
		legacy.protected[recipe.product] = true
	end
end

local function can_use(name, character)
	local entry = entries[name]
	local characters = entry and entry.characters or pending[name]
	if characters then
		character = type(character) == "table" and character.prefab or character
		if character then
			return characters[character] == true
		end
	end
	return true
end

local function get_mod_skins()
	local result = {}
	for name, entry in pairs(entries) do
		if not entry.removed then
			result[name] = entry.test or (entry.owned and legacy.Validate) or true
		end
	end
	return result
end

local function set_exclusive(name, characters)
	local entry = entries[name]
	if entry and not entry.legacy then
		return
	end
	local allowed
	if type(characters) == "string" then
		allowed = { [characters] = true }
	elseif characters then
		allowed = {}
		for _, character in ipairs(characters) do
			allowed[character] = true
		end
	end
	if entry then
		entry.characters = allowed
	else
		pending[name] = allowed
	end
end

local function remove(name)
	local entry = entries[name]
	if entry and entry.legacy then
		-- Keep the indexed slot, just as 4.x kept PREFAB_SKINS intact.
		entry.removed = true
		entry.test = nil
		entry.characters = nil
	end
	pending[name] = nil
end

local function check(modname, name)
	if not runtime.IsName(name) then
		GLOBAL.error(modname .. ": expected a non-empty skin name")
	end
	local entry = entries[name]
	if entry and not entry.legacy then
		GLOBAL.error(name .. " already registered by " .. entry.modname .. "; requested by " .. modname)
	end
end

local function add(mod_env, name, test)
	if not official[name] then
		check(mod_env.modname, name)
		local entry = legacy.Grant(mod_env.modname, name, test)
		if pending[name] then
			entry.characters = pending[name]
			pending[name] = nil
		end
	end
end

local function skin_name(value)
	return type(value) == "table" and value.name or value
end

local function add_group(mod_env, data)
	local modname = mod_env.modname
	-- A conflict in a later group must not mutate earlier grants or indices.
	for base, list in pairs(data) do
		if not runtime.IsName(base) or not runtime.IsArray(list) or entries[base] then
			GLOBAL.error(modname .. ": invalid skin group for " .. GLOBAL.tostring(base))
		end
		for _, value in ipairs(list) do
			local name = skin_name(value)
			check(modname, name)
			if data[name] or skins.HasSkins(name) then
				GLOBAL.error(modname .. ": skin name also used as a base: " .. name)
			end
		end
	end
	for base, list in pairs(data) do
		local batch, seen = {}, {}
		local character = table.contains(GLOBAL.GetActiveCharacterList(), base)
		for _, value in ipairs(list) do
			local name = skin_name(value)
			if not official[name] then
				local record = type(value) == "table" and value or nil
				legacy.Grant(modname, name, record and record.test_fn, base)
				pending[name] = nil
				set_exclusive(name, record and record.exclusive_char)
				if not seen[name] and not (GLOBAL.PREFAB_SKINS[base] and table.contains(GLOBAL.PREFAB_SKINS[base], name)) then
					batch[#batch + 1] = name
					seen[name] = true
				end
				if character and name ~= base .. "_none" then
					affinity[base] = affinity[base] or {}
					if not table.contains(affinity[base], name) then
						table.insert(affinity[base], name)
					end
				end
			end
		end
		legacy.IndexGroup(base, batch, modname)
	end
end

function BindSkinHandler(mod_env, bind)
	return {
		GetModSkins = get_mod_skins,
		AddModSkin = bind(mod_env, add),
		RemoveModSkin = remove,
		IsModSkin = legacy.Validate,
		IsValidModSkin = legacy.Validate,
		ValidateModSkin = legacy.Validate,
		GetPlayerFromID = legacy.Player,
		SetCharacterExclusiveSkin = set_exclusive,
		DoesCharacterHaveSkin = can_use,
		DoesCharacterHasSkin = can_use,
		AddModSkins = bind(mod_env, add_group),
		SetRarity = bind(mod_env, skins.bound.SetRarity),
	}
end
