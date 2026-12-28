local function Accepts(target, player, name)
	if target.reskin_tool_cannot_target_this or (target._playerlink and target._playerlink ~= player) then
		return false
	end
	if target.ReskinToolFilterFn then
		local include, exclude = target:ReskinToolFilterFn()
		if (include and not StringContainsAnyInArray(name, include)) or (exclude and StringContainsAnyInArray(name, exclude)) then
			return false
		end
	end
	return true
end

local function InstallTool(skins)
	-- GetNextSkin uses the same inventory query for cached and new choices.
	-- Restrict that query only while vanilla is choosing for this tool.
	local doer, base
	local check = InventoryProxy.CheckClientOwnership
	InventoryProxy.CheckClientOwnership = function(...)
		local _, userid, name = ...
		if doer and doer.userid == userid and skins.IsManaged(name) then
			return skins.CanApply(name, base, userid, doer.prefab)
		end
		return check(...)
	end

	local function Restore(player, prefab, ok, ...)
		doer, base = player, prefab
		if not ok then
			error((...), 0)
		end
		return ...
	end

	local function Choose(fn, tool, player, target, ...)
		if not target then
			return fn(...)
		end
		local redirect = target.reskin_tool_target_redirect
		if redirect and redirect:IsValid() then
			target = redirect
		end
		local prefab = target.prefab
		if not skins.HasSkins(prefab) then
			return fn(...)
		end
		local beard = target.components.beard
		if table.contains(MODCHARACTERLIST, prefab) and (not beard or not beard.is_skinnable or player ~= target) then
			return false
		end
		if beard and beard.is_skinnable then
			return fn(...)
		end
		-- A stale cache on a different, already skinned item would otherwise
		-- fall through to the vanilla "remove skin" choice.
		local cached = tool._cached_reskinname[prefab]
		if target.skinname and target.skinname ~= cached and skins.IsManaged(cached) then
			if not skins.CanApply(cached, prefab, player.userid, player.prefab) or not Accepts(target, player, cached) then
				return false
			end
		end
		local previous, oldbase = doer, base
		doer, base = player, prefab
		return Restore(previous, oldbase, pcall(fn, ...))
	end

	local function PostInit(inst, legacy_cast)
		if TheWorld.ismastersim then
			local caster = inst.components.spellcaster
			local can_cast, spell = legacy_cast or caster.can_cast_fn, caster.spell
			caster:SetCanCastFn(function(...)
				local player, target = ...
				return Choose(can_cast, inst, player, target, ...)
			end)
			caster:SetSpellFn(function(...)
				local tool, target, _, player = ...
				return Choose(spell, tool, player, target or player, ...)
			end)
		end
	end
	-- In 4.99 the library already has a tool PostInit for old mod characters.
	if skins.legacy.tool then
		skins.legacy.tool(PostInit)
	else
		require("glassicapi/internal/runtime").Env().AddPrefabPostInit("reskin_tool", PostInit)
	end
end

return function(skins)
	InstallTool(skins)
	local function Finish(target, name, force, ...)
		skins.InitItem(target, name, nil, force)
		return ...
	end

	local reskin = Sim.ReskinEntity
	Sim.ReskinEntity = function(...)
		local _, guid, old, name, id, userid, session = ...
		if not skins.IsManaged(name) then
			return reskin(...)
		end

		-- A failed native reskin may already have cleared the old skin. Check
		-- before calling, including when the tool runs its delayed task.
		local target = Ents[guid]
		local skin = skins.Definition(name)
		if not target or skin.type ~= "item" or skin.base_prefab ~= target.prefab then
			return
		end
		-- Hull:LoadPostPass restores an existing plank with its stored id.
		-- A shard reskin instead includes the originating session.
		if id == nil or userid ~= nil or session ~= nil then
			local player = skins.Player(userid)
			if not skins.CanApply(name, target.prefab, userid, player and player.prefab) or not Accepts(target, player, name) then
				return
			end
		end
		return Finish(target, name, old == name, reskin(...))
	end
end
