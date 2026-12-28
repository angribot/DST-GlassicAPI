-- A nil result delegates to the existing inventory chain, including all its
-- return values. A false result is a definitive ownership denial.
local inventory = {}

function inventory.Install(ordered, skins)
	local function Query(name, userid)
		local entry = skins.ActiveEntry(name)
		if entry then
			return entry:Inventory(name, userid)
		end
	end
	local function AddOwned(items, ...)
		local userid = TheNet:GetUserID()
		for _, name in ipairs(ordered) do
			if Query(name, userid) then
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
		local name = select(2, ...)
		local entry = skins.ActiveEntry(name)
		if entry then
			if inventory.ignore_managed_ownership and entry:CosmeticOnly(name) then
				return false
			end
			local userid = not entry.anonymous_local and TheNet:GetUserID() or nil
			local result = entry:Inventory(name, userid)
			if result ~= nil then
				return result
			end
		end
		return check(...)
	end

	local client = InventoryProxy.CheckClientOwnership
	InventoryProxy.CheckClientOwnership = function(...)
		local _, userid, name = ...
		-- Gameplay unlocks take precedence over the tool's scoped view of
		-- ownership, which in turn precedes ordinary inventory grants.
		if inventory.ignore_managed_ownership and skins.CosmeticOnly(name) then
			return false
		end
		local cast = inventory.cast
		if cast and cast.player.userid == userid and skins.IsManaged(name) then
			return skins.CanPlayerApply(name, cast.base, cast.player)
		end
		local result = Query(name, userid)
		if result ~= nil then
			return result
		end
		return client(...)
	end

	local latest = InventoryProxy.CheckOwnershipGetLatest
	InventoryProxy.CheckOwnershipGetLatest = function(...)
		local name = select(2, ...)
		local entry = skins.ActiveEntry(name)
		if entry then
			-- Vanilla recipe selectors build their candidates here. Clothing
			-- grants without an indexed prefab don't need a definition.
			if skins.IsManaged(name) and not skins.Definition(name) then
				return false, 0
			end
			local result, modified = entry:Inventory(name, TheNet:GetUserID())
			if result ~= nil then
				return result, modified
			end
		end
		return latest(...)
	end
end

return inventory
