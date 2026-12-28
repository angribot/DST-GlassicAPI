local runtime = require("glassicapi/internal/runtime")
local owners = {}
local groups_by_mod = {}

-- Predicates receive vanilla arguments in order, minus the output list.
local function collect(group, actions, ...)
	for _, entry in ipairs(group) do
		local action = entry.action
		if runtime.Callback(action.mod_name, action.id, entry.test, ...) then
			actions[#actions + 1] = action
		end
	end
end

local function simple(group)
	return function(inst, doer, actions, ...)
		collect(group, actions, inst, doer, ...)
	end
end

local function targeted(group)
	return function(inst, doer, target_or_pos, actions, ...)
		collect(group, actions, inst, doer, target_or_pos, ...)
	end
end

local collectors = {
	SCENE = simple,
	INVENTORY = simple,
	USEITEM = targeted,
	EQUIPPED = targeted,
	POINT = targeted,
}

-- AddComponentAction allocates a six-bit ID per call, even for another
-- type on the same component. Manual calls and entity composition are
-- invisible here; the caller must budget those and the 31-entry array.
local function check_collectors(modname, id, list)
	local groups = groups_by_mod[modname]
	local count = groups and groups.count or 0
	local seen = {}
	if not runtime.IsArray(list) then
		error(modname .. ": action " .. id .. " collectors must be an ordered array")
	end
	for _, spec in ipairs(list) do
		if type(spec) ~= "table" then
			error(modname .. ": action " .. id .. " collectors must be an ordered array")
		end
		if not collectors[spec.type] then
			error(modname .. ": action " .. id .. " has unknown collector type " .. tostring(spec.type))
		end
		if not runtime.IsName(spec.component) then
			error(modname .. ": action " .. id .. " needs a collector component")
		end
		if type(spec.test) ~= "function" then
			error(modname .. ": action " .. id .. " needs a collector test")
		end
		local key = spec.type .. ":" .. spec.component
		if seen[key] then
			error(modname .. ": action " .. id .. " repeats collector " .. key)
		end
		seen[key] = true
		if not groups or not groups[key] then
			count = count + 1
			if count > 63 then
				error(modname .. ": action " .. id .. " exceeds 63 component action IDs at " .. key)
			end
		end
	end
end

local function add_collectors(mod_env, action, list)
	local groups = groups_by_mod[mod_env.modname]
	if not groups then
		groups = { count = 0 }
		groups_by_mod[mod_env.modname] = groups
	end
	for _, spec in ipairs(list) do
		local key = spec.type .. ":" .. spec.component
		local group = groups[key]
		if not group then
			group = {}
			groups[key] = group
			groups.count = groups.count + 1
			mod_env.AddComponentAction(spec.type, spec.component, collectors[spec.type](group))
		end
		group[#group + 1] = { action = action, test = spec.test }
	end
end

local function owner(id)
	if owners[id] then
		return owners[id]
	elseif table.contains(ACTION_IDS, id) then
		return "vanilla"
	elseif ACTIONS[id] ~= nil then
		return ACTIONS[id].mod_name or "ACTIONS (unknown mod)"
	elseif STRINGS.ACTIONS[id] ~= nil then
		return "STRINGS.ACTIONS (unknown source)"
	end
end

-- Let AddAction validate non-functions and ActionHandler handle fixed states.
local function WrapCallback(modname, id, value)
	if type(value) ~= "function" then
		return value
	end
	return function(...)
		return runtime.Callback(modname, id, value, ...)
	end
end

local function Register(mod_env, id, def)
	local modname = mod_env.modname
	if not runtime.IsName(id) then
		error(modname .. ": expected a non-empty action ID")
	end
	local existing = owner(id)
	if existing then
		error(modname .. ": action " .. id .. " already registered by " .. existing)
	end
	if type(def.state) ~= "function" and not runtime.IsName(def.state) then
		error(modname .. ": action " .. id .. " needs a state name or function")
	end
	if def.priority ~= nil and type(def.priority) ~= "number" then
		error(modname .. ": action " .. id .. " priority must be a number")
	end
	if def.collectors then
		check_collectors(modname, id, def.collectors)
	end

	local action = mod_env.AddAction(id, def.str, WrapCallback(modname, id, def.fn))
	owners[id] = modname
	if def.priority ~= nil then
		action.priority = def.priority
	end
	if def.collectors then
		add_collectors(mod_env, action, def.collectors)
	end
	local handler = ActionHandler(action, WrapCallback(modname, id, def.state))
	mod_env.AddStategraphActionHandler("wilson", handler)
	mod_env.AddStategraphActionHandler("wilson_client", handler)
	return action
end

return { bound = { Register = Register } }
