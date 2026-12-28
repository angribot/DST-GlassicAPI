local runtime = require("glassicapi/internal/runtime")
local presentation = require("glassicapi/internal/skinpresentation")
local spawn = require("glassicapi/internal/skinspawn")
local skins = {}
local declarations = {}
local groups = {}
local ordered = {}
-- 4.99: the injected adapter uses the same declarations. A legacy entry's
-- test is true, a (skin, userid) predicate, or false after RemoveModSkin.
local legacy = { declarations = declarations }
skins.legacy = legacy

local function IsManaged(name)
	local entry = declarations[name]
	return entry ~= nil and entry.base ~= nil and entry.test ~= false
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

-- Resource registration can replace either prefab without reloading this
-- module. Use the live definitions, including characters registered after us.
local function Definition(name, report)
	if not IsManaged(name) then
		return nil
	end
	local entry = declarations[name]
	local base = entry.base
	local skin = Prefabs[name]
	local reason
	if not Prefabs[base] then
		reason = "missing base prefab"
	elseif not skin then
		reason = "missing skin prefab"
	elseif not skin.is_skin then
		reason = "expected is_skin"
	elseif skin.base_prefab ~= base then
		reason = "wrong base_prefab: " .. tostring(skin.base_prefab)
	elseif table.contains(DST_CHARACTERLIST, base) or table.contains(MODCHARACTERLIST, base) then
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

function legacy.Test(entry, name, userid)
	if type(entry.test) == "function" then
		return runtime.Callback(entry.modname, name, entry.test, name, userid)
	end
	return entry.test
end

local function Owned(name, userid)
	local entry = declarations[name]
	if entry and entry.test ~= nil then
		return not not legacy.Test(entry, name, userid)
	end
	return entry ~= nil and (entry.owned == nil or runtime.Callback(entry.modname, name, entry.owned, userid) == true)
end

local function Allowed(name, userid, character)
	local event = SKINS_EVENTLOCK[name]
	if declarations[name].test then
		return legacy.CanUse(name, character) and not not legacy.Validate(name, userid)
	end
	local characters = declarations[name].characters
	return not PREFAB_SKINS_SHOULD_NOT_SELECT[name] and (not event or IsSpecialEventActive(event)) and (not characters or characters[character] == true) and Owned(name, userid)
end

local function CanApply(name, base, userid, character)
	return Definition(name) ~= nil and Base(name) == base and Allowed(name, userid, character)
end

local function InInventory(name, userid)
	if declarations[name].test ~= nil then
		return legacy.Validate(name, userid)
	end
	return Owned(name, userid)
end

local function AddOwned(items, ...)
	local userid = TheNet:GetUserID()
	for _, name in ipairs(ordered) do
		if InInventory(name, userid) then
			items[#items + 1] = { item_type = name, modified_time = 0, item_id = "1" }
		end
	end
	return items, ...
end

local function InstallInventory()
	local full = InventoryProxy.GetFullInventory
	InventoryProxy.GetFullInventory = function(...)
		return AddOwned(full(...))
	end

	local check = InventoryProxy.CheckOwnership
	InventoryProxy.CheckOwnership = function(...)
		local name = select(2, ...)
		local entry = declarations[name]
		if entry and entry.test ~= nil then
			if legacy.Validate(name) then
				return true
			end
		elseif entry then
			return Owned(name, TheNet:GetUserID())
		end
		return check(...)
	end

	local client = InventoryProxy.CheckClientOwnership
	InventoryProxy.CheckClientOwnership = function(...)
		local _, userid, name = ...
		local entry = declarations[name]
		if entry and entry.test ~= nil then
			if legacy.Validate(name, userid) then
				return true
			end
		elseif entry then
			return Owned(name, userid)
		end
		return client(...)
	end

	local latest = InventoryProxy.CheckOwnershipGetLatest
	InventoryProxy.CheckOwnershipGetLatest = function(...)
		local name = select(2, ...)
		-- Vanilla recipe selectors build their candidate list through this call.
		local entry = declarations[name]
		if IsManaged(name) and not Definition(name) then
			return false, 0
		elseif entry and entry.test ~= nil then
			if legacy.Validate(name, TheNet:GetUserID()) then
				return true, -2333
			end
		elseif entry then
			return Owned(name, TheNet:GetUserID()), 0
		end
		return latest(...)
	end
end

-- AddModSkin can register clothing without a prefab or dependency index.
function legacy.AddLoose(mod_env, name, test)
	if #ordered == 0 then
		InstallInventory()
	end
	ordered[#ordered + 1] = name
	declarations[name] = { modname = mod_env.modname, test = test }
end

local function ValidateAll()
	for _, name in ipairs(ordered) do
		Definition(name, true)
	end
end

local function InstallSpawn()
	spawn.Install(skins, Allowed)
end

local function Install()
	if #ordered == 0 then
		InstallInventory()
	end
	require("glassicapi/internal/skinplayers")(skins)
	runtime.Env().AddSimPostInit(ValidateAll)
	InstallSpawn()
	require("glassicapi/internal/skincrafting")(skins)
end

local function Register(mod_env, base, entries, source)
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
		elseif declarations[name] and (source ~= legacy or declarations[name].base or declarations[name].modname ~= modname) then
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
	for _, name in ipairs(names) do
		-- An old AddModSkin grant can acquire a base via AddModSkins.
		if not declarations[name] then
			ordered[#ordered + 1] = name
		end
		declarations[name] = pending[name]
	end
	IndexGroup(base, names)
end

skins.IsManaged = IsManaged
skins.Base = Base
skins.Definition = Definition
skins.Owned = Owned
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
	Owned = Owned,
	CanApply = CanApply,
	BasicInitFn = presentation.BasicInitFn,
	SetFloatData = presentation.SetFloatData,
	UpdateFloaterAnim = presentation.UpdateFloaterAnim,
}
skins.bound = {
	Register = Register,
	SetOnequipSkinItem = presentation.SetOnequipSkinItem,
	SetRarity = presentation.SetRarity,
}
return skins
