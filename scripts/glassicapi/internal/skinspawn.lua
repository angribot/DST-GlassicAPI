local runtime = require("glassicapi/internal/runtime")
local context = {}
local skinned = setmetatable({}, { __mode = "kv" })

local function Player(userid)
	if context.player and context.player.userid == userid then
		return context.player
	end
	if userid and userid ~= "" then
		return LookupPlayerInstByUserID(userid)
	end
end

-- Player creation can precede a reliable userid -> player lookup.
local function WithSpawnPlayer(player, fn, ...)
	return runtime.WithValue(context, "player", player, fn, ...)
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

-- Deploy previews have no recipe. Vanilla uses the held item's build as
-- the skin ID of the deployed product, which need not be the item's prefab.
local function DeployItem(controller, prefab, name)
	if not controller.deploy_mode or controller.placer or controller.inst ~= ThePlayer then
		return
	end
	local item = TheInput:ControllerAttached() and controller:GetCursorInventoryObject() or controller.inst.replica.inventory:GetActiveItem()
	local replica = item and item.replica.inventoryitem
	if replica and replica:GetDeployPlacerName() == prefab and item.AnimState:GetSkinBuild() == name then
		return item
	end
end

-- For previews only, PlayerController compares skinname to the item's
-- build each frame. Keep that cache key even when showing the default;
-- don't pass the rejected skin to the engine or run its init function.
local function DefaultPreview(name, inst, ...)
	if inst then
		inst.skinname = name
	end
	return inst, ...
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
		if (not saved.skin_id or saved.skin_id == 0) and skins.IsManaged(saved.skinname) then
			return runtime.WithValue(context, "restoring", saved, restore, saved, ...)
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
		local saved = id ~= nil and id ~= 0 and (creator == nil or type(creator) == "table")
		local restoring = context.restoring
		if restoring and restoring.prefab == prefab and restoring.skinname == name and creator == nil then
			saved = true
			context.restoring = nil
		end
		local player
		if not saved then
			player = Player(creator)
			local controller = player and player.components.playercontroller
			local recipe = controller and controller.placer_recipe
			if recipe and recipe.placer == base then
				base = recipe.product
			elseif controller and skins.Base(name) ~= base then
				local item = DeployItem(controller, base, name)
				if item then
					-- Deployment carries the kit's stored appearance across a
					-- trade. Only its actual linked build gets that exemption.
					local carried = item.skin_id ~= nil and (item.linked_skinname or item:GetSkinBuild()) == name
					if not definition or definition.type ~= "item" or not (carried or allowed(name, creator, player.prefab)) then
						return DefaultPreview(name, spawn(prefab, nil, nil, creator))
					end
					return FinishSpawn(name, custom, spawn(prefab, ...))
				end
			end
		end
		-- Vanilla also passes the stored appearance to a different prefab
		-- (upgrades and attached FX). A request with a user is never a transfer.
		if not definition or definition.type ~= "item" or not (saved or (definition.base_prefab == base and allowed(name, creator, player and player.prefab))) then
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
