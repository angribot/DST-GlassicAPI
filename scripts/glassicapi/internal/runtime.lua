local library

local function Init(env)
	library = env
end

local function Env()
	if not library then
		error("Glassic API: modmain.lua has not initialized; check the library version, enabled game mode and priority", 2)
	end
	return library
end

-- Keep a modname frame for vanilla initprint even when modmain tail-calls
-- a registration. The extra call forwards every result, including nils.
local function Forward(...)
	return ...
end

local function Bind(mod_env, fn)
	return setfenv(function(...)
		return Forward(fn(mod_env, ...))
	end, mod_env)
end

-- Lua 5.1's xpcall does not forward arguments to the callback.
local function Protected(fn, ...)
	local args, count = { ... }, select("#", ...)
	return xpcall(function()
		return fn(unpack(args, 1, count))
	end, debug.traceback)
end

local function Results(modname, name, ok, ...)
	if not ok then
		error(("Callback registered by %s for %s:\n%s"):format(modname, name, (...)), 0)
	end
	return ...
end

local function Callback(modname, name, fn, ...)
	return Results(modname, name, Protected(fn, ...))
end

local function Restore(context, key, previous, ok, ...)
	context[key] = previous
	if not ok then
		error((...), 0)
	end
	return ...
end

-- Synchronous calls only. Keep nested scopes, trailing nils and the
-- failing callback's traceback intact across Lua 5.1's xpcall boundary.
local function WithValue(context, key, value, fn, ...)
	local previous = context[key]
	context[key] = value
	return Restore(context, key, previous, Protected(fn, ...))
end

local function IsName(name)
	return type(name) == "string" and name ~= ""
end

local function IsArray(values)
	if type(values) ~= "table" then
		return false
	end
	local count, size = 0, #values
	for key in pairs(values) do
		if type(key) ~= "number" or key < 1 or key > size or key % 1 ~= 0 then
			return false
		end
		count = count + 1
	end
	return count == size
end

return { Init = Init, Env = Env, Bind = Bind, WithValue = WithValue, Callback = Callback, IsName = IsName, IsArray = IsArray }
