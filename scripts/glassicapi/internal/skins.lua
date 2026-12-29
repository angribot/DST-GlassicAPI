local runtime = require("glassicapi/internal/runtime")
local presentation = require("glassicapi/internal/skinpresentation")
local spawn = require("glassicapi/internal/skinspawn")
local skins = {}
local declarations = {}
local groups = {}
local ordered = {}
local standard = {}
standard.__index = standard

function skins.DefaultBase(character)
	return character .. "_none"
end

local function CharacterSet(characters, invalid, name)
	local allowed = {}
	for _, character in ipairs(characters) do
		if invalid and not runtime.IsName(character) then
			invalid(name .. ": expected a character name")
		end
		allowed[character] = true
	end
	return allowed
end

local function ActiveEntry(name)
	local entry = declarations[name]
	if entry and not entry.removed then
		return entry
	end
end

function standard:Base()
	return self.base
end

function standard:MatchesBase(base)
	-- CanApply returns nil for an unrelated base without alternate grants.
	return self.base == base or nil
end

function standard:AcceptItemType(skin)
	return skin.type == "item"
end

local function Base(name)
	local entry = declarations[name]
	return entry and entry:Base(name)
end

local function IsManaged(name)
	local entry = ActiveEntry(name)
	return entry ~= nil and entry:Base(name) ~= nil
end

local function MatchesBase(name, base)
	local entry = declarations[name]
	return entry ~= nil and entry:MatchesBase(base, name)
end

function skins.CosmeticOnly(name)
	local entry = ActiveEntry(name)
	return entry ~= nil and entry:CosmeticOnly(name)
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

local function IndexGroup(base, names, modname)
	local list = PREFAB_SKINS[base] or {}
	local ids = PREFAB_SKINS_IDS[base] or {}
	local batches = groups[base] or { modname = modname, sortable = {} }
	groups[base] = batches
	PREFAB_SKINS[base] = list
	PREFAB_SKINS_IDS[base] = ids
	if #names == 0 then
		return
	end
	for _, name in ipairs(names) do
		batches.sortable[name] = true
	end
	batches[#batches + 1] = names
	table.sort(batches, GroupBefore)

	-- Only fill our own slots. Other mods can have appended between calls.
	local slot = 1
	for _, batch in ipairs(batches) do
		for _, name in ipairs(batch) do
			while list[slot] and not batches.sortable[list[slot]] do
				slot = slot + 1
			end
			list[slot] = name
			ids[name] = slot
			slot = slot + 1
		end
	end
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
	local base = Base(name)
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
		if PREFAB_SKINS_IDS[base] and PREFAB_SKINS_IDS[base][name] then
			AddAffinity(entry, base, name)
		end
		if skin.type ~= "base" then
			reason = "expected type 'base'"
		elseif type(skin.skins) ~= "table" or not runtime.IsName(skin.skins.normal_skin) then
			reason = "expected non-empty skins.normal_skin"
		end
	elseif not entry:AcceptItemType(skin, name, base) then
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

function skins.ItemDefinition(name)
	local skin = Definition(name)
	if skin and (skin.type == "item" or not IsCharacter(skin.base_prefab)) then
		return skin
	end
end

function standard.CosmeticOnly()
	return true
end

function standard:Test(name, userid)
	return self.owned == nil or runtime.Callback(self.modname, name, self.owned, userid) == true
end

function standard:Allowed(name, userid, character)
	return (not self.characters or self.characters[character] == true) and self:Test(name, userid)
end

function standard:Inventory(name, userid)
	return self:Test(name, userid), 0
end

local function Allowed(name, userid, character)
	local entry = declarations[name]
	local event = SKINS_EVENTLOCK[name]
	return not PREFAB_SKINS_SHOULD_NOT_SELECT[name] and (not event or IsSpecialEventActive(event)) and entry:Allowed(name, userid, character)
end

local function CanApply(name, base, userid, character)
	return Definition(name) ~= nil and MatchesBase(name, base) and Allowed(name, userid, character)
end

function skins.CrossEnabled()
	return TUNING.ALLOW_CROSS_CHARACTER_BASE_SKINS == true and not IsInFrontEnd()
end

function skins.DefinedBase(name, character)
	local skin = Definition(name)
	return skin and IsCharacter(skin.base_prefab) and (skin.base_prefab == character or (skins.CrossEnabled() and IsCharacter(character)))
end

function skins.CanWear(name, character, userid)
	if not skins.CrossEnabled() then
		return CanApply(name, character, userid, character)
	end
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
	require("glassicapi/internal/skininventory").Install(ordered, skins)
	if IsInFrontEnd() then
		return require("glassicapi/internal/skinselection")(skins, CanPreview)
	end
	local players = require("glassicapi/internal/skinplayers")
	players.Install(skins)
	require("glassicapi/internal/skinreskin").Install(skins)
	if not TheNet:IsDedicated() then
		require("glassicapi/internal/skinselection")(skins, skins.CanWear, players.StartingItems)
	end
	runtime.Env().AddSimPostInit(ValidateAll)
	spawn.Install(skins, Allowed)
	require("glassicapi/internal/skincrafting")(skins)
end

local function Record(name, entry)
	if #ordered == 0 then
		Install()
	end
	declarations[name] = entry
	ordered[#ordered + 1] = name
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
			Conflict(name, groups[name].modname)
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
			characters = CharacterSet(entry.characters, Invalid, name)
		end
		names[i] = name
		pending[name] = setmetatable({ base = base, modname = modname, owned = entry.owned, characters = characters }, standard)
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

	local character = IsCharacter(base)
	for _, name in ipairs(names) do
		Record(name, pending[name])
		if character then
			AddAffinity(pending[name], base, name)
		end
	end
	IndexGroup(base, names, modname)
end

-- The 4.99 adapter supplies its own policy, not a second registry or hooks.
skins.declarations = declarations
skins.CharacterSet = CharacterSet
skins.ActiveEntry = ActiveEntry
skins.AddAffinity = AddAffinity
skins.Record = Record
skins.IndexGroup = IndexGroup
skins.IsCharacter = IsCharacter
skins.IsManaged = IsManaged
skins.Base = Base
skins.MatchesBase = MatchesBase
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
