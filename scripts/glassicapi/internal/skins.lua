local runtime = require("glassicapi/internal/runtime")
local presentation = require("glassicapi/internal/skinpresentation")
local spawn = require("glassicapi/internal/skinspawn")
local skins = {}
local declarations = {}
local groups = {}
local ordered = {}

function skins.DefaultBase(character)
	return character .. "_none"
end

local function IsManaged(name)
	return declarations[name] ~= nil
end

local function Base(name)
	local entry = declarations[name]
	return entry and entry.base
end

-- Keep network slots in byte order across locales and game builds.
-- Native stringidsorter is locale-independent but doesn't specify byte order.
local function GroupBefore(a, b)
	local x, y = a[1], b[1]
	for i = 1, math.min(#x, #y) do
		local left, right = x:byte(i), y:byte(i)
		if left ~= right then
			return left < right
		end
	end
	return #x < #y
end

local function IndexGroup(base, names)
	local list = PREFAB_SKINS[base] or {}
	local ids = PREFAB_SKINS_IDS[base] or {}
	local batches = groups[base] or {}
	groups[base] = batches
	PREFAB_SKINS[base] = list
	PREFAB_SKINS_IDS[base] = ids
	batches[#batches + 1] = names
	table.sort(batches, GroupBefore)

	-- Only fill our own slots. Other mods can have appended between calls.
	local slot = 1
	for _, batch in ipairs(batches) do
		for _, name in ipairs(batch) do
			while list[slot] and Base(list[slot]) ~= base do
				slot = slot + 1
			end
			list[slot] = name
			ids[name] = slot
			slot = slot + 1
		end
	end
end

local function BaseOwner(base)
	local first_batch = groups[base][1]
	return declarations[first_batch[1]].modname
end

local function IsCharacter(base)
	return table.contains(DST_CHARACTERLIST, base) or table.contains(MODCHARACTERLIST, base)
end

local function AddAffinity(entry, base, name)
	if entry.affinity == base then
		return
	end
	entry.affinity = base
	if name == skins.DefaultBase(base) then
		return
	end
	local affinity = require("skin_affinity_info")
	local list = affinity[base] or {}
	if not table.contains(list, name) then
		list[#list + 1] = name
	end
	affinity[base] = list
end

-- Resource registration can replace either prefab without reloading this
-- module. Use the live definitions, including characters registered after us.
local function Definition(name, report, preview)
	if not IsManaged(name) then
		return nil
	end
	local entry = declarations[name]
	local base = entry.base
	local character = IsCharacter(base)
	-- The Curio Cabinet loads character skins without their playable prefabs.
	if preview and not character then
		return nil
	end
	local skin = Prefabs[name]
	local reason
	if not preview and not Prefabs[base] then
		reason = "missing base prefab"
	elseif not skin then
		reason = "missing skin prefab"
	elseif not skin.is_skin then
		reason = "expected is_skin"
	elseif skin.base_prefab ~= base then
		reason = "wrong base_prefab: " .. tostring(skin.base_prefab)
	elseif character then
		-- AddModCharacter may run after declaration but before the wardrobe
		-- first asks for bases, even before SimPostInit.
		AddAffinity(entry, base, name)
		if skin.type ~= "base" then
			reason = "expected type 'base'"
		elseif type(skin.skins) ~= "table" or not runtime.IsName(skin.skins.normal_skin) then
			reason = "expected non-empty skins.normal_skin"
		end
	elseif skin.type ~= "item" then
		reason = "expected type 'item'"
	end
	-- Recheck on every use, but don't flood the log when the UI polls.
	-- Raising here would disable the library during its SimPostInit pass.
	if reason and (report or reason ~= entry.problem) then
		print(("Skin '%s' for '%s' declared by %s: %s"):format(name, base, entry.modname, reason))
	end
	entry.problem = reason
	if not reason then
		return skin
	end
end

local function Owned(name, userid)
	local entry = declarations[name]
	return entry ~= nil and (entry.owned == nil or runtime.Callback(entry.modname, name, entry.owned, userid) == true)
end

local function Allowed(name, userid, character)
	local event = SKINS_EVENTLOCK[name]
	local characters = declarations[name].characters
	return not PREFAB_SKINS_SHOULD_NOT_SELECT[name] and (not event or IsSpecialEventActive(event)) and (not characters or characters[character] == true) and Owned(name, userid)
end

local function CanApply(name, base, userid, character)
	return Definition(name) ~= nil and Base(name) == base and Allowed(name, userid, character)
end

function skins.CrossEnabled()
	return TUNING.ALLOW_CROSS_CHARACTER_BASE_SKINS == true and not IsInFrontEnd()
end

function skins.DefinedBase(name, character)
	local skin = Definition(name)
	return skin and IsCharacter(skin.base_prefab) and (skin.base_prefab == character or (skins.CrossEnabled() and IsCharacter(character)))
end

function skins.CanWear(name, character, userid)
	return skins.DefinedBase(name, character) and Allowed(name, userid, character)
end

local function CanPreview(name, character, userid)
	return Base(name) == character and Definition(name, false, true) ~= nil and Allowed(name, userid, character)
end

local function ValidateAll()
	for _, name in ipairs(ordered) do
		Definition(name, true)
	end
end

local function Install()
	local library = runtime.Env()
	library.modimport("main/glassicrarity")
	require("glassicapi/internal/skininventory").Install(ordered, skins)
	if IsInFrontEnd() then
		return require("glassicapi/internal/skinselection")(skins, CanPreview)
	end
	local players = require("glassicapi/internal/skinplayers")
	players.Install(skins)
	require("glassicapi/internal/skinreskin")(skins)
	if not TheNet:IsDedicated() then
		require("glassicapi/internal/skinselection")(skins, skins.CanWear, players.StartingItems)
	end
	library.AddSimPostInit(ValidateAll)
	spawn.Install(skins, Allowed)
	require("glassicapi/internal/skincrafting")(skins)
end

local function Register(mod_env, base, entries)
	local modname = mod_env.modname
	local function Invalid(reason)
		error(("Skins.Register by %s for %s: %s"):format(modname, tostring(base), reason))
	end

	local function Conflict(name, source)
		Invalid(("'%s' already used by %s"):format(name, source))
	end

	if not runtime.IsName(base) or not runtime.IsArray(entries) or #entries == 0 then
		Invalid("expected a base name and a non-empty array of skin entries")
	end
	if declarations[base] then
		Conflict(base, declarations[base].modname)
	end

	local pending, names = {}, {}
	for i, entry in ipairs(entries) do
		if type(entry) ~= "table" or not runtime.IsName(entry.name) then
			Invalid("expected a skin name at entry " .. i)
		end
		local name = entry.name
		if pending[name] or name == base then
			Conflict(name, modname)
		elseif declarations[name] then
			Conflict(name, declarations[name].modname)
		elseif groups[name] then
			Conflict(name, BaseOwner(name))
		elseif IsItemId(name) or PREFAB_SKINS[name] or PREFAB_SKINS_IDS[name] then
			Conflict(name, "vanilla or external item/prefab")
		end

		if entry.owned ~= nil and type(entry.owned) ~= "function" then
			Invalid(name .. ": owned must be a function")
		end
		local characters
		if entry.characters ~= nil then
			if not runtime.IsArray(entry.characters) then
				Invalid(name .. ": characters must be an array")
			end
			characters = {}
			for _, character in ipairs(entry.characters) do
				if not runtime.IsName(character) then
					Invalid(name .. ": expected a character name")
				end
				characters[character] = true
			end
		end
		names[i] = name
		pending[name] = { base = base, modname = modname, owned = entry.owned, characters = characters }
	end

	-- Prefabs is still being populated. External declarations can already be
	-- visible through either index, including on a different base.
	for prefab, list in pairs(PREFAB_SKINS) do
		for _, name in pairs(list) do
			if pending[name] then
				Conflict(name, "existing PREFAB_SKINS for " .. prefab)
			end
		end
	end
	for prefab, ids in pairs(PREFAB_SKINS_IDS) do
		for name in pairs(ids) do
			if pending[name] then
				Conflict(name, "existing PREFAB_SKINS_IDS for " .. prefab)
			end
		end
	end

	if next(groups) == nil then
		Install()
	end
	local character = IsCharacter(base)
	for _, name in ipairs(names) do
		ordered[#ordered + 1] = name
		declarations[name] = pending[name]
		if character then
			AddAffinity(pending[name], base, name)
		end
	end
	IndexGroup(base, names)
end

skins.IsCharacter = IsCharacter
skins.IsManaged = IsManaged
skins.Base = Base
skins.Owned = Owned
skins.Definition = Definition
skins.CanApply = CanApply
skins.CanPlayerApply = function(name, base, player)
	return CanApply(name, base, player and player.userid, player and player.prefab)
end
skins.HasSkins = function(base)
	return groups[base] ~= nil
end
skins.shared = {
	IsManaged = IsManaged,
	Base = Base,
	CanApply = CanApply,
	BasicInitFn = presentation.BasicInitFn,
	UpdateFloaterAnim = presentation.UpdateFloaterAnim,
}
skins.bound = {
	Register = Register,
	SetOnequipSkinItem = presentation.SetOnequipSkinItem,
	SetRarity = presentation.SetRarity,
}
return skins
