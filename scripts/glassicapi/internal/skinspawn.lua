local spawn_player
local restoring
local skinned = setmetatable({}, { __mode = "kv" })

local function Player(userid)
	if spawn_player and spawn_player.userid == userid then
		return spawn_player
	end
	if userid and userid ~= "" then
		for _, player in ipairs(AllPlayers) do
			if player.userid == userid then
				return player
			end
		end
	end
end

local function RestoreContext(player, saved, ok, ...)
	spawn_player, restoring = player, saved
	if not ok then
		error((...), 0)
	end
	return ...
end

-- Player creation can precede a reliable userid -> player lookup. Scope that
-- identity (or an old save lacking a skin_id) to the synchronous vanilla call.
local function InContext(player, saved, fn, ...)
	local previous_player, previous_save = spawn_player, restoring
	spawn_player, restoring = player, saved
	local args, count = { ... }, select("#", ...)
	return RestoreContext(
		previous_player,
		previous_save,
		xpcall(function()
			return fn(unpack(args, 1, count))
		end, debug.traceback)
	)
end

local function WithSpawnPlayer(player, fn, ...)
	return InContext(player, nil, fn, ...)
end

-- Keep the existing per-session item identity for saves and split stacks.
local function SkinID(name)
	local id = 0x1505
	local key = name .. TheWorld.meta.session_identifier
	for i = 1, #key do
		id = (id * 0x21) % 0x80000000 + key:byte(i)
	end
	return id
end

local function InitItem(inst, name, custom, force)
	-- With an id, the engine may have already initialized the appearance.
	local changed = inst.skinname ~= name
	if changed then
		inst.skinname = name
		inst.skin_build_name = nil
	end
	if changed or not inst.skin_id then
		inst.skin_id = SkinID(name)
	end
	if inst.AnimState then
		skinned[inst.AnimState] = inst
	end
	if changed or force then
		local init = Prefabs[name].init_fn
		if init then
			init(inst, custom)
		end
	end
end

local function FinishSpawn(name, custom, inst, ...)
	if inst then
		InitItem(inst, name, custom)
	end
	return inst, ...
end

local function BuildOrFallback(inst, build, ...)
	if build == "" then
		build = inst:GetSkinBuild() or ""
	end
	return build, ...
end

local function Install(skins, allowed)
	local get_build = AnimState.GetSkinBuild
	AnimState.GetSkinBuild = function(state, ...)
		local inst = skinned[state]
		if inst and skins.IsManaged(inst.skinname) then
			return BuildOrFallback(inst, get_build(state, ...))
		end
		return get_build(state, ...)
	end

	local restore = SpawnSaveRecord
	SpawnSaveRecord = function(saved, ...)
		if not saved.skin_id and skins.IsManaged(saved.skinname) then
			return InContext(nil, saved, restore, saved, ...)
		end
		return restore(saved, ...)
	end

	local spawn = SpawnPrefab
	SpawnPrefab = function(prefab, ...)
		local name, id, creator, custom = ...
		if not skins.IsManaged(name) then
			return spawn(prefab, ...)
		end

		local definition = skins.Definition(name)
		local base = prefab:match("[^/]*$")
		-- Existing items (including migrated items and stack splits) carry
		-- their stored id, not a requesting user. Never revoke them on load.
		local saved = id ~= nil and (creator == nil or type(creator) == "table")
		if restoring and restoring.prefab == prefab and restoring.skinname == name and creator == nil then
			saved = true
			restoring = nil
		end
		local player
		if not saved then
			player = Player(creator)
			local controller = player and player.components.playercontroller
			local recipe = controller and controller.placer_recipe
			if recipe and recipe.placer == base then
				base = recipe.product
			end
		end
		if definition.type ~= "item" or definition.base_prefab ~= base or not (saved or allowed(name, creator, player and player.prefab)) then
			return spawn(prefab, nil, nil, creator)
		end
		return FinishSpawn(name, custom, spawn(prefab, ...))
	end
end

return {
	Install = Install,
	Player = Player,
	WithSpawnPlayer = WithSpawnPlayer,
	InitItem = InitItem,
}
