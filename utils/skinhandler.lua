-- Injected 4.x interface only. Prefab declarations, lookups and hooks belong
-- to the same registry as require("glassicapi").Skins. Only the old API can
-- mutate its own policies or grant inventory items without a base prefab.
local skins = require("glassicapi/internal/skins")
local spawn = require("glassicapi/internal/skinspawn")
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

local function player_from_id(id)
	if type(id) == "table" then
		return id.prefab and id or nil
	end
	return spawn.Player(id)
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

local function validate(name, userid)
	local entry = entries[name]
	if not entry or entry.test == false then
		return nil
	end
	if entry.characters and userid and not can_use(name, player_from_id(userid)) then
		return false
	end
	if entry.test ~= nil then
		return legacy.Test(entry, name, userid)
	end
	return skins.Owned(name, userid)
end
legacy.Validate = validate
legacy.CanUse = can_use

local function get_mod_skins()
	local result = {}
	for name, entry in pairs(entries) do
		if entry.test ~= false then
			result[name] = entry.test or (entry.owned and validate) or true
		end
	end
	return result
end

local function set_exclusive(name, characters)
	local entry = entries[name]
	if entry and entry.test == nil then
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
	if entry and entry.test ~= nil then
		-- Keep the indexed slot, just as 4.x kept PREFAB_SKINS intact.
		entry.test = false
		entry.characters = nil
	end
	pending[name] = nil
end

local function add(mod_env, name, test)
	if official[name] then
		return
	end
	local entry = entries[name]
	if not entry then
		legacy.AddLoose(mod_env, name, test or true)
		entries[name].characters = pending[name]
		pending[name] = nil
	elseif entry.test ~= nil then
		entry.test = test or true
	else
		GLOBAL.error(name .. " already registered by " .. entry.modname .. "; requested by " .. mod_env.modname)
	end
end

local function add_group(mod_env, data)
	for base, list in pairs(data) do
		local batch, seen = {}, {}
		for _, value in ipairs(list) do
			local name = type(value) == "table" and value.name or value
			local entry = entries[name]
			if not seen[name] and not official[name] and not (entry and entry.test ~= nil and entry.base == base) then
				batch[#batch + 1] = { name = name }
				seen[name] = true
			end
		end
		if #batch > 0 then
			skins.bound.Register(mod_env, base, batch, legacy)
		end
		local character = table.contains(GLOBAL.GetActiveCharacterList(), base)
		for _, value in ipairs(list) do
			local record = type(value) == "table" and value
			local name = record and record.name or value
			if not official[name] then
				entries[name].test = record and record.test_fn or true
				pending[name] = nil
				set_exclusive(name, record and record.exclusive_char)
				if character and name ~= base .. "_none" then
					affinity[base] = affinity[base] or {}
					if not table.contains(affinity[base], name) then
						table.insert(affinity[base], name)
					end
				end
			end
		end
	end
end

function BindSkinHandler(mod_env, bind)
	return {
		GetModSkins = get_mod_skins,
		AddModSkin = bind(mod_env, add),
		RemoveModSkin = remove,
		IsModSkin = validate,
		IsValidModSkin = validate,
		ValidateModSkin = validate,
		GetPlayerFromID = player_from_id,
		SetCharacterExclusiveSkin = set_exclusive,
		DoesCharacterHaveSkin = can_use,
		DoesCharacterHasSkin = can_use,
		AddModSkins = bind(mod_env, add_group),
		SetRarity = bind(mod_env, skins.bound.SetRarity),
	}
end
