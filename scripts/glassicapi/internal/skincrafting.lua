local runtime = require("glassicapi/internal/runtime")

local spawn = require("glassicapi/internal/skinspawn")

-- The method may already wrap vanilla. Scope the ownership check to the
-- whole synchronous call chain, not the outermost function's environment.
local context = {}
local function UnlockCheck(fn, single)
	return function(...)
		if context.ignore_managed_ownership then
			return fn(...)
		end
		if single then
			local recipe = select(2, ...)
			if type(recipe) == "string" then
				recipe = AllRecipes[recipe]
			end
			if not recipe or not recipe.unlocks_from_skin then
				return fn(...)
			end
		end
		return runtime.WithValue(context, "ignore_managed_ownership", true, fn, ...)
	end
end

-- A station can also authorize prototyping without KnowsRecipe. A cosmetic
-- must not stand in for the missing gameplay unlock on that path either.
local function HasUnlock(skins, player, product)
	for _, name in ipairs(PREFAB_SKINS[product]) do
		if not skins.CosmeticOnly(name) and ((player and TheInventory:CheckClientOwnership(player.userid, name)) or (not player and TheInventory:CheckOwnership(name))) then
			return true
		end
	end
	return false
end

local function InstallBuild(class, skins)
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
		if skins.CanPlayerApply(name, recipe.product, player) then
			return not recipe.unlocks_from_skin or HasUnlock(skins, player, recipe.product), name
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
				return spawn.WithSpawnPlayer(self.inst, fn, self, key, pt, rotation, name, select(5, ...))
			end
			if name ~= requested then
				return fn(self, key, pt, rotation, name, select(5, ...))
			end
			return fn(self, ...)
		end
	end
	class.MakeRecipe = Guard(class.MakeRecipe, false)
	class.DoBuild = Guard(class.DoBuild, true)

	-- The RPC has checked the player, recipe ID and location. Decode just
	-- this request against the live product slots. Keep PREFAB_SKINS intact:
	-- the builder still needs the real arrays for its gameplay unlock checks.
	local place = class.MakeRecipeAtPoint
	class.MakeRecipeAtPoint = function(self, ...)
		local request = context.placement
		local recipe, pt, rot = ...
		if request and request.player == self.inst and request.id == recipe.rpc_id then
			context.placement = nil
			local product = recipe.product
			local skin
			if product ~= recipe.name and skins.HasSkins(product) then
				local name = PREFAB_SKINS[product][request.slot]
				if skins.MatchesBase(name, product) then
					skin = name
				end
			end
			return place(self, recipe, pt, rot, skin, select(5, ...))
		end
		return place(self, ...)
	end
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

-- The menu encodes by product; placement encodes by recipe name. A
-- negative code on an alias identifies a managed slot of the product.
local function InstallEncoding(class, skins)
	local function Encode(key, product, name, fn, ...)
		local indices = PREFAB_SKINS_IDS
		if not skins.IsManaged(name) or (key == product and indices[product]) then
			return fn(...)
		end
		-- A saved selection can outlive a recipe's old product. Supply an
		-- empty mapping if the new one lacks an index for this skin.
		local ids = indices[product]
		local index = ids and skins.MatchesBase(name, product) and ids[name]
		local view = setmetatable({ [key] = { [name] = index and -index } }, { __index = indices })
		return runtime.WithValue(_G, "PREFAB_SKINS_IDS", view, fn, ...)
	end

	local menu, place = class.RemoteMakeRecipeFromMenu, class.RemoteMakeRecipeAtPoint
	class.RemoteMakeRecipeFromMenu = function(self, recipe, ...)
		local name = ...
		return Encode(recipe.product, recipe.product, name, menu, self, recipe, ...)
	end
	class.RemoteMakeRecipeAtPoint = function(self, recipe, ...)
		local _, _, name = ...
		return Encode(recipe.name, recipe.product, name, place, self, recipe, ...)
	end
end

local function InstallPreview(class, skins)
	local start = class.StartBuildPlacementMode
	class.StartBuildPlacementMode = function(self, ...)
		local recipe, skin = ...
		local name = recipe.chooseskin or skin
		if skins.IsManaged(name) then
			local player = self.inst
			if skins.CanPlayerApply(name, recipe.product, player) then
				return spawn.WithSpawnPlayer(player, start, self, recipe, name, select(3, ...))
			end
			return start(self, recipe, nil, select(3, ...))
		end
		return start(self, ...)
	end
end

local function InstallMenu(skins)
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
		return available and HasUnlock(skins, nil, recipe.product)
	end

	local function Selectable(owner, recipe, name)
		return CanSelect(owner, recipe) and skins.CanPlayerApply(name, recipe.product, owner)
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
			if not managed or (can_select and skins.CanPlayerApply(entry.item, recipe.product, owner)) then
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
	local function GuardClick(self, ...)
		local button = self.craft_button
		local click = button.onclick
		button:SetOnClick(function(...)
			local recipe = AllRecipes[self.recipe_name]
			-- Only run the unpin branch with managed ownership hidden.
			-- On a host a successful click also validates and queues the skin.
			if recipe and recipe.unlocks_from_skin and skins.HasSkins(recipe.product) and not HasUnlock(skins, nil, recipe.product) then
				return runtime.WithValue(context, "ignore_managed_ownership", true, click, ...)
			end
			return click(...)
		end)
		return ...
	end
	local create = pin._ctor
	pin._ctor = function(self, ...)
		return GuardClick(self, create(self, ...))
	end
	pin.GetNextSkin = Cycle(pin.GetNextSkin)
	pin.GetPrevSkin = Cycle(pin.GetPrevSkin)
	local hud = require("widgets/redux/craftingmenu_hud")
	hud.RebuildRecipes = UnlockCheck(hud.RebuildRecipes)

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
	local check, client = InventoryProxy.CheckOwnership, InventoryProxy.CheckClientOwnership
	InventoryProxy.CheckOwnership = function(...)
		if context.ignore_managed_ownership and skins.CosmeticOnly(select(2, ...)) then
			return false
		end
		return check(...)
	end
	InventoryProxy.CheckClientOwnership = function(...)
		if context.ignore_managed_ownership and skins.CosmeticOnly(select(3, ...)) then
			return false
		end
		return client(...)
	end

	-- Retain the existing handler, its RPC ID, queue and platform/range checks.
	local handlers = require("glassicapi/upvalue").GetUpvalue(HandleRPC, "RPC_HANDLERS")
	local place = handlers[RPC.MakeRecipeAtPoint]
	handlers[RPC.MakeRecipeAtPoint] = function(...)
		local player, id, _, _, _, index = ...
		if type(index) == "number" and index < 0 then
			local request = { player = player, id = id, slot = -index }
			return runtime.WithValue(context, "placement", request, place, ...)
		end
		return place(...)
	end
	local replica = require("components/builder_replica")
	replica.KnowsRecipe = UnlockCheck(replica.KnowsRecipe, true)
	if not TheNet:IsDedicated() then
		InstallMenu(skins)
		OnComponent("playercontroller", function(class)
			InstallEncoding(class, skins)
			InstallPreview(class, skins)
		end)
	end

	OnComponent("builder", function(class)
		class.KnowsRecipe = UnlockCheck(class.KnowsRecipe, true)
		class.EvaluateTechTrees = UnlockCheck(class.EvaluateTechTrees)
		InstallBuild(class, skins)
	end)
end

return Install
