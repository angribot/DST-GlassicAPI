local TechTree = require("techtree")
local runtime = require("glassicapi/internal/runtime")

local owners = {}
local tree_owners = {}

local function fail(modname, message, ...)
	error(("[%s] Tech: " .. message):format(modname, ...))
end

local function check_registration(modname, name)
	if not runtime.IsName(name) then
		fail(modname, "expected a non-empty name, got %s", tostring(name))
	end
	-- main.lua registers the global prefab immediately after LoadMods.
	if TheWorld ~= nil or Prefabs.global ~= nil then
		fail(modname, "%s must be registered during modmain, before instances and network variables", name)
	end
end

local function check_level(modname, name, level, tree)
	if type(level) ~= "number" or level < 0 or level > 7 or level % 1 ~= 0 then
		local message = ("%s must be an integer in 0..7, got %s"):format(name, tostring(level))
		if modname then
			fail(modname, "%s: %s", tree or "existing tree", message)
		end
		error("Tech: " .. message)
	end
end

-- Check a reachable combination before applying bonuses through vanilla Builder.
local function effective_level(level, bonus, tempbonus)
	check_level(nil, "prototyper level", level)
	check_level(nil, "bonus", bonus)
	check_level(nil, "temporary bonus", tempbonus)
	local total = level + bonus + tempbonus
	check_level(nil, "effective level", total)
	return total
end

-- KnowsRecipe reads the bonus fields even for types not in BONUS_TECH.
local function reserve(fields, name, modname)
	local lower = name:lower()
	local level, bonus, temp = lower .. "level", lower .. "bonus", lower .. "tempbonus"
	if modname then
		local conflict = fields[level] or fields[bonus] or fields[temp]
		if conflict then
			local source = owners[conflict]
			if not source then
				if conflict == "player_classified.stormlevel" then
					source = "vanilla"
				elseif table.contains(TechTree.AVAILABLE_TECH, conflict) or table.contains(TechTree.BONUS_TECH, conflict) then
					source = "TechTree"
				else
					source = "same batch"
				end
			end
			fail(modname, "%s conflicts with %s (%s)", name, conflict, source)
		end
	end
	fields[level], fields[bonus], fields[temp] = name, name, name
end

-- EntityScript loads this exact key. Other spellings create separate classes and bonus setters.
local function builder_loaded()
	return package.loaded["components/builder"]
end

local function existing_fields(except)
	local fields = { stormlevel = "player_classified.stormlevel" }
	for _, name in ipairs(TechTree.AVAILABLE_TECH) do
		if name ~= except then
			reserve(fields, name)
		end
	end
	for _, name in ipairs(TechTree.BONUS_TECH) do
		if name ~= except then
			reserve(fields, name)
		end
	end
	return fields
end

local function check_entries(modname, entries)
	if not runtime.IsArray(entries) or #entries == 0 then
		fail(modname, "expected a non-empty array of technology declarations")
	end

	local fields = existing_fields()
	for _, entry in ipairs(entries) do
		if type(entry) ~= "table" then
			fail(modname, "expected a technology declaration")
		end
		check_registration(modname, entry.name)
		if entry.bonus ~= nil and type(entry.bonus) ~= "boolean" then
			fail(modname, "%s bonus must be a boolean", entry.name)
		end
		if entry.bonus and builder_loaded() then
			fail(modname, "%s bonuses must be registered before loading components/builder", entry.name)
		end
		reserve(fields, entry.name, modname)
	end
end

-- Sort only our own slots; vanilla and external entries stay at their indices.
local function insert_type(list, name)
	local slot = #list + 1
	for i = #list, 1, -1 do
		local other = list[i]
		if owners[other] then
			if not stringidsorter(name, other) then
				break
			end
			list[slot] = other
			slot = i
		end
	end
	list[slot] = name
end

local function register(mod_env, entries)
	local modname = mod_env.modname
	check_entries(modname, entries)

	-- player_classified initializes its network levels from TECH.NONE.
	local trees = { [TECH.NONE] = true }
	for _, tree in pairs(TUNING.PROTOTYPER_TREES) do
		trees[tree] = true
	end
	for tree in pairs(trees) do
		for _, entry in ipairs(entries) do
			if tree[entry.name] ~= nil then
				check_level(modname, entry.name, tree[entry.name])
			end
		end
	end

	-- Recipe-only requirements (including TECH.LOST) are not network levels.
	-- Add them after validation so aliases cannot exempt a prototyper tree.
	for _, recipe in pairs(AllRecipes) do
		trees[recipe.level] = true
	end

	for _, entry in ipairs(entries) do
		owners[entry.name] = modname
		insert_type(TechTree.AVAILABLE_TECH, entry.name)
		if entry.bonus then
			insert_type(TechTree.BONUS_TECH, entry.name)
		end
	end

	for tree in pairs(trees) do
		for _, name in ipairs(TechTree.AVAILABLE_TECH) do
			if tree[name] == nil then
				tree[name] = 0
			end
		end
	end
end

-- 4.99 only: merge exact repeats from AddTech, never from Tech.Register.
-- A later legacy caller can request bonuses without duplicating level fields.
local legacy = {}
local function add_legacy(mod_env, name, bonus_available)
	local modname = mod_env.modname
	if legacy[name] then
		check_registration(modname, name)
		reserve(existing_fields(name), name, modname)
		print(("[%s] AddTech warning: duplicate %s, first declared by %s; reusing the existing type"):format(modname, name, owners[name]))
	else
		register(mod_env, { { name = name } })
		legacy[name] = true
	end

	if bonus_available then
		if builder_loaded() then
			print(("[%s] AddTech warning: declare %s bonuses before loading components/builder; it is too late to add missing bonus setters"):format(modname, name))
		end
		if not table.contains(TechTree.BONUS_TECH, name) then
			insert_type(TechTree.BONUS_TECH, name)
		end
	end
end

local function check_levels(modname, name, levels)
	if type(levels) ~= "table" then
		fail(modname, "%s requires a table of technology levels", name)
	end
	for tech, level in pairs(levels) do
		if not table.contains(TechTree.AVAILABLE_TECH, tech) then
			fail(modname, "%s: unknown technology %s", name, tostring(tech))
		end
		check_level(modname, tech, level, name)
	end
end

local function register_tree(mod_env, name, levels)
	local modname = mod_env.modname
	check_registration(modname, name)
	if TUNING.PROTOTYPER_TREES[name] then
		fail(modname, "%s already registered by %s", name, tree_owners[name] or "TUNING.PROTOTYPER_TREES")
	end
	check_levels(modname, name, levels)
	TUNING.PROTOTYPER_TREES[name] = TechTree.Create(levels)
	tree_owners[name] = modname
end

local function extend_tree(mod_env, name, levels)
	local modname = mod_env.modname
	check_registration(modname, name)
	local target = TUNING.PROTOTYPER_TREES[name]
	if not target then
		fail(modname, "unknown prototyper tree %s", name)
	end
	check_levels(modname, name, levels)
	for tech, level in pairs(levels) do
		target[tech] = level
	end
end

return {
	AddLegacy = add_legacy,
	shared = { EffectiveLevel = effective_level },
	bound = {
		Register = register,
		RegisterTree = register_tree,
		ExtendTree = extend_tree,
	},
}
