local runtime = require("glassicapi/internal/runtime")

local function sort(mod_env, a, b, filter_name, offset)
	if not runtime.IsName(a) then
		error(mod_env.modname .. ": Recipes: a must be a non-empty recipe name")
	elseif not runtime.IsName(b) then
		error(mod_env.modname .. ": Recipes: b must be a non-empty recipe name")
	elseif a == b then
		error(mod_env.modname .. ": Recipes: a and b must be different recipe names")
	elseif not runtime.IsName(filter_name) then
		error(mod_env.modname .. ": Recipes: filter must be a non-empty string")
	end

	local filter = CRAFTING_FILTERS[filter_name]
	if not filter or type(filter.recipes) ~= "table" or type(filter.default_sort_values) ~= "table" then
		return false
	end

	local recipes, positions = filter.recipes, filter.default_sort_values
	local from, anchor = positions[a], positions[b]
	if not from or not anchor then
		return false
	end

	-- Locate b as if a had already been removed, then shift only the intervening entries.
	local to = anchor + offset - (from < anchor and 1 or 0)
	if from == to then
		return true
	end
	local step = from < to and 1 or -1
	for i = from, to - step, step do
		local name = recipes[i + step]
		recipes[i], positions[name] = name, i
	end
	recipes[to], positions[a] = a, to
	return true
end

local function sort_before(mod_env, a, b, filter_name)
	return sort(mod_env, a, b, filter_name, 0)
end

local function sort_after(mod_env, a, b, filter_name)
	return sort(mod_env, a, b, filter_name, 1)
end

local hidden_recipes

local function set_hidden(name, hidden)
	if TheNet:IsDedicated() or (not hidden and not hidden_recipes) then
		return
	end

	if not hidden_recipes then
		local widget = require("widgets/redux/craftingmenu_widget")
		local is_valid = widget.IsRecipeValidForSearch
		hidden_recipes = {}

		-- OnUpdate can prefill the search cache; filter at the point where the menu reads it.
		function widget:IsRecipeValidForSearch(recipe_name, ...)
			if hidden_recipes[recipe_name] then
				return
			end
			return is_valid(self, recipe_name, ...)
		end
	end
	hidden_recipes[name] = hidden or nil
end

local function hide_from_search(mod_env, name)
	if not runtime.IsName(name) then
		error(mod_env.modname .. ": Recipes.HideFromSearch requires a non-empty recipe name")
	end
	set_hidden(name, true)
end

return {
	SetHidden = set_hidden,
	bound = {
		SortBefore = sort_before,
		SortAfter = sort_after,
		HideFromSearch = hide_from_search,
	},
}
