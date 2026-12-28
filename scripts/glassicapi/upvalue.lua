-- Tool designed by Rezecib, adapted by Tony and Civi.
local function find_upvalue(fn, name)
	local index = 1
	while true do
		local key, value = debug.getupvalue(fn, index)
		if key == name then
			return value, index
		elseif key == nil then
			return
		end
		index = index + 1
	end
end

-- The index and enclosing function distinguish a nil upvalue from a missing one.
local function get_upvalue(fn, path)
	local index, owner
	for key in path:gmatch("[^.]+") do
		owner = fn
		fn, index = find_upvalue(fn, key)
		if not fn then
			break
		end
	end
	return fn, index, owner
end

local function set_upvalue(fn, path, value)
	local _, index, owner = get_upvalue(fn, path)
	if not index then
		print("Didn't find " .. path .. " from", fn)
		return
	end
	debug.setupvalue(owner, index, value)
end

return {
	GetUpvalue = get_upvalue,
	SetUpvalue = set_upvalue,
}
