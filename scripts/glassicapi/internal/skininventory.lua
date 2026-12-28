-- A nil result delegates to the existing inventory chain, including all its
-- return values. A false result is a definitive ownership denial.
return function(ordered, query)
	local function AddOwned(items, ...)
		local userid = TheNet:GetUserID()
		for _, name in ipairs(ordered) do
			if query(name, userid) then
				items[#items + 1] = { item_type = name, modified_time = 0, item_id = "1" }
			end
		end
		return items, ...
	end

	local full = InventoryProxy.GetFullInventory
	InventoryProxy.GetFullInventory = function(...)
		return AddOwned(full(...))
	end

	local check = InventoryProxy.CheckOwnership
	InventoryProxy.CheckOwnership = function(...)
		local result = query(select(2, ...), nil, "local")
		if result ~= nil then
			return result
		end
		return check(...)
	end

	local client = InventoryProxy.CheckClientOwnership
	InventoryProxy.CheckClientOwnership = function(...)
		local _, userid, name = ...
		local result = query(name, userid)
		if result ~= nil then
			return result
		end
		return client(...)
	end

	local latest = InventoryProxy.CheckOwnershipGetLatest
	InventoryProxy.CheckOwnershipGetLatest = function(...)
		local result, modified = query(select(2, ...), nil, "latest")
		if result ~= nil then
			return result, modified
		end
		return latest(...)
	end
end
