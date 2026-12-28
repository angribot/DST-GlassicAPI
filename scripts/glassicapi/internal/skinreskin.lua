local runtime = require("glassicapi/internal/runtime")
local spawn = require("glassicapi/internal/skinspawn")

local function Blocked(target, player)
	return target.reskin_tool_cannot_target_this or (target._playerlink and target._playerlink ~= player)
end

local function Accepts(target, player, name)
	if Blocked(target, player) then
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

local context = {}

local function InstallOwnership(skins)
	-- GetNextSkin uses the same inventory query for cached and new choices.
	-- Restrict that query only while vanilla is choosing for this tool.
	local check = InventoryProxy.CheckClientOwnership
	InventoryProxy.CheckClientOwnership = function(...)
		local _, userid, name = ...
		local cast = context.cast
		if cast and cast.player.userid == userid and skins.IsManaged(name) then
			return skins.CanPlayerApply(name, cast.base, cast.player)
		end
		return check(...)
	end
end

-- The 4.99 entry point also protects mod characters without any declared
-- skins. Register one PostInit there, independent of inventory installation.
local function RegisterTool(skins)
	local next_skin
	local function Cast(fn, tool, target, preview, ...)
		local cast = context.cast
		local cache, prefab = tool._cached_reskinname, cast.base
		local cached = cache[prefab]
		if target.skinname and target.skinname ~= cached and skins.IsManaged(cached) then
			if not skins.CanPlayerApply(cached, prefab, cast.player) or not Accepts(target, cast.player, cached) then
				-- Restart the vanilla search without the previous holder's
				-- choice. Skip the default so a failed search can't strip a skin.
				local replacement = runtime.WithValue(cache, prefab, nil, next_skin, cast.player.userid, target, tool, true)
				if not replacement then
					return false
				end
				if preview then
					return runtime.WithValue(cache, prefab, replacement, fn, ...)
				end
				cache[prefab] = replacement
			end
		end
		return fn(...)
	end

	local function CallWithReskinContext(fn, tool, player, target, preview, ...)
		if not target then
			return fn(...)
		end
		local redirect = target.reskin_tool_target_redirect
		if redirect and redirect:IsValid() then
			target = redirect
		end
		local prefab = target.prefab
		local mod_character = table.contains(MODCHARACTERLIST, prefab)
		local managed = skins.HasSkins(prefab) and not Blocked(target, player)
		local beard = managed and target.components.beard
		if managed and mod_character and (not beard or not beard.is_skinnable or player ~= target) then
			return false
		end
		if preview and mod_character and not table.contains(DST_CHARACTERLIST, prefab) then
			-- Vanilla's beard and owner checks only recognize DST characters.
			return runtime.WithValue(DST_CHARACTERLIST, #DST_CHARACTERLIST + 1, prefab, fn, ...)
		end
		if not managed or (beard and beard.is_skinnable) then
			return fn(...)
		end
		return runtime.WithValue(context, "cast", { player = player, base = prefab }, Cast, fn, tool, target, preview, ...)
	end

	local function PostInit(inst)
		if TheWorld.ismastersim then
			local caster = inst.components.spellcaster
			if not next_skin then
				local upvalue = require("glassicapi/upvalue")
				next_skin = upvalue.GetUpvalue(caster.can_cast_fn, "GetNextSkin") or upvalue.GetUpvalue(caster.spell, "GetNextSkin")
			end
			local can_cast, spell = caster.can_cast_fn, caster.spell
			caster:SetCanCastFn(function(...)
				local player, target = ...
				return CallWithReskinContext(can_cast, inst, player, target, true, ...)
			end)
			caster:SetSpellFn(function(...)
				local tool, target, _, player = ...
				return CallWithReskinContext(spell, tool, player, target or player, false, ...)
			end)
		end
	end
	runtime.Env().AddPrefabPostInit("reskin_tool", PostInit)
end

local function Install(skins)
	InstallOwnership(skins)
	local function Finish(target, name, force, ...)
		spawn.InitItem(target, name, nil, force)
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
		if not target or not skins.ItemDefinition(name) or not skins.MatchesBase(name, target.prefab) then
			return
		end
		-- Hull:LoadPostPass restores an existing plank with its stored id.
		-- ReskinWorldMigrator mirrors an already applied theme. The remote
		-- shard receives the source session, not the player or character.
		local mirror = session ~= nil and userid == nil and target.components.worldmigrator
		if not mirror and (id == nil or userid ~= nil or session ~= nil) then
			local player = spawn.Player(userid)
			if not skins.CanApply(name, target.prefab, userid, player and player.prefab) or not Accepts(target, player, name) then
				return
			end
		end
		return Finish(target, name, old == name, reskin(...))
	end
end

return { RegisterTool = RegisterTool, Install = Install }
