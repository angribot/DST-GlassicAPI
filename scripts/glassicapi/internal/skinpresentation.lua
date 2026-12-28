local runtime = require("glassicapi/internal/runtime")

local function SetFloatData(inst, swap_data)
	local floater = inst.components.floater
	if floater and swap_data then
		floater:SetSwapData(swap_data)
	end
end

local function UpdateFloaterAnim(inst)
	local floater = inst.components.floater
	if floater and floater:IsFloating() and not (floater.wateranim or floater.landanim) then
		floater:SwitchToDefaultAnim(true)
		floater:SwitchToFloatAnim()
	end
end

-- For ordinary items and placement previews. Special inventory images or
-- fallback builds still belong in the prefab's own init_fn.
local function BasicInitFn(inst)
	if not inst.components.placer and not TheWorld.ismastersim then
		return
	end
	inst.AnimState:SetSkin(inst:GetSkinBuild(), inst.AnimState:GetBuild())
	if inst.components.inventoryitem then
		local name = inst:GetSkinName()
		if inst.components.container and inst.components.container:IsOpen() then
			name = name .. "_open"
		end
		inst.components.inventoryitem:ChangeImageName(name)
	end
	UpdateFloaterAnim(inst)
end

-- The event runs outside the game's PostInit error wrapper. Keep the original
-- stack and registration identity even when another mod replaces onequipfn.
local function SetOnequipSkinItem(mod_env, name, data)
	local modname = mod_env.modname
	local symbol, override, default_build = unpack(data)
	local function Apply(inst, event)
		local owner = event and event.owner
		local build = inst:GetSkinBuild()
		if owner and build then
			owner:PushEvent("equipskinneditem", inst:GetSkinName())
			owner.AnimState:OverrideItemSkinSymbol(symbol, build, override, inst.GUID, default_build)
		end
	end
	local function OnEquipped(inst, event)
		return runtime.Callback(modname, name, Apply, inst, event)
	end
	mod_env.AddPrefabPostInit(name, function(inst)
		if TheWorld.ismastersim and inst.components.equippable then
			inst:ListenForEvent("equipped", OnEquipped)
		end
	end)
end

local frames
local function SetRarity(mod_env, rarity, order, color, symbol, build)
	if not runtime.IsName(rarity) then
		error(mod_env.modname .. ": Skins.SetRarity requires a non-empty rarity name")
	end
	RARITY_ORDER[rarity] = order
	SKIN_RARITY_COLORS[rarity] = color
	if TheNet:IsDedicated() then
		return
	end
	if not symbol and not build then
		if frames then
			frames[rarity] = nil
		end
		return
	end
	if not frames then
		local Frame = require("widgets/redux/accountitemframe")
		local set_rarity = Frame._SetRarity
		frames = {}
		function Frame:_SetRarity(key, ...)
			local frame = frames[key]
			if not frame then
				return set_rarity(self, key, ...)
			end
			self:GetAnimState():OverrideSymbol("SWAP_frameBG", frame.build, frame.symbol)
		end
	end
	frames[rarity] = { build = build or "frame_BG", symbol = symbol or rarity }
end

return {
	SetFloatData = SetFloatData,
	UpdateFloaterAnim = UpdateFloaterAnim,
	BasicInitFn = BasicInitFn,
	SetOnequipSkinItem = SetOnequipSkinItem,
	SetRarity = SetRarity,
}
