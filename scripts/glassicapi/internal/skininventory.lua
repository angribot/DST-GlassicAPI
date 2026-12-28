-- Only declared skins override the existing inventory chain.
local inventory = {}

function inventory.Install(ordered, skins)
	local Owned = skins.shared.Owned
	local function AddOwned(items, ...)
		local userid = TheNet:GetUserID()
		for _, name in ipairs(ordered) do
			if Owned(name, userid) then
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
		if skins.IsManaged(name) then
			return not inventory.ignore_managed_ownership and Owned(name, TheNet:GetUserID())
		end
		return check(...)
	end

	local client = InventoryProxy.CheckClientOwnership
	InventoryProxy.CheckClientOwnership = function(...)
		local _, userid, name = ...
		if skins.IsManaged(name) then
			if inventory.ignore_managed_ownership then
				return false
			end
			local cast = inventory.cast
			if cast and cast.player.userid == userid then
				return skins.CanPlayerApply(name, cast.base, cast.player)
			end
			return Owned(name, userid)
		end
		return client(...)
	end

	local latest = InventoryProxy.CheckOwnershipGetLatest
	InventoryProxy.CheckOwnershipGetLatest = function(...)
		local name = select(2, ...)
		-- Vanilla recipe selectors build their candidates here.
		if skins.IsManaged(name) then
			return skins.Definition(name) ~= nil and Owned(name, TheNet:GetUserID()), 0
		end
		return latest(...)
	end
end

return inventory
