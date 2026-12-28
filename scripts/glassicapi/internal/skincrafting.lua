local runtime = require("glassicapi/internal/runtime")

-- Only change the named vanilla consumer's lookup. Never swap a global or a
-- prefab's indices, even briefly: nested inventory queries are still cosmetic.
local function Scope(fn, key, value)
	local env = getfenv(fn)
	setfenv(fn, setmetatable({ [key] = value }, { __index = env, __newindex = env }))
end

-- A station can also authorize prototyping without KnowsRecipe. A cosmetic
-- must not stand in for the missing gameplay unlock on that path either.
local function HasUnlock(inventory, player, product)
	for _, name in ipairs(PREFAB_SKINS[product]) do
		if (player and inventory:CheckClientOwnership(player.userid, name)) or (not player and inventory:CheckOwnership(name)) then
			return true
		end
	end
	return false
end

local function InstallBuild(class, skins, inventory)
	local function Authorize(player, recipe, requested)
		if recipe.manufactured then
			-- The station receives only the recipe, not an appearance.
			if skins.IsManaged(requested) then
				return true
			end
			return true, requested
		end
		local name = recipe.chooseskin or requested
		if not skins.IsManaged(name) then
			if not name and skins.HasSkins(recipe.product) and (recipe.unlocks_from_skin or PREFAB_SKINS_SHOULD_NOT_SELECT[recipe.product]) then
				return false
			end
			return true, requested
		end
		if skins.CanApply(name, recipe.product, player.userid, player.prefab) then
			return not recipe.unlocks_from_skin or HasUnlock(inventory, player, recipe.product), name
		end
		return not (recipe.chooseskin or recipe.unlocks_from_skin or PREFAB_SKINS_SHOULD_NOT_SELECT[recipe.product])
	end

	-- Both menu and placement requests reach MakeRecipe. A buffered action
	-- runs later: check again at DoBuild entry, before vanilla clears the
	-- building buffer, calls canbuild or consumes ingredients.
	local function Guard(fn, execute)
		return function(self, ...)
			local key, pt, rotation, requested = ...
			local recipe = key
			if execute then
				recipe = AllRecipes[key]
			end
			if not recipe then
				return fn(self, ...)
			end
			local ok, name = Authorize(self.inst, recipe, requested)
			if not ok then
				return false
			end
			if execute and skins.IsManaged(name) then
				return skins.WithSpawnPlayer(self.inst, fn, self, key, pt, rotation, name, select(5, ...))
			end
			if name ~= requested then
				return fn(self, key, pt, rotation, name, select(5, ...))
			end
			return fn(self, ...)
		end
	end
	class.MakeRecipe = Guard(class.MakeRecipe, false)
	class.DoBuild = Guard(class.DoBuild, true)
end

-- Use the component registration point instead of requiring Builder early:
-- loading its class during mod setup would freeze the tech bonus setters.
local function OnComponent(name, install)
	local installed = false
	runtime.Env().AddComponentPostInit(name, function(component)
		if not installed then
			install(getmetatable(component))
			installed = true
		end
	end)
end

-- A saved selection can outlive a recipe's old product. Neither remote
-- encoder checks for a missing reverse map before looking up the skin.
local empty = {}
local product_ids = setmetatable({}, {
	__index = function(_, product)
		return PREFAB_SKINS_IDS[product] or empty
	end,
})

-- Placement alone indexes by recipe name. Keep positive codes for vanilla;
-- on an alias, a negative code denotes the managed product slot. Resolve
-- both directions against the live indices, not registration-time numbers.
local function PlacementIndices(skins, encode)
	local indices = encode and product_ids or PREFAB_SKINS
	return setmetatable({}, {
		__index = function(views, name)
			local recipe = AllRecipes[name]
			local product = recipe.product
			if product == name or not skins.HasSkins(product) then
				return indices[name]
			end
			local view = setmetatable({}, {
				__index = function(_, key)
					if encode and skins.IsManaged(key) then
						if skins.Base(key) == product then
							return -indices[product][key]
						end
					elseif not encode and key < 0 then
						local skin = indices[product][-key]
						if skins.Base(skin) == product then
							return skin
						end
					elseif indices[name] then
						return indices[name][key]
					end
				end,
			})
			views[name] = view
			return view
		end,
	})
end

local function InstallPreview(class, skins)
	local start = class.StartBuildPlacementMode
	class.StartBuildPlacementMode = function(self, ...)
		local recipe, skin = ...
		local name = recipe.chooseskin or skin
		if skins.IsManaged(name) then
			local player = self.inst
			if skins.CanApply(name, recipe.product, player.userid, player.prefab) then
				return skins.WithSpawnPlayer(player, start, self, recipe, name, select(3, ...))
			end
			return start(self, recipe, nil, select(3, ...))
		end
		return start(self, ...)
	end
end

local function InstallMenu(skins, inventory)
	local function CanSelect(owner, recipe)
		if recipe.manufactured or recipe.chooseskin ~= nil then
			return false
		end
		if not recipe.unlocks_from_skin then
			return true
		end
		local builder = owner and owner.replica.builder
		if not builder then
			return false
		end
		if builder:KnowsRecipe(recipe) then
			return true
		end
		local buffered = recipe.always_allow_buffered_placer and builder:IsBuildBuffered(recipe.name)
		local available = buffered or (builder:CanLearn(recipe.name) and CanPrototypeRecipe(recipe.level, builder:GetTechTrees()))
		return available and HasUnlock(inventory, nil, recipe.product)
	end

	local function Selectable(owner, recipe, name)
		return CanSelect(owner, recipe) and skins.CanApply(name, recipe.product, owner and owner.userid, owner and owner.prefab)
	end

	local function Filter(self, list, ...)
		local owner, recipe = self.owner, self.recipe
		local can_select
		local keep = 0
		for i, entry in ipairs(list) do
			local managed = skins.IsManaged(entry.item)
			if managed and can_select == nil then
				can_select = CanSelect(owner, recipe)
			end
			if not managed or (can_select and skins.CanApply(entry.item, recipe.product, owner.userid, owner.prefab)) then
				keep = keep + 1
				if keep ~= i then
					list[keep] = entry
				end
			end
		end
		for i = keep + 1, #list do
			list[i] = nil
		end
		return list, ...
	end

	local function FilterList(class)
		local get = class.GetSkinsList
		class.GetSkinsList = function(self, ...)
			if self.recipe and skins.HasSkins(self.recipe.product) then
				return Filter(self, get(self, ...))
			end
			return get(self, ...)
		end
	end

	local selector = require("widgets/redux/craftingmenu_skinselector")
	FilterList(selector)
	FilterList(require("widgets/recipepopup"))

	-- Mirror GetIndexForSkin: a skin-only recipe has no default at slot 1.
	local item = selector.GetItem
	selector.GetItem = function(self, ...)
		if not skins.HasSkins(self.recipe.product) then
			return item(self, ...)
		end
		local index = self.spinner:GetSelectedIndex()
		local entry = self.skins_options[index] and self.skins_list[index - (self.onlyskins and 0 or 1)]
		return entry and entry.item
	end

	-- Pins cycle directly through the inventory, bypassing the selector.
	local function Cycle(step)
		return function(self, ...)
			local recipe = AllRecipes[self.recipe_name]
			if not recipe or not skins.HasSkins(recipe.product) then
				return step(self, ...)
			end
			local current = ...
			local name = step(self, ...)
			while skins.IsManaged(name) and not Selectable(self.owner, recipe, name) do
				if name == current then
					-- At a skin-only endpoint vanilla keeps the original choice.
					local original = ...
					if not skins.IsManaged(original) or Selectable(self.owner, recipe, original) then
						return original
					end
					return nil
				end
				current = name
				name = step(self, current)
			end
			return name
		end
	end

	local pin = require("widgets/redux/craftingmenu_pinslot")
	-- The pin's click callback inherits its constructor's environment.
	Scope(pin._ctor, "TheInventory", inventory)
	pin.GetNextSkin = Cycle(pin.GetNextSkin)
	pin.GetPrevSkin = Cycle(pin.GetPrevSkin)
	Scope(require("widgets/redux/craftingmenu_hud").RebuildRecipes, "TheInventory", inventory)

	-- Saved pins and last-used skins are also drawn before a selection.
	local tile = require("widgets/recipetile")
	local image = tile.sSetImageFromRecipe
	tile.sSetImageFromRecipe = function(im, recipe, ...)
		local name = ...
		if skins.IsManaged(name) and not Selectable(ThePlayer, recipe, name) then
			return image(im, recipe, nil, select(2, ...))
		end
		return image(im, recipe, ...)
	end
end

local function Install(skins)
	local inventory = {}
	function inventory:CheckOwnership(name, ...)
		if skins.IsManaged(name) then
			return false
		end
		return TheInventory:CheckOwnership(name, ...)
	end
	function inventory:CheckClientOwnership(userid, name, ...)
		if skins.IsManaged(name) then
			return false
		end
		return TheInventory:CheckClientOwnership(userid, name, ...)
	end

	-- Retain the existing handler, its RPC ID, queue and platform/range checks.
	local handlers = require("glassicapi/upvalue").GetUpvalue(HandleRPC, "RPC_HANDLERS")
	Scope(handlers[RPC.MakeRecipeAtPoint], "PREFAB_SKINS", PlacementIndices(skins, false))
	Scope(require("components/builder_replica").KnowsRecipe, "TheInventory", inventory)
	if not TheNet:IsDedicated() then
		InstallMenu(skins, inventory)
		OnComponent("playercontroller", function(class)
			Scope(class.RemoteMakeRecipeFromMenu, "PREFAB_SKINS_IDS", product_ids)
			Scope(class.RemoteMakeRecipeAtPoint, "PREFAB_SKINS_IDS", PlacementIndices(skins, true))
			InstallPreview(class, skins)
		end)
	end

	OnComponent("builder", function(class)
		Scope(class.KnowsRecipe, "TheInventory", inventory)
		Scope(class.EvaluateTechTrees, "TheInventory", inventory)
		InstallBuild(class, skins, inventory)
	end)
end

return Install
