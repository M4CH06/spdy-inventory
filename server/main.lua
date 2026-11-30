-- Variables
local QBCore = exports['qb-core']:GetCoreObject()
local Drops = {}
local Trunks = {}
local Gloveboxes = {}
local Stashes = {}
local ShopItems = {}
local TransactionLocks = {}

---Calculates real-time food decay and spoilage based on timestamps
---@param item table Item data table
---@return table item Updated item with decayed quality or spoiled item replacement
local function CalculateItemDecay(item)
    if not Config.EnableDecay or not item or not item.created then return item end
    local decayConfig = Config.DecayItems and Config.DecayItems[item.name]
    if not decayConfig then return item end

    local currentTime = os.time()
    local createdTime = type(item.created) == "table" and (item.created[1] or os.time()) or tonumber(item.created) or os.time()
    local age = currentTime - createdTime
    local decayTime = decayConfig.decayTime or (48 * 3600)
    local quality = math.max(0, math.floor(100 - ((age / decayTime) * 100)))

    if not item.info or type(item.info) ~= "table" then
        item.info = {}
    end
    item.info.quality = quality

    if quality <= 0 and decayConfig.spoiledItem then
        item.name = decayConfig.spoiledItem
        local spoiledInfo = QBCore.Shared.Items[decayConfig.spoiledItem]
        if spoiledInfo then
            item.label = spoiledInfo.label
            item.description = spoiledInfo.description
        end
    end
    return item
end

local function LoadInventory(source, citizenid)
    local inventory = MySQL.prepare.await('SELECT inventory FROM players WHERE citizenid = ?', { citizenid })
	local loadedInventory = {}
    local missingItems = {}
    if not inventory then return loadedInventory end

	inventory = json.decode(inventory)
	if table.type(inventory) == "empty" then return loadedInventory end

	for _, item in pairs(inventory) do
		if item then
			local itemInfo = QBCore.Shared.Items[item.name:lower()]
			if itemInfo then
				local itemData = {
					name = itemInfo['name'],
					amount = item.amount,
					info = item.info or '',
					label = itemInfo['label'],
					description = itemInfo['description'] or '',
					weight = itemInfo['weight'],
					type = itemInfo['type'],
					unique = itemInfo['unique'],
					useable = itemInfo['useable'],
					image = itemInfo['image'],
					shouldClose = itemInfo['shouldClose'],
					slot = item.slot,
					combinable = itemInfo['combinable'],
					created = item.created or os.time()
				}
				loadedInventory[item.slot] = CalculateItemDecay(itemData)
			else
				missingItems[#missingItems + 1] = item.name:lower()
			end
		end
	end

    if #missingItems > 0 then
        print(("The following items were removed for player %s as they no longer exist"):format(GetPlayerName(source)))
		QBCore.Debug(missingItems)
    end

    return loadedInventory
end
exports("LoadInventory", LoadInventory)

local function SaveInventory(source, offline)
	local PlayerData
	if not offline then
		local Player = QBCore.Functions.GetPlayer(source)

		if not Player then return end

		PlayerData = Player.PlayerData
	else
		PlayerData = source -- for offline users, the playerdata gets sent over the source variable
	end

    local items = PlayerData.items
    local ItemsJson = {}
    if items and table.type(items) ~= "empty" then
        for slot, item in pairs(items) do
            if items[slot] then
                ItemsJson[#ItemsJson+1] = {
                    name = item.name,
                    amount = item.amount,
                    info = item.info,
                    type = item.type,
                    slot = slot,
					created = item.created
                }
            end
        end
        MySQL.prepare('UPDATE players SET inventory = ? WHERE citizenid = ?', { json.encode(ItemsJson), PlayerData.citizenid })
    else
        MySQL.prepare('UPDATE players SET inventory = ? WHERE citizenid = ?', { '[]', PlayerData.citizenid })
    end
end
exports("SaveInventory", SaveInventory)

local function GetTotalWeight(items)
	local weight = 0
    if not items then return 0 end
    for _, item in pairs(items) do
        weight += item.weight * item.amount
    end
    return tonumber(weight)
end
exports("GetTotalWeight", GetTotalWeight)

local function GetSlotsByItem(items, itemName)
    local slotsFound = {}
    if not items then return slotsFound end
    for slot, item in pairs(items) do
        if item.name:lower() == itemName:lower() then
            slotsFound[#slotsFound+1] = slot
        end
    end
    return slotsFound
end
exports("GetSlotsByItem", GetSlotsByItem)

local function GetFirstSlotByItem(items, itemName)
    if not items then return nil end
    for slot, item in pairs(items) do
        if item.name:lower() == itemName:lower() then
            return tonumber(slot)
        end
    end
    return nil
end
exports("GetFirstSlotByItem", GetFirstSlotByItem)

local function AddItem(source, item, amount, slot, info, created)
	local Player = QBCore.Functions.GetPlayer(source)
	if not Player then return false end
	local totalWeight = GetTotalWeight(Player.PlayerData.items)
	local itemInfo = QBCore.Shared.Items[item:lower()]
	local time = os.time()
	local cashamount = amount

	if not itemInfo and not Player.Offline then
		QBCore.Functions.Notify(source, "Item does not exist", 'error')
		return false
	end

	if itemInfo['unique'] then
		--if itemInfo['name'] == "weapon_cash" then
		--	print("SEND IT")
		--else
			amount = 1
		--end
	else
		amount = tonumber(amount) or 1
	end

	slot = tonumber(slot) or GetFirstSlotByItem(Player.PlayerData.items, item)
	info = info or {}
	if not created then
		created = {} 
		for i = 1, amount, 1 do
			created[#created+1] = time
		end
	else
		local creation = {} 
		for i = 1, amount, 1 do
			creation[#creation+1] = created[i]
		end
		created = creation
	end
	if itemInfo['type'] == 'item' then
		if not info.quality then
			info.quality = {}
			for i = 1, amount do
				info.quality[#info.quality+1] = 100
			end
		else
			local Cachequality = {}
			--print("a?")
			for i = 1, amount, 1 do
				Cachequality[#Cachequality+1] = info.quality[i]
			end
			info.quality = Cachequality
		end
	end
	if itemInfo['type'] == 'weapon' then
		info.serie = info.serie or tostring(QBCore.Shared.RandomInt(2) .. QBCore.Shared.RandomStr(3) .. QBCore.Shared.RandomInt(1) .. QBCore.Shared.RandomStr(2) .. QBCore.Shared.RandomInt(3) .. QBCore.Shared.RandomStr(4))
		info.quality = info.quality or 100
		if itemInfo['name'] == "weapon_cash" then
			info.amountCash = cashamount
			info.ammo = cashamount
			--print(json.encode(info))
		end
		
	end
	if (totalWeight + (itemInfo['weight'] * amount)) <= Config.MaxInventoryWeight then
		if (slot and Player.PlayerData.items[slot]) and (Player.PlayerData.items[slot].name:lower() == item:lower()) and (itemInfo['type'] == 'item' and not itemInfo['unique']) then
			for i = 1, amount, 1 do Player.PlayerData.items[slot].created[#Player.PlayerData.items[slot].created+1] = created[i] end
 			for i = 1, amount, 1 do Player.PlayerData.items[slot].info.quality[#Player.PlayerData.items[slot].info.quality+1] = info.quality[i] end
			table.sort(Player.PlayerData.items[slot].created, function(a, b) return a < b end)
			table.sort(Player.PlayerData.items[slot].info.quality, function(a, b) return a < b end)
			Player.PlayerData.items[slot].amount = Player.PlayerData.items[slot].amount + amount
			Player.Functions.SetPlayerData("items", Player.PlayerData.items)
			if Player.Offline then return true end
			TriggerEvent('qb-log:server:CreateLog', 'playerinventory', 'AddItem', 'green', '**' .. GetPlayerName(source) .. ' (citizenid: ' .. Player.PlayerData.citizenid .. ' | id: ' .. source .. ')** got item: [slot:' .. slot .. '], itemname: ' .. Player.PlayerData.items[slot].name .. ', added amount: ' .. amount .. ', new total amount: ' .. Player.PlayerData.items[slot].amount)
			return true
		elseif not itemInfo['unique'] and slot or slot and Player.PlayerData.items[slot] == nil then
			Player.PlayerData.items[slot] = { name = itemInfo['name'], amount = amount, info = info or '', label = itemInfo['label'], description = itemInfo['description'] or '', weight = itemInfo['weight'], type = itemInfo['type'], unique = itemInfo['unique'], useable = itemInfo['useable'], image = itemInfo['image'], shouldClose = itemInfo['shouldClose'], slot = slot, combinable = itemInfo['combinable'], created = created }
			Player.Functions.SetPlayerData("items", Player.PlayerData.items)

			if Player.Offline then return true end

			TriggerEvent('qb-log:server:CreateLog', 'playerinventory', 'AddItem', 'green', '**' .. GetPlayerName(source) .. ' (citizenid: ' .. Player.PlayerData.citizenid .. ' | id: ' .. source .. ')** got item: [slot:' .. slot .. '], itemname: ' .. Player.PlayerData.items[slot].name .. ', added amount: ' .. amount .. ', new total amount: ' .. Player.PlayerData.items[slot].amount)

			return true
		elseif itemInfo['unique'] or (not slot or slot == nil) or itemInfo['type'] == 'weapon' then
			for i = 1, Config.MaxInventorySlots, 1 do
				if Player.PlayerData.items[i] == nil then
					Player.PlayerData.items[i] = { name = itemInfo['name'], amount = amount, info = info or '', label = itemInfo['label'], description = itemInfo['description'] or '', weight = itemInfo['weight'], type = itemInfo['type'], unique = itemInfo['unique'], useable = itemInfo['useable'], image = itemInfo['image'], shouldClose = itemInfo['shouldClose'], slot = i, combinable = itemInfo['combinable'], created = created }
					Player.Functions.SetPlayerData("items", Player.PlayerData.items)

					if Player.Offline then return true end

					TriggerEvent('qb-log:server:CreateLog', 'playerinventory', 'AddItem', 'green', '**' .. GetPlayerName(source) .. ' (citizenid: ' .. Player.PlayerData.citizenid .. ' | id: ' .. source .. ')** got item: [slot:' .. i .. '], itemname: ' .. Player.PlayerData.items[i].name .. ', added amount: ' .. amount .. ', new total amount: ' .. Player.PlayerData.items[i].amount)

					return true
				end
			end
		end
	elseif not Player.Offline then
		exports['qb-inventory']:spawnOnGround(source, itemInfo, amount, info, created)
		QBCore.Functions.Notify(source, itemInfo['label'].." fell on the ground because you are overweight", 'error')
	end
	return false
end
exports("AddItem", AddItem)

local function RemoveItem(source, item, amount, slot)
	local Player = QBCore.Functions.GetPlayer(source)

	if not Player then return false end

	amount = tonumber(amount) or 1
	slot = tonumber(slot)

	if slot then
		if Player.PlayerData.items[slot].amount > amount then
			local CachedCreated = {}
			local CachedQuality = {}
			for i = amount+1, #Player.PlayerData.items[slot].created, 1 do
				CachedCreated[#CachedCreated+1] = Player.PlayerData.items[slot].created[i]
			end
			for i = amount+1, #Player.PlayerData.items[slot].info.quality, 1 do
				CachedQuality[#CachedQuality+1] = Player.PlayerData.items[slot].info.quality[i]
			end
			Player.PlayerData.items[slot].created = CachedCreated
			Player.PlayerData.items[slot].info.quality = CachedQuality
			Player.PlayerData.items[slot].amount = Player.PlayerData.items[slot].amount - amount
			Player.Functions.SetPlayerData("items", Player.PlayerData.items)
			if not Player.Offline then
				TriggerEvent('qb-log:server:CreateLog', 'playerinventory', 'RemoveItem', 'red', '**' .. GetPlayerName(source) .. ' (citizenid: ' .. Player.PlayerData.citizenid .. ' | id: ' .. source .. ')** lost item: [slot:' .. slot .. '], itemname: ' .. Player.PlayerData.items[slot].name .. ', removed amount: ' .. amount .. ', new total amount: ' .. Player.PlayerData.items[slot].amount)
			end

			return true
		elseif Player.PlayerData.items[slot].amount == amount then
			Player.PlayerData.items[slot] = nil
			Player.Functions.SetPlayerData("items", Player.PlayerData.items)

			if Player.Offline then return true end

			TriggerEvent('qb-log:server:CreateLog', 'playerinventory', 'RemoveItem', 'red', '**' .. GetPlayerName(source) .. ' (citizenid: ' .. Player.PlayerData.citizenid .. ' | id: ' .. source .. ')** lost item: [slot:' .. slot .. '], itemname: ' .. item .. ', removed amount: ' .. amount .. ', item removed')

			return true
		end
	else
		local slots = GetSlotsByItem(Player.PlayerData.items, item)
		local amountToRemove = amount

		if not slots then return false end
		for _, _slot in pairs(slots) do
			if Player.PlayerData.items[_slot].amount > amountToRemove then
				local CachedCreated = {}
				local CachedQuality = {}
				for i = amount+1, #Player.PlayerData.items[_slot].created, 1 do
					CachedCreated[#CachedCreated+1] = Player.PlayerData.items[_slot].created[i]
				end
				for i = amount+1, #Player.PlayerData.items[_slot].info.quality, 1 do
					CachedQuality[#CachedQuality+1] = Player.PlayerData.items[_slot].info.quality[i]
				end
				Player.PlayerData.items[_slot].created = CachedCreated
				Player.PlayerData.items[_slot].info.quality = CachedQuality
				Player.PlayerData.items[_slot].amount = Player.PlayerData.items[_slot].amount - amountToRemove
				Player.Functions.SetPlayerData("items", Player.PlayerData.items)

				if not Player.Offline then
					TriggerEvent('qb-log:server:CreateLog', 'playerinventory', 'RemoveItem', 'red', '**' .. GetPlayerName(source) .. ' (citizenid: ' .. Player.PlayerData.citizenid .. ' | id: ' .. source .. ')** lost item: [slot:' .. _slot .. '], itemname: ' .. Player.PlayerData.items[_slot].name .. ', removed amount: ' .. amount .. ', new total amount: ' .. Player.PlayerData.items[_slot].amount)
				end

				return true
			elseif Player.PlayerData.items[_slot].amount == amountToRemove then
				Player.PlayerData.items[_slot] = nil
				Player.Functions.SetPlayerData("items", Player.PlayerData.items)

				if Player.Offline then return true end

				TriggerEvent('qb-log:server:CreateLog', 'playerinventory', 'RemoveItem', 'red', '**' .. GetPlayerName(source) .. ' (citizenid: ' .. Player.PlayerData.citizenid .. ' | id: ' .. source .. ')** lost item: [slot:' .. _slot .. '], itemname: ' .. item .. ', removed amount: ' .. amount .. ', item removed')

				return true
			end
		end
	end
	return false
end
exports("RemoveItem", RemoveItem)

local function GetItemBySlot(source, slot)
	local Player = QBCore.Functions.GetPlayer(source)
	slot = tonumber(slot)
	return Player.PlayerData.items[slot]
end
exports("GetItemBySlot", GetItemBySlot)

local function GetItemByName(source, item)
	local Player = QBCore.Functions.GetPlayer(source)
	item = tostring(item):lower()
	local slot = GetFirstSlotByItem(Player.PlayerData.items, item)
	return Player.PlayerData.items[slot]
end
exports("GetItemByName", GetItemByName)


local function GetItemsByName(source, item)
	local Player = QBCore.Functions.GetPlayer(source)
	item = tostring(item):lower()
	local items = {}
	local slots = GetSlotsByItem(Player.PlayerData.items, item)
	for _, slot in pairs(slots) do
		if slot then
			items[#items+1] = Player.PlayerData.items[slot]
		end
	end
	return items
end
exports("GetItemsByName", GetItemsByName)

local function ClearInventory(source, filterItems)
	local Player = QBCore.Functions.GetPlayer(source)
	local savedItemData = {}

	if filterItems then
		local filterItemsType = type(filterItems)
		if filterItemsType == "string" then
			local item = GetItemByName(source, filterItems)

			if item then
				savedItemData[item.slot] = item
			end
		elseif filterItemsType == "table" and table.type(filterItems) == "array" then
			for i = 1, #filterItems do
				local item = GetItemByName(source, filterItems[i])

				if item then
					savedItemData[item.slot] = item
				end
			end
		end
	end

	Player.Functions.SetPlayerData("items", savedItemData)
	if Player.Offline then return end
	TriggerEvent('qb-log:server:CreateLog', 'playerinventory', 'ClearInventory', 'red', '**' .. GetPlayerName(source) .. ' (citizenid: ' .. Player.PlayerData.citizenid .. ' | id: ' .. source .. ')** inventory cleared')
end
exports("ClearInventory", ClearInventory)

local function SetInventory(source, items)
	local Player = QBCore.Functions.GetPlayer(source) 

	Player.Functions.SetPlayerData("items", items)  

	if Player.Offline then return end

	TriggerEvent('qb-log:server:CreateLog', 'playerinventory', 'SetInventory', 'blue', '**' .. GetPlayerName(source) .. ' (citizenid: ' .. Player.PlayerData.citizenid .. ' | id: ' .. source .. ')** items set: ' .. json.encode(items))
end
exports("SetInventory", SetInventory)

local function SetItemData(source, itemName, key, val)
	if not itemName or not key then return false end

	local Player = QBCore.Functions.GetPlayer(source)

	if not Player then return end

	local item = GetItemByName(source, itemName)

	if not item then return false end

	item[key] = val
	Player.PlayerData.items[item.slot] = item
	Player.Functions.SetPlayerData("items", Player.PlayerData.items)

	return true
end
exports("SetItemData", SetItemData)

local function HasItem(source, items, amount)
    local Player = QBCore.Functions.GetPlayer(source)
    if not Player then return false end
    local isTable = type(items) == 'table'
    local isArray = isTable and table.type(items) == 'array' or false
    local totalItems = #items
    local count = 0
    local kvIndex = 2
    if isTable and not isArray then
        totalItems = 0
        for _ in pairs(items) do totalItems += 1 end
        kvIndex = 1
    end
    if isTable then
        for k, v in pairs(items) do
            local itemKV = {k, v}
            local item = GetItemByName(source, itemKV[kvIndex])
            if item and ((amount and item.amount >= amount) or (not isArray and item.amount >= v) or (not amount and isArray)) then
                count += 1
            end
        end
        if count == totalItems then
            return true
        end
    else -- Single item as string
        local item = GetItemByName(source, items)
        if item and (not amount or (item and amount and item.amount >= amount)) then
            return true
        end
    end
    return false
end
exports("HasItem", HasItem)

local function CreateUsableItem(itemName, data)
	QBCore.Functions.CreateUseableItem(itemName, data)
end
exports("CreateUsableItem", CreateUsableItem)

local function GetUsableItem(itemName)
	return QBCore.Functions.CanUseItem(itemName)
end
exports("GetUsableItem", GetUsableItem)

local function UseItem(itemName, ...)
	local itemData = GetUsableItem(itemName)
	local callback = type(itemData) == 'table' and (rawget(itemData, '__cfx_functionReference') and itemData or itemData.cb or itemData.callback) or type(itemData) == 'function' and itemData
	if not callback then return end
	callback(...)
end
exports("UseItem", UseItem)

local function recipeContains(recipe, fromItem)
	for _, v in pairs(recipe.accept) do
		if v == fromItem.name then
			return true
		end
	end

	return false
end

local function hasCraftItems(source, CostItems, amount)
	for k, v in pairs(CostItems) do
		local item = GetItemByName(source, k)

		if not item then return false end

		if item.amount < (v * amount) then return false end
	end
	return true
end

local function IsVehicleOwned(plate)
    local result = MySQL.scalar.await('SELECT 1 from player_vehicles WHERE plate = ?', {plate})
    return result
end

local function SetupShopItems(shopItems)
	local items = {}
	if shopItems and next(shopItems) then
		for _, item in pairs(shopItems) do
			local itemInfo = QBCore.Shared.Items[item.name:lower()]
			if itemInfo then
				items[item.slot] = {
					name = itemInfo["name"],
					amount = tonumber(item.amount),
					info = item.info or "",
					label = itemInfo["label"],
					description = itemInfo["description"] or "",
					weight = itemInfo["weight"],
					type = itemInfo["type"],
					unique = itemInfo["unique"],
					useable = itemInfo["useable"],
					price = item.price,
					image = itemInfo["image"],
					slot = item.slot,
				}
			end
		end
	end
	return items
end

local function GetStashItems(stashId)
	local items = {}
	local result = MySQL.scalar.await('SELECT items FROM stashitems WHERE stash = ?', {stashId})
	if not result then return items end

	local stashItems = json.decode(result)
	if not stashItems then return items end

	for _, item in pairs(stashItems) do
		local itemInfo = QBCore.Shared.Items[item.name:lower()]
		if itemInfo then
			items[item.slot] = {
				name = itemInfo["name"],
				amount = tonumber(item.amount),
				info = item.info or "",
				label = itemInfo["label"],
				description = itemInfo["description"] or "",
				weight = itemInfo["weight"],
				type = itemInfo["type"],
				unique = itemInfo["unique"],
				useable = itemInfo["useable"],
				image = itemInfo["image"],
				created = item.created,
				slot = item.slot,
			}
		end
	end
	return items
end

local function SaveStashItems(stashId, items)
	if not Stashes[stashId] or Stashes[stashId].label == "Stash-None" or not items then return end

	for _, item in pairs(items) do
		item.description = nil
	end

	MySQL.insert('INSERT INTO stashitems (stash, items) VALUES (:stash, :items) ON DUPLICATE KEY UPDATE items = :items', {
		['stash'] = stashId,
		['items'] = json.encode(items)
	})

	Stashes[stashId].isOpen = false
end

local function AddToStash(stashId, slot, otherslot, itemName, amount, info, created)
	amount = tonumber(amount) or 1

	local ItemData = QBCore.Shared.Items[itemName]
	local totalWeight = GetTotalWeight(Stashes[stashId].items)
	if (totalWeight + (ItemData['weight'] * amount)) <= Stashes[stashId].maxweight then
		if not ItemData.unique then
			if Stashes[stashId].items[slot] and Stashes[stashId].items[slot].name == itemName then
				Stashes[stashId].items[slot].amount = Stashes[stashId].items[slot].amount + amount
			else
				local itemInfo = QBCore.Shared.Items[itemName:lower()]
				Stashes[stashId].items[slot] = {
					name = itemInfo["name"],
					amount = amount,
					info = info or "",
					label = itemInfo["label"],
					description = itemInfo["description"] or "",
					weight = itemInfo["weight"],
					type = itemInfo["type"],
					unique = itemInfo["unique"],
					useable = itemInfo["useable"],
					image = itemInfo["image"],
					created = created,
					slot = slot,
				}
			end
		else
			if Stashes[stashId].items[slot] and Stashes[stashId].items[slot].name == itemName then
				local itemInfo = QBCore.Shared.Items[itemName:lower()]
				Stashes[stashId].items[otherslot] = {
					name = itemInfo["name"],
					amount = amount,
					info = info or "",
					label = itemInfo["label"],
					description = itemInfo["description"] or "",
					weight = itemInfo["weight"],
					type = itemInfo["type"],
					unique = itemInfo["unique"],
					useable = itemInfo["useable"],
					image = itemInfo["image"],
					created = created,
					slot = otherslot,
				}
			else
				local itemInfo = QBCore.Shared.Items[itemName:lower()]
				Stashes[stashId].items[slot] = {
					name = itemInfo["name"],
					amount = amount,
					info = info or "",
					label = itemInfo["label"],
					description = itemInfo["description"] or "",
					weight = itemInfo["weight"],
					type = itemInfo["type"],
					unique = itemInfo["unique"],
					useable = itemInfo["useable"],
					image = itemInfo["image"],
					created = created,
					slot = slot,
				}
			end
		end
	else
		exports['qb-inventory']:spawnOnGround(source, ItemData, amount, info, created)
		QBCore.Functions.Notify(source, ItemData['label'].." fell on the ground because trunk are overweight", 'error')
	end
end

local function RemoveFromStash(stashId, slot, itemName, amount)
	amount = tonumber(amount) or 1
	if Stashes[stashId].items[slot] and Stashes[stashId].items[slot].name == itemName then
		if Stashes[stashId].items[slot].amount > amount then
			Stashes[stashId].items[slot].amount = Stashes[stashId].items[slot].amount - amount
		else
			Stashes[stashId].items[slot] = nil
		end
	else
		Stashes[stashId].items[slot] = nil
		if Stashes[stashId].items == nil then
			Stashes[stashId].items[slot] = nil
		end
	end
end

local function GetOwnedVehicleItems(plate)
	local items = {}
	local result = MySQL.scalar.await('SELECT items FROM trunkitems WHERE plate = ?', {plate})
	if not result then return items end

	local trunkItems = json.decode(result)
	if not trunkItems then return items end

	for _, item in pairs(trunkItems) do
		local itemInfo = QBCore.Shared.Items[item.name:lower()]
		if itemInfo then
			items[item.slot] = {
				name = itemInfo["name"],
				amount = tonumber(item.amount),
				info = item.info or "",
				label = itemInfo["label"],
				description = itemInfo["description"] or "",
				weight = itemInfo["weight"],
				type = itemInfo["type"],
				unique = itemInfo["unique"],
				useable = itemInfo["useable"],
				image = itemInfo["image"],
				created = item.created,
				slot = item.slot,
			}
		end
	end
	return items
end

local function SaveOwnedVehicleItems(plate, items)
	if not Trunks[plate] or Trunks[plate].label == "Trunk-None" or not items then return end

	for _, item in pairs(items) do
		item.description = nil
	end

	MySQL.insert('INSERT INTO trunkitems (plate, items) VALUES (:plate, :items) ON DUPLICATE KEY UPDATE items = :items', {
		['plate'] = plate,
		['items'] = json.encode(items)
	})

	Trunks[plate].isOpen = false
end

local function AddToTrunk(plate, slot, otherslot, itemName, amount, info, created)
	amount = tonumber(amount) or 1
	local ItemData = QBCore.Shared.Items[itemName]
	local totalWeight = GetTotalWeight(Trunks[plate].items)

	if (totalWeight + (ItemData['weight'] * amount)) <= Trunks[plate].maxweight then
		if not ItemData.unique then
			if Trunks[plate].items[slot] and Trunks[plate].items[slot].name == itemName then
				Trunks[plate].items[slot].amount = Trunks[plate].items[slot].amount + amount
			else
				local itemInfo = QBCore.Shared.Items[itemName:lower()]
				Trunks[plate].items[slot] = {
					name = itemInfo["name"],
					amount = amount,
					info = info or "",
					label = itemInfo["label"],
					description = itemInfo["description"] or "",
					weight = itemInfo["weight"],
					type = itemInfo["type"],
					unique = itemInfo["unique"],
					useable = itemInfo["useable"],
					image = itemInfo["image"],
					created = created,
					slot = slot,
				}
			end
		else
			if Trunks[plate].items[slot] and Trunks[plate].items[slot].name == itemName then
				local itemInfo = QBCore.Shared.Items[itemName:lower()]
				Trunks[plate].items[otherslot] = {
					name = itemInfo["name"],
					amount = amount,
					info = info or "",
					label = itemInfo["label"],
					description = itemInfo["description"] or "",
					weight = itemInfo["weight"],
					type = itemInfo["type"],
					unique = itemInfo["unique"],
					useable = itemInfo["useable"],
					image = itemInfo["image"],
					created = created,
					slot = otherslot,
				}
			else
				local itemInfo = QBCore.Shared.Items[itemName:lower()]
				Trunks[plate].items[slot] = {
					name = itemInfo["name"],
					amount = amount,
					info = info or "",
					label = itemInfo["label"],
					description = itemInfo["description"] or "",
					weight = itemInfo["weight"],
					type = itemInfo["type"],
					unique = itemInfo["unique"],
					useable = itemInfo["useable"],
					image = itemInfo["image"],
					created = created,
					slot = slot,
				}
			end
		end
	else
		exports['qb-inventory']:spawnOnGround(source, ItemData, amount, info, created)
		QBCore.Functions.Notify(source, ItemData['label'].." fell on the ground because trunk are overweight", 'error')
	end
end

local function RemoveFromTrunk(plate, slot, itemName, amount)
	amount = tonumber(amount) or 1
	if Trunks[plate].items[slot] and Trunks[plate].items[slot].name == itemName then
		if Trunks[plate].items[slot].amount > amount then
			Trunks[plate].items[slot].amount = Trunks[plate].items[slot].amount - amount
		else
			Trunks[plate].items[slot] = nil
		end
	else
		Trunks[plate].items[slot] = nil
		if Trunks[plate].items == nil then
			Trunks[plate].items[slot] = nil
		end
	end
end

local function GetOwnedVehicleGloveboxItems(plate)
	local items = {}
	local result = MySQL.scalar.await('SELECT items FROM gloveboxitems WHERE plate = ?', {plate})
	if not result then return items end

	local gloveboxItems = json.decode(result)
	if not gloveboxItems then return items end

	for _, item in pairs(gloveboxItems) do
		local itemInfo = QBCore.Shared.Items[item.name:lower()]
		if itemInfo then
			items[item.slot] = {
				name = itemInfo["name"],
				amount = tonumber(item.amount),
				info = item.info or "",
				label = itemInfo["label"],
				description = itemInfo["description"] or "",
				weight = itemInfo["weight"],
				type = itemInfo["type"],
				unique = itemInfo["unique"],
				useable = itemInfo["useable"],
				image = itemInfo["image"],
				created = item.created,
				slot = item.slot,
			}
		end
	end
	return items
end

local function SaveOwnedGloveboxItems(plate, items)
	if not Gloveboxes[plate] or Gloveboxes[plate].label == "Glovebox-None" or not items then return end

	for _, item in pairs(items) do
		item.description = nil
	end

	MySQL.insert('INSERT INTO gloveboxitems (plate, items) VALUES (:plate, :items) ON DUPLICATE KEY UPDATE items = :items', {
		['plate'] = plate,
		['items'] = json.encode(items)
	})

	Gloveboxes[plate].isOpen = false
end

local function AddToGlovebox(plate, slot, otherslot, itemName, amount, info, created)
	amount = tonumber(amount) or 1
	local ItemData = QBCore.Shared.Items[itemName]
	local totalWeight = GetTotalWeight(Gloveboxes[plate].items)
	if (totalWeight + (ItemData['weight'] * amount)) <= Gloveboxes[plate].maxweight then
		if not ItemData.unique then
			if Gloveboxes[plate].items[slot] and Gloveboxes[plate].items[slot].name == itemName then
				Gloveboxes[plate].items[slot].amount = Gloveboxes[plate].items[slot].amount + amount
			else
				local itemInfo = QBCore.Shared.Items[itemName:lower()]
				Gloveboxes[plate].items[slot] = {
					name = itemInfo["name"],
					amount = amount,
					info = info or "",
					label = itemInfo["label"],
					description = itemInfo["description"] or "",
					weight = itemInfo["weight"],
					type = itemInfo["type"],
					unique = itemInfo["unique"],
					useable = itemInfo["useable"],
					image = itemInfo["image"],
					created = created,
					slot = slot,
				}
			end
		else
			if Gloveboxes[plate].items[slot] and Gloveboxes[plate].items[slot].name == itemName then
				local itemInfo = QBCore.Shared.Items[itemName:lower()]
				Gloveboxes[plate].items[otherslot] = {
					name = itemInfo["name"],
					amount = amount,
					info = info or "",
					label = itemInfo["label"],
					description = itemInfo["description"] or "",
					weight = itemInfo["weight"],
					type = itemInfo["type"],
					unique = itemInfo["unique"],
					useable = itemInfo["useable"],
					image = itemInfo["image"],
					created = created,
					slot = otherslot,
				}
			else
				local itemInfo = QBCore.Shared.Items[itemName:lower()]
				Gloveboxes[plate].items[slot] = {
					name = itemInfo["name"],
					amount = amount,
					info = info or "",
					label = itemInfo["label"],
					description = itemInfo["description"] or "",
					weight = itemInfo["weight"],
					type = itemInfo["type"],
					unique = itemInfo["unique"],
					useable = itemInfo["useable"],
					image = itemInfo["image"],
					created = created,
					slot = slot,
				}
			end
		end
	else
		exports['qb-inventory']:spawnOnGround(source, ItemData, amount, info, created)
		QBCore.Functions.Notify(source, ItemData['label'].." fell on the ground because trunk are overweight", 'error')
	end
end

local function RemoveFromGlovebox(plate, slot, itemName, amount)
	amount = tonumber(amount) or 1
	if Gloveboxes[plate].items[slot] and Gloveboxes[plate].items[slot].name == itemName then
		if Gloveboxes[plate].items[slot].amount > amount then
			Gloveboxes[plate].items[slot].amount = Gloveboxes[plate].items[slot].amount - amount
		else
			Gloveboxes[plate].items[slot] = nil
		end
	else
		Gloveboxes[plate].items[slot] = nil
		if Gloveboxes[plate].items == nil then
			Gloveboxes[plate].items[slot] = nil
		end
	end
end

local function AddToDrop(dropId, slot, itemName, amount, info, created)
	amount = tonumber(amount) or 1
	Drops[dropId].createdTime = os.time()
	if Drops[dropId].items[slot] and Drops[dropId].items[slot].name == itemName then
		Drops[dropId].items[slot].amount = Drops[dropId].items[slot].amount + amount
	else
		local itemInfo = QBCore.Shared.Items[itemName:lower()]
		Drops[dropId].items[slot] = {
			name = itemInfo["name"],
			amount = amount,
			info = info or "",
			label = itemInfo["label"],
			description = itemInfo["description"] or "",
			weight = itemInfo["weight"],
			type = itemInfo["type"],
			unique = itemInfo["unique"],
			useable = itemInfo["useable"],
			image = itemInfo["image"],
			slot = slot,
			created = created,
			id = dropId,
		}
	end
end

local function RemoveFromDrop(dropId, slot, itemName, amount)
	amount = tonumber(amount) or 1
	Drops[dropId].createdTime = os.time()
	if Drops[dropId].items[slot] and Drops[dropId].items[slot].name == itemName then
		if Drops[dropId].items[slot].amount > amount then
			Drops[dropId].items[slot].amount = Drops[dropId].items[slot].amount - amount
		else
			Drops[dropId].items[slot] = nil
		end
	else
		Drops[dropId].items[slot] = nil
		if Drops[dropId].items == nil then
			Drops[dropId].items[slot] = nil
		end
	end
end

local function CreateDropId()
	if Drops then
		local id = math.random(10000, 99999)
		local dropid = id
		while Drops[dropid] do
			id = math.random(10000, 99999)
			dropid = id
		end
		return dropid
	else
		local id = math.random(10000, 99999)
		local dropid = id
		return dropid
	end
end

local function CreateNewDrop(source, fromSlot, toSlot, itemAmount)
	itemAmount = tonumber(itemAmount) or 1
	local Player = QBCore.Functions.GetPlayer(source)
	local itemData = GetItemBySlot(source, fromSlot)

	if not itemData then return end

	local coords = GetEntityCoords(GetPlayerPed(source))
	if RemoveItem(source, itemData.name, itemAmount, itemData.slot) then
		TriggerClientEvent("inventory:client:CheckWeapon", source, itemData.name)
		local itemInfo = QBCore.Shared.Items[itemData.name:lower()]
		local dropId = CreateDropId()
		Drops[dropId] = {}
		Drops[dropId].coords = coords
		Drops[dropId].createdTime = os.time()

		Drops[dropId].items = {}

		Drops[dropId].items[toSlot] = {
			name = itemInfo["name"],
			amount = itemAmount,
			info = itemData.info or "",
			created = itemData.created,
			label = itemInfo["label"],
			description = itemInfo["description"] or "",
			weight = itemInfo["weight"],
			type = itemInfo["type"],
			unique = itemInfo["unique"],
			useable = itemInfo["useable"],
			image = itemInfo["image"],
			slot = toSlot,
			id = dropId,
		}
		TriggerEvent("qb-log:server:CreateLog", "drop", "New Item Drop", "red", "**".. GetPlayerName(source) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..source.."*) dropped new item; name: **"..itemData.name.."**, amount: **" .. itemAmount .. "**")
		TriggerClientEvent("inventory:client:DropItemAnim", source)
		TriggerClientEvent("inventory:client:AddDropItem", -1, dropId, source, coords)
		if itemData.name:lower() == "radio" then
			TriggerClientEvent('Radio.Set', source, false)
		end
	else
		QBCore.Functions.Notify(source, "You don\'t have this item!", "error")
	end
end

local function spawnOnGround(source, itemData, itemAmount, info, created)
	local coords = GetEntityCoords(GetPlayerPed(source))
	local itemInfo = QBCore.Shared.Items[itemData.name:lower()]
	local dropId = CreateDropId()
	Drops[dropId] = {}
	Drops[dropId].items = {}

	Drops[dropId].items[1] = {
		name = itemInfo["name"],
		amount = itemAmount,
		info = info or "",
		created = created,
		label = itemInfo["label"],
		description = itemInfo["description"] ~= nil and itemInfo["description"] or "",
		weight = itemInfo["weight"],
		type = itemInfo["type"],
		unique = itemInfo["unique"],
		useable = itemInfo["useable"],
		image = itemInfo["image"],
		slot = 1,
		id = dropId,
	}
	local Ply = QBCore.Functions.GetPlayer(source)
	TriggerEvent("qb-log:server:CreateLog", "drop", "New Item Spawn as Drop", "red", "**".. GetPlayerName(source) .. "** (citizenid: *"..Ply.PlayerData.citizenid.."* | id: *"..source.."*) overflowed inventory into drop; name: **"..itemData.name.."**, amount: **" .. itemAmount .. "**")
	TriggerClientEvent("inventory:client:AddDropItem", -1, dropId, source, coords)
end

exports("spawnOnGround", spawnOnGround)

--local TimeAllowed = 60 * 60 * 24 -- Maths for 1 day dont touch its very important and could break everything

local TimeAllowed = 60 * 60 * 24 * 1 -- Rho'dave'(Changed decay rate) Maths for 1 day dont touch its very important and could break everything

local function ConvertQuality(source, inventory, other)
	local src = source
    local time = os.time()
    for _, item in pairs(inventory) do
        if item.type ~= "weapon" then
            if item.created and type(item.created) == "table" then
                local DecayRate = QBCore.Shared.Items[item.name:lower()]["decay"] ~= nil and QBCore.Shared.Items[item.name:lower()]["decay"] or 0.0
				if type(item.info.quality) == "table" and next(item.info.quality) then
					if DecayRate > 0 then
						local otherTable = {}
						for k, v in pairs(item.created) do
							local TimeExtra = math.ceil((TimeAllowed * DecayRate))
							local percentDone = 100 - math.ceil((((time - v) / TimeExtra) * 100))
							if percentDone < 0 then percentDone = 0 end
							otherTable[#otherTable+1] = percentDone
						end
						item.info.quality = otherTable
					else
						item.info.quality = item.info.quality
					end
				else
					item.info.quality = {}
					for i = 1, item.amount, 1 do
						item.info.quality[#item.info.quality+1] = 100
					end
				end
			else
				local CachedCreated = item.created
				item.created = {}
				for i = 1, item.amount, 1 do
					item.created[#item.created+1] = CachedCreated
				end
			end
        end
    end
	SetInventory(src, inventory)
    if other then
		local inventoryType = QBCore.Shared.SplitStr(other.name, "-")[1]
		local uniqueId = nil
		if type(other.name) == "string" then
			uniqueId = other.name:sub((inventoryType .. "-"):len() + 1, other.name:len())
		else
			uniqueId = tonumber(other.name)
		end
		for _, item in pairs(other.inventory) do
			if item.type ~= "weapon" then
				if item.created and type(item.created) == "table" then
					local DecayRate = QBCore.Shared.Items[item.name:lower()]["decay"] ~= nil and QBCore.Shared.Items[item.name:lower()]["decay"] or 0.0
					if type(item.info.quality) == "table" and next(item.info.quality) then
						if DecayRate > 0 then
							local otherTable = {}
							for k, v in pairs(item.created) do
								local TimeExtra = math.ceil((TimeAllowed * DecayRate))
								local percentDone = 100 - math.ceil((((time - v) / TimeExtra) * 100))
								if percentDone < 0 then percentDone = 0 end
								otherTable[#otherTable+1] = percentDone
							end
							item.info.quality = otherTable
						else
							item.info.quality = item.info.quality
						end
					else
						item.info.quality = {}
						for i = 1, item.amount, 1 do
							item.info.quality[#item.info.quality+1] = 100
						end
					end
				else
					local CachedCreated = item.created
					item.created = {}
					for i = 1, item.amount, 1 do
						item.created[#item.created+1] = CachedCreated
					end
				end
			end
		end
		if inventoryType == "stash" then
			Stashes[uniqueId].items = other.inventory
		elseif inventoryType == "trunk" then
			Trunks[uniqueId].items = other.inventory
		elseif inventoryType == "glovebox" then
			Gloveboxes[uniqueId].items = other.inventory
		end
	end

    return inventory, other
end

AddEventHandler('QBCore:Server:PlayerLoaded', function(Player)
	QBCore.Functions.AddPlayerMethod(Player.PlayerData.source, "AddItem", function(item, amount, slot, info)
		return AddItem(Player.PlayerData.source, item, amount, slot, info)
	end)

	QBCore.Functions.AddPlayerMethod(Player.PlayerData.source, "RemoveItem", function(item, amount, slot)
		return RemoveItem(Player.PlayerData.source, item, amount, slot)
	end)

	QBCore.Functions.AddPlayerMethod(Player.PlayerData.source, "GetItemBySlot", function(slot)
		return GetItemBySlot(Player.PlayerData.source, slot)
	end)

	QBCore.Functions.AddPlayerMethod(Player.PlayerData.source, "GetItemByName", function(item)
		return GetItemByName(Player.PlayerData.source, item)
	end)

	QBCore.Functions.AddPlayerMethod(Player.PlayerData.source, "GetItemsByName", function(item)
		return GetItemsByName(Player.PlayerData.source, item)
	end)

	QBCore.Functions.AddPlayerMethod(Player.PlayerData.source, "GetItemCountByName", function(item)
        return GetItemCountByName(Player.PlayerData.source, item)
    end)

	QBCore.Functions.AddPlayerMethod(Player.PlayerData.source, "ClearInventory", function(filterItems)
		ClearInventory(Player.PlayerData.source, filterItems)
	end)

	QBCore.Functions.AddPlayerMethod(Player.PlayerData.source, "SetInventory", function(items)
		SetInventory(Player.PlayerData.source, items)
	end)
end)

AddEventHandler('onResourceStart', function(resourceName)
	if resourceName ~= GetCurrentResourceName() then return end
	local Players = QBCore.Functions.GetQBPlayers()
	for k in pairs(Players) do
		QBCore.Functions.AddPlayerMethod(k, "AddItem", function(item, amount, slot, info)
			return AddItem(k, item, amount, slot, info)
		end)

		QBCore.Functions.AddPlayerMethod(k, "RemoveItem", function(item, amount, slot)
			return RemoveItem(k, item, amount, slot)
		end)

		QBCore.Functions.AddPlayerMethod(k, "GetItemBySlot", function(slot)
			return GetItemBySlot(k, slot)
		end)

		QBCore.Functions.AddPlayerMethod(k, "GetItemByName", function(item)
			return GetItemByName(k, item)
		end)

		QBCore.Functions.AddPlayerMethod(k, "GetItemsByName", function(item)
			return GetItemsByName(k, item)
		end)

		QBCore.Functions.AddPlayerMethod(k, "GetItemCountByName", function(item)
            return GetItemCountByName(k, item)
        end)

		QBCore.Functions.AddPlayerMethod(k, "ClearInventory", function(filterItems)
			ClearInventory(k, filterItems)
		end)

		QBCore.Functions.AddPlayerMethod(k, "SetInventory", function(items)
			SetInventory(k, items)
		end)
	end
end)

RegisterNetEvent('QBCore:Server:UpdateObject', function()
    if source ~= '' then return end -- Safety check if the event was not called from the server.
    QBCore = exports['qb-core']:GetCoreObject()
end)

RegisterNetEvent('inventory:server:addTrunkItems', function(plate, items)
	Trunks[plate] = {}
	Trunks[plate].items = items
end)

RegisterNetEvent('inventory:server:combineItem', function(item, fromItem, toItem)
	local src = source

	-- Check that inputs are not nil
	-- Most commonly when abusing this exploit, this values are left as
	if fromItem == nil  then return end
	if toItem == nil then return end

	-- Check that they have the items
	fromItem = GetItemByName(src, fromItem)
	toItem = GetItemByName(src, toItem)

	if fromItem == nil  then return end
	if toItem == nil then return end

	-- Check the recipe is valid
	local recipe = QBCore.Shared.Items[toItem.name].combinable

	if recipe and recipe.reward ~= item then return end
	if not recipeContains(recipe, fromItem) then return end

	TriggerClientEvent('inventory:client:ItemBox', src, QBCore.Shared.Items[item], 'add')
	AddItem(src, item, 1)
	RemoveItem(src, fromItem.name, 1)
	RemoveItem(src, toItem.name, 1)
end)

RegisterNetEvent('inventory:server:CraftItems', function(itemName, itemCosts, amount, toSlot, points)
	local src = source
	local Player = QBCore.Functions.GetPlayer(src)
	if not Player then return end

	amount = math.floor(tonumber(amount) or 1)
	if amount <= 0 or amount > 100 then return end

	local recipe = nil
	for _, item in pairs(Config.CraftingItems) do
		if item.name == itemName then
			recipe = item
			break
		end
	end

	if not recipe then
		TriggerEvent('qb-inventory:server:Log', 'exploit', 'Craft Exploit Attempt', '**'..GetPlayerName(src)..'** tried to craft non-existing recipe: ' .. tostring(itemName), 'exploit')
		return
	end

	local currentRep = Player.PlayerData.metadata["craftingrep"] or 0
	if recipe.threshold and currentRep < recipe.threshold then
		return QBCore.Functions.Notify(src, Lang:t('error.not_enough_rep'), "error")
	end

	for k, v in pairs(recipe.costs) do
		if not HasItem(src, k, v * amount) then
			return QBCore.Functions.Notify(src, Lang:t('error.not_enough_materials'), "error")
		end
	end

	for k, v in pairs(recipe.costs) do
		RemoveItem(src, k, v * amount)
	end

	AddItem(src, recipe.name, amount, toSlot)
	TriggerClientEvent('inventory:client:ItemBox', src, QBCore.Shared.Items[recipe.name], 'add', amount)
	Player.Functions.SetMetaData("craftingrep", currentRep + ((recipe.points or 1) * amount))
	TriggerClientEvent("inventory:client:UpdatePlayerInventory", src, false)
	TriggerEvent('qb-inventory:server:Log', 'craft', 'Item Crafted', '**'..GetPlayerName(src)..'** crafted **'..amount..'x '..recipe.name..'**', 'craft')
end)

RegisterNetEvent('inventory:server:CraftAttachment', function(itemName, itemCosts, amount, toSlot, points)
	local src = source
	local Player = QBCore.Functions.GetPlayer(src)
	if not Player then return end

	amount = math.floor(tonumber(amount) or 1)
	if amount <= 0 or amount > 100 then return end

	local recipe = nil
	if Config.AttachmentCrafting and Config.AttachmentCrafting["items"] then
		for _, item in pairs(Config.AttachmentCrafting["items"]) do
			if item.name == itemName then
				recipe = item
				break
			end
		end
	end

	if not recipe then
		TriggerEvent('qb-inventory:server:Log', 'exploit', 'Attachment Craft Exploit', '**'..GetPlayerName(src)..'** tried to craft non-existing attachment: ' .. tostring(itemName), 'exploit')
		return
	end

	local currentRep = Player.PlayerData.metadata["attachmentcraftingrep"] or 0
	if recipe.threshold and currentRep < recipe.threshold then
		return QBCore.Functions.Notify(src, Lang:t('error.not_enough_attachment_rep'), "error")
	end

	for k, v in pairs(recipe.costs) do
		if not HasItem(src, k, v * amount) then
			return QBCore.Functions.Notify(src, Lang:t('error.not_enough_materials'), "error")
		end
	end

	for k, v in pairs(recipe.costs) do
		RemoveItem(src, k, v * amount)
	end

	AddItem(src, recipe.name, amount, toSlot)
	TriggerClientEvent('inventory:client:ItemBox', src, QBCore.Shared.Items[recipe.name], 'add', amount)
	Player.Functions.SetMetaData("attachmentcraftingrep", currentRep + ((recipe.points or 1) * amount))
	TriggerClientEvent("inventory:client:UpdatePlayerInventory", src, false)
	TriggerEvent('qb-inventory:server:Log', 'craft', 'Attachment Crafted', '**'..GetPlayerName(src)..'** crafted **'..amount..'x '..recipe.name..'**', 'craft')
end)

RegisterNetEvent('inventory:server:SetIsOpenState', function(IsOpen, type, id)
	if IsOpen or not id then return end

	if type == "stash" and Stashes[id] then
		Stashes[id].isOpen = false
	elseif type == "trunk" and Trunks[id] then
		Trunks[id].isOpen = false
	elseif type == "glovebox" and Gloveboxes[id] then
		Gloveboxes[id].isOpen = false
	elseif type == "drop" and Drops[id] then
		Drops[id].isOpen = false
	end
end)

RegisterNetEvent('inventory:server:OpenInventory', function(name, id, other)
	local src = source
	local ply = Player(src)
	local Player = QBCore.Functions.GetPlayer(src)
	if not ply.state.inv_busy then
		if name and id then
			local secondInv = {}
			if name == "stash" then
				if Stashes[id] then
					if Stashes[id].isOpen then
						local Target = QBCore.Functions.GetPlayer(Stashes[id].isOpen)
						if Target then
							TriggerClientEvent('inventory:client:CheckOpenState', Stashes[id].isOpen, name, id, Stashes[id].label)
						else
							Stashes[id].isOpen = false
						end
					end
				end
				local maxweight = 1000000
				local slots = 50
				if other then
					maxweight = other.maxweight or 1000000
					slots = other.slots or 50
				end
				if QBCore.Shared.SplitStr(id, "_")[1] == "Jewelry" then
					secondInv.name = "stash-"..id
					secondInv.label = "Jewelry"
					secondInv.maxweight = maxweight
					secondInv.inventory = {}
					secondInv.slots = slots
				elseif (QBCore.Shared.SplitStr(id, " ")[1]) == "Dumpster" then
					secondInv.name = "stash-"..id
					secondInv.label = id
					secondInv.maxweight = maxweight
					secondInv.inventory = {}
					secondInv.slots = slots
				else
					secondInv.name = "stash-"..id
					secondInv.label = "Stash-"..id
					secondInv.maxweight = maxweight
					secondInv.inventory = {}
					secondInv.slots = slots
				end
				if Stashes[id] and Stashes[id].isOpen then
					secondInv.name = "none-inv"
					secondInv.label = "Stash-None"
					secondInv.maxweight = 1000000
					secondInv.inventory = {}
					secondInv.slots = 0
				else
					local stashItems = GetStashItems(id)
					if next(stashItems) then
						secondInv.inventory = stashItems
						Stashes[id] = {}
						Stashes[id].items = stashItems
						Stashes[id].isOpen = src
						Stashes[id].label = secondInv.label
						Stashes[id].maxweight = secondInv.maxweight
					else
						Stashes[id] = {}
						Stashes[id].items = {}
						Stashes[id].isOpen = src
						Stashes[id].label = secondInv.label
						Stashes[id].maxweight = secondInv.maxweight
					end
				end
			elseif name == "trunk" then
				if Trunks[id] then
					if Trunks[id].isOpen then
						local Target = QBCore.Functions.GetPlayer(Trunks[id].isOpen)
						if Target then
							TriggerClientEvent('inventory:client:CheckOpenState', Trunks[id].isOpen, name, id, Trunks[id].label)
						else
							Trunks[id].isOpen = false
						end
					end
				end
				secondInv.name = "trunk-"..id
				secondInv.label = "Trunk-"..id
				secondInv.maxweight = other.maxweight or 60000
				secondInv.inventory = {}
				secondInv.slots = other.slots or 50
				if (Trunks[id] and Trunks[id].isOpen) or (QBCore.Shared.SplitStr(id, "PLZI")[2] and Player.PlayerData.job.name ~= "police") then
					secondInv.name = "none-inv"
					secondInv.label = "Trunk-None"
					secondInv.maxweight = other.maxweight or 60000
					secondInv.inventory = {}
					secondInv.slots = 0
				else
					if id then
						local ownedItems = GetOwnedVehicleItems(id)
						if Trunks[id] and not Trunks[id].isOpen then
							secondInv.inventory = Trunks[id].items
							Trunks[id].isOpen = src
							Trunks[id].label = secondInv.label
							Trunks[id].maxweight = secondInv.maxweight
						elseif IsVehicleOwned(id) and next(ownedItems) then
							secondInv.inventory = ownedItems
							Trunks[id] = {}
							Trunks[id].items = ownedItems
							Trunks[id].isOpen = src
							Trunks[id].label = secondInv.label
							Trunks[id].maxweight = secondInv.maxweight
						else
							Trunks[id] = {}
							Trunks[id].items = {}
							Trunks[id].isOpen = src
							Trunks[id].label = secondInv.label
							Trunks[id].maxweight = secondInv.maxweight
						end
					end
				end
			elseif name == "glovebox" then
				if Gloveboxes[id] then
					if Gloveboxes[id].isOpen then
						local Target = QBCore.Functions.GetPlayer(Gloveboxes[id].isOpen)
						if Target then
							TriggerClientEvent('inventory:client:CheckOpenState', Gloveboxes[id].isOpen, name, id, Gloveboxes[id].label)
						else
							Gloveboxes[id].isOpen = false
						end
					end
				end
				secondInv.name = "glovebox-"..id
				secondInv.label = "Glovebox-"..id
				secondInv.maxweight = 10000
				secondInv.inventory = {}
				secondInv.slots = 5
				if Gloveboxes[id] and Gloveboxes[id].isOpen then
					secondInv.name = "none-inv"
					secondInv.label = "Glovebox-None"
					secondInv.maxweight = 10000
					secondInv.inventory = {}
					secondInv.slots = 0
				else
					local ownedItems = GetOwnedVehicleGloveboxItems(id)
					if Gloveboxes[id] and not Gloveboxes[id].isOpen then
						secondInv.inventory = Gloveboxes[id].items
						Gloveboxes[id].isOpen = src
						Gloveboxes[id].label = secondInv.label
						Gloveboxes[id].maxweight = secondInv.maxweight
					elseif IsVehicleOwned(id) and next(ownedItems) then
						secondInv.inventory = ownedItems
						Gloveboxes[id] = {}
						Gloveboxes[id].items = ownedItems
						Gloveboxes[id].isOpen = src
						Gloveboxes[id].label = secondInv.label
						Gloveboxes[id].maxweight = secondInv.maxweight
					else
						Gloveboxes[id] = {}
						Gloveboxes[id].items = {}
						Gloveboxes[id].isOpen = src
						Gloveboxes[id].label = secondInv.label
						Gloveboxes[id].maxweight = secondInv.maxweight
					end
				end
			elseif name == "shop" then
				secondInv.name = "itemshop-"..id
				secondInv.label = other.label
				secondInv.maxweight = 900000
				secondInv.inventory = SetupShopItems(other.items)
				ShopItems[id] = {}
				ShopItems[id].items = other.items
				secondInv.slots = #other.items
			elseif name == "crafting" then
				secondInv.name = "crafting-"..id
				secondInv.label = other.label
				secondInv.maxweight = 900000
				secondInv.inventory = other.items
				secondInv.slots = #other.items
			elseif name == "attachment_crafting" then
				secondInv.name = "attachment_crafting-"..id
				secondInv.label = other.label
				secondInv.maxweight = 900000
				secondInv.inventory = other.items
				secondInv.slots = #other.items
			elseif name == "otherplayer" then
				local targetId = tonumber(id)
				local OtherPlayer = QBCore.Functions.GetPlayer(targetId)
				if OtherPlayer then
					local searcherPed = GetPlayerPed(src)
					local targetPed = GetPlayerPed(targetId)
					local dist = #(GetEntityCoords(searcherPed) - GetEntityCoords(targetPed))
					if dist > 3.0 then
						QBCore.Functions.Notify(src, Lang:t('error.too_far_away'), "error")
						return
					end

					if Config.Robbery and Config.Robbery.requireRestrained then
						local isCuffed = OtherPlayer.PlayerData.metadata['ishandcuffed']
						local isDead = OtherPlayer.PlayerData.metadata['isdead'] or OtherPlayer.PlayerData.metadata['inlaststand']
						local isHandsUp = OtherPlayer.PlayerData.metadata['ishandsup']
						local isPolice = Player.PlayerData.job and Player.PlayerData.job.name == "police" and Player.PlayerData.job.onduty

						if not isCuffed and not isDead and not isHandsUp and not isPolice then
							QBCore.Functions.Notify(src, Lang:t('error.player_not_cooperative'), "error")
							return
						end
					end

					secondInv.name = "otherplayer-"..id
					secondInv.label = "Player-"..id
					secondInv.maxweight = Config.MaxInventoryWeight
					secondInv.inventory = OtherPlayer.PlayerData.items
					secondInv.slots = Config.MaxInventorySlots

					TriggerClientEvent('QBCore:Notify', targetId, Lang:t('info.being_searched', { player = Player.PlayerData.charinfo.firstname .. " " .. Player.PlayerData.charinfo.lastname }), "primary")
					Wait(250)
				end
			else
				if Drops[id] then
					if Drops[id].isOpen then
						local Target = QBCore.Functions.GetPlayer(Drops[id].isOpen)
						if Target then
							TriggerClientEvent('inventory:client:CheckOpenState', Drops[id].isOpen, name, id, Drops[id].label)
						else
							Drops[id].isOpen = false
						end
					end
				end
				if Drops[id] and not Drops[id].isOpen then
					secondInv.coords = Drops[id].coords
					secondInv.name = id
					secondInv.label = "Dropped-"..tostring(id)
					secondInv.maxweight = 1000000
					secondInv.inventory = Drops[id].items
					secondInv.slots = 30
					Drops[id].isOpen = src
					Drops[id].label = secondInv.label
					Drops[id].createdTime = os.time()
				else
					secondInv.name = "none-inv"
					secondInv.label = "Dropped-None"
					secondInv.maxweight = 1000000
					secondInv.inventory = {}
					secondInv.slots = 0
				end
			end
			if name == "otherplayer" and tonumber(id) then
				TriggerClientEvent("qb-inventory:client:closeinv", tonumber(id))
			end
			TriggerClientEvent("inventory:client:OpenInventory", src, {}, ConvertQuality(src, Player.PlayerData.items, secondInv))
		else
			TriggerClientEvent("inventory:client:OpenInventory", src, {}, ConvertQuality(src, Player.PlayerData.items))
		end
	else
		QBCore.Functions.Notify(src, "Not Accessible", 'error')
	end
end)

RegisterNetEvent('inventory:server:SaveInventory', function(type, id)
	if not type or not id then return end
	if type == "trunk" then
		if Trunks[id] then
			if IsVehicleOwned(id) and Trunks[id].items then
				SaveOwnedVehicleItems(id, Trunks[id].items)
			end
			Trunks[id].isOpen = false
		end
	elseif type == "glovebox" then
		if Gloveboxes[id] then
			if IsVehicleOwned(id) and Gloveboxes[id].items then
				SaveOwnedGloveboxItems(id, Gloveboxes[id].items)
			end
			Gloveboxes[id].isOpen = false
		end
	elseif type == "stash" then
		if Stashes[id] then
			if Stashes[id].items then
				SaveStashItems(id, Stashes[id].items)
			end
			Stashes[id].isOpen = false
		end
	elseif type == "drop" then
		if Drops[id] then
			Drops[id].isOpen = false
			if Drops[id].items == nil or next(Drops[id].items) == nil then
				Drops[id] = nil
				TriggerClientEvent("inventory:client:RemoveDropItem", -1, id)
			end
		end
	end
end)

RegisterServerEvent("inventory:server:GiveItem", function(target, name, amount, slot)
    local src = source
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return end

    if Player.PlayerData.metadata['isdead'] or Player.PlayerData.metadata['inlaststand'] or Player.PlayerData.metadata['ishandcuffed'] then
        return QBCore.Functions.Notify(src, Lang:t('error.cant_use_item'), "error")
    end

    target = tonumber(target)
    if not target or target == src then return QBCore.Functions.Notify(src, Lang:t('error.cant_give_self'), "error") end
    local OtherPlayer = QBCore.Functions.GetPlayer(target)
    if not OtherPlayer then return QBCore.Functions.Notify(src, Lang:t('error.player_not_found'), "error") end

    local pedSrc = GetPlayerPed(src)
    local pedTarget = GetPlayerPed(target)
    if not DoesEntityExist(pedSrc) or not DoesEntityExist(pedTarget) then return end

    local dist = #(GetEntityCoords(pedSrc) - GetEntityCoords(pedTarget))
    if dist > 3.0 then return QBCore.Functions.Notify(src, Lang:t('error.too_far_away'), "error") end

    slot = tonumber(slot)
    local item = GetItemBySlot(src, slot)
    if not item then return QBCore.Functions.Notify(src, Lang:t('error.item_not_found'), "error") end
    if item.name ~= name then return QBCore.Functions.Notify(src, Lang:t('error.incorrect_item'), "error") end

    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then amount = item.amount end
    if amount <= 0 or amount > item.amount then return QBCore.Functions.Notify(src, Lang:t('error.invalid_amount'), "error") end

    if RemoveItem(src, item.name, amount, item.slot) then
        if AddItem(target, item.name, amount, false, item.info) then
            TriggerClientEvent('inventory:client:ItemBox', target, QBCore.Shared.Items[item.name], "add", amount)
            QBCore.Functions.Notify(target, Lang:t('success.item_received', { amount = amount, item = item.label, player = Player.PlayerData.charinfo.firstname .. " " .. Player.PlayerData.charinfo.lastname }))
            TriggerClientEvent("inventory:client:UpdatePlayerInventory", target, true)
            TriggerClientEvent('inventory:client:ItemBox', src, QBCore.Shared.Items[item.name], "remove", amount)
            QBCore.Functions.Notify(src, Lang:t('success.item_given', { amount = amount, item = item.label, player = OtherPlayer.PlayerData.charinfo.firstname .. " " .. OtherPlayer.PlayerData.charinfo.lastname }))
            TriggerClientEvent("inventory:client:UpdatePlayerInventory", src, true)
            TriggerClientEvent('qb-inventory:client:giveAnim', src)
            TriggerClientEvent('qb-inventory:client:giveAnim', target)
            TriggerEvent('qb-inventory:server:Log', 'give', 'Item Transferred', '**' .. GetPlayerName(src) .. '** gave **' .. amount .. 'x ' .. item.label .. '** to **' .. GetPlayerName(target) .. '**', 'give')
        else
            -- Refund item if target's inventory is full
            AddItem(src, item.name, amount, item.slot, item.info)
            QBCore.Functions.Notify(src, Lang:t('error.other_inventory_full'), "error")
            QBCore.Functions.Notify(target, Lang:t('error.inventory_full'), "error")
            TriggerClientEvent("inventory:client:UpdatePlayerInventory", src, false)
            TriggerClientEvent("inventory:client:UpdatePlayerInventory", target, false)
        end
    else
        TriggerClientEvent('QBCore:Notify', src, Lang:t('error.not_enough_item'), "error")
    end
end)

RegisterNetEvent('inventory:server:UseItemSlot', function(slot)
	local src = source
	local itemData = GetItemBySlot(src, slot)
	if not itemData then return end
	local itemInfo = QBCore.Shared.Items[itemData.name]
	if itemData.type == "weapon" then
		TriggerClientEvent("inventory:client:UseWeapon", src, itemData, itemData.info.quality and itemData.info.quality > 0)
		TriggerClientEvent('inventory:client:ItemBox', src, itemInfo, "use")
	elseif itemData.useable then
		if itemData.info and itemData.info.quality then
			local qual = type(itemData.info.quality) == "table" and itemData.info.quality[1] or itemData.info.quality
			if qual and qual > 0 then
				UseItem(itemData.name, src, itemData)
				TriggerClientEvent('inventory:client:ItemBox', src, itemInfo, "use")
			else
				TriggerClientEvent("QBCore:Notify", src, Lang:t('error.cant_use_item'), "error")
			end
		else
			UseItem(itemData.name, src, itemData)
			TriggerClientEvent('inventory:client:ItemBox', src, itemInfo, "use")
		end
	end
end)

RegisterNetEvent('inventory:server:UseItem', function(inventory, item)
	local src = source
	if inventory ~= "player" and inventory ~= "hotbar" then return end
	local itemData = GetItemBySlot(src, item.slot)
	if not itemData then return end
	local itemInfo = QBCore.Shared.Items[itemData.name]
	if itemData.type == "weapon" then
		TriggerClientEvent("inventory:client:UseWeapon", src, itemData, itemData.info.quality and itemData.info.quality > 0)
		TriggerClientEvent('inventory:client:ItemBox', src, itemInfo, "use")
	else
		if itemData.info and itemData.info.quality then
			local qual = type(itemData.info.quality) == "table" and itemData.info.quality[1] or itemData.info.quality
			if qual and qual > 0 then
				UseItem(itemData.name, src, itemData)
				TriggerClientEvent('inventory:client:ItemBox', src, itemInfo, "use")
			else
				TriggerClientEvent("QBCore:Notify", src, Lang:t('error.cant_use_item'), "error")
			end
		else
			UseItem(itemData.name, src, itemData)
			TriggerClientEvent('inventory:client:ItemBox', src, itemInfo, "use")
		end
	end
end)

RegisterNetEvent('inventory:server:SetInventoryData', function(fromInventory, toInventory, fromSlot, toSlot, fromAmount, toAmount)
	local src = source
	local Player = QBCore.Functions.GetPlayer(src)
	if not Player then return end

	if TransactionLocks[src] then return end
	TransactionLocks[src] = true
	SetTimeout(250, function() TransactionLocks[src] = nil end)

	if Player.PlayerData.metadata['isdead'] or Player.PlayerData.metadata['inlaststand'] or Player.PlayerData.metadata['ishandcuffed'] then
		TransactionLocks[src] = nil
		return
	end

	fromSlot = tonumber(fromSlot)
	toSlot = tonumber(toSlot)
	fromAmount = math.floor(tonumber(fromAmount) or 0)
	toAmount = math.floor(tonumber(toAmount) or 0)

	if not fromSlot or not toSlot or fromSlot <= 0 or toSlot <= 0 or fromAmount <= 0 or toAmount < 0 then
		TransactionLocks[src] = nil
		return
	end

	if fromInventory == toInventory and fromSlot == toSlot then
		TransactionLocks[src] = nil
		return
	end

	-- Slot Bounds Protection
	local maxSlots = Config.MaxInventorySlots or 40
	if (fromInventory == "player" or fromInventory == "hotbar") and fromSlot > maxSlots then
		TransactionLocks[src] = nil
		return
	end
	if (toInventory == "player" or toInventory == "hotbar") and toSlot > maxSlots then
		TransactionLocks[src] = nil
		return
	end

	local fromType = QBCore.Shared.SplitStr(fromInventory, "-")[1]
	local toType = QBCore.Shared.SplitStr(toInventory, "-")[1]
	if (fromInventory == "player" or fromInventory == "hotbar") and (toType == "itemshop" or toType == "crafting") then
		return
	end

	if fromInventory == "player" or fromInventory == "hotbar" then
		local fromItemData = GetItemBySlot(src, fromSlot)
		fromAmount = tonumber(fromAmount) or fromItemData.amount
		if fromItemData and fromItemData.amount >= fromAmount then
			if toInventory == "player" or toInventory == "hotbar" then
				if toSlot <= (Config.MaxPocketSlot or 20) and IsLargeItem and IsLargeItem(fromItemData.name) then
					QBCore.Functions.Notify(src, Lang:t('error.item_too_large_for_pockets'), "error")
					TransactionLocks[src] = nil
					return
				end
				local toItemData = GetItemBySlot(src, toSlot)
				if toItemData and fromSlot <= (Config.MaxPocketSlot or 20) and IsLargeItem and IsLargeItem(toItemData.name) then
					QBCore.Functions.Notify(src, Lang:t('error.item_too_large_for_pockets'), "error")
					TransactionLocks[src] = nil
					return
				end
				RemoveItem(src, fromItemData.name, fromAmount, fromSlot)
				TriggerClientEvent("inventory:client:CheckWeapon", src, fromItemData.name)
				--Player.PlayerData.items[toSlot] = fromItemData
				if toItemData then
					local itemInfo = QBCore.Shared.Items[toItemData.name:lower()]
					--Player.PlayerData.items[fromSlot] = toItemData
					toAmount = tonumber(toAmount) or toItemData.amount
					if toItemData.name ~= fromItemData.name then
						RemoveItem(src, toItemData.name, toAmount, toSlot)
						AddItem(src, toItemData.name, toAmount, fromSlot, toItemData.info, toItemData.created)
					else
						if itemInfo.unique then
							RemoveItem(src, toItemData.name, toAmount, toSlot)
							AddItem(src, toItemData.name, toAmount, fromSlot, toItemData.info, toItemData.created)
						end
					end
				end
				AddItem(src, fromItemData.name, fromAmount, toSlot, fromItemData.info, fromItemData.created)
			elseif toType == "otherplayer" then
				local playerId = tonumber(toInventory:sub((toType .. "-"):len() + 1, toInventory:len()))
				local OtherPlayer = QBCore.Functions.GetPlayer(playerId)
				if not OtherPlayer or not OtherPlayer.PlayerData.items then
					TransactionLocks[src] = nil
					return
				end
				local toItemData = OtherPlayer.PlayerData.items[toSlot]
				RemoveItem(src, fromItemData.name, fromAmount, fromSlot)
				TriggerClientEvent("inventory:client:CheckWeapon", src, fromItemData.name)
				if toItemData then
					local itemInfo = QBCore.Shared.Items[toItemData.name:lower()]
					toAmount = tonumber(toAmount) or toItemData.amount
					if toItemData.name ~= fromItemData.name then
						RemoveItem(playerId, itemInfo["name"], toAmount, toSlot)
						AddItem(src, toItemData.name, toAmount, fromSlot, toItemData.info, toItemData.created)
						TriggerEvent("qb-log:server:CreateLog", "robbing", "Swapped Item", "orange", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | *"..src.."*) swapped item; name: **"..itemInfo["name"].."**, amount: **" .. toAmount .. "** with name: **" .. fromItemData.name .. "**, amount: **" .. fromAmount.. "** with player: **".. GetPlayerName(OtherPlayer.PlayerData.source) .. "** (citizenid: *"..OtherPlayer.PlayerData.citizenid.."* | id: *"..OtherPlayer.PlayerData.source.."*)")
					else
						if itemInfo.unique then
							RemoveItem(playerId, itemInfo["name"], toAmount, toSlot)
							AddItem(src, toItemData.name, toAmount, fromSlot, toItemData.info, toItemData.created)
						end
					end
				else
					local itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
					TriggerEvent("qb-log:server:CreateLog", "robbing", "Dropped Item", "red", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | *"..src.."*) dropped new item; name: **"..itemInfo["name"].."**, amount: **" .. fromAmount .. "** to player: **".. GetPlayerName(OtherPlayer.PlayerData.source) .. "** (citizenid: *"..OtherPlayer.PlayerData.citizenid.."* | id: *"..OtherPlayer.PlayerData.source.."*)")
				end
				local itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
				AddItem(playerId, itemInfo["name"], fromAmount, toSlot, fromItemData.info, fromItemData.created)
			elseif toType == "trunk" then
				local plate = toInventory:sub((toType .. "-"):len() + 1, toInventory:len())
				if not Trunks[plate] or not Trunks[plate].items then
					TransactionLocks[src] = nil
					return
				end
				local toItemData = Trunks[plate].items[toSlot]
				RemoveItem(src, fromItemData.name, fromAmount, fromSlot)
				TriggerClientEvent("inventory:client:CheckWeapon", src, fromItemData.name)
				if toItemData then
					local itemInfo = QBCore.Shared.Items[toItemData.name:lower()]
					toAmount = tonumber(toAmount) or toItemData.amount
					if toItemData.name ~= fromItemData.name then
						RemoveFromTrunk(plate, toSlot, itemInfo["name"], toAmount)
						AddItem(src, toItemData.name, toAmount, fromSlot, toItemData.info, toItemData.created)
						TriggerEvent("qb-log:server:CreateLog", "trunk", "Swapped Item", "orange", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) swapped item; name: **"..itemInfo["name"].."**, amount: **" .. toAmount .. "** with name: **" .. fromItemData.name .. "**, amount: **" .. fromAmount .. "** - plate: *" .. plate .. "*")
					else
						if itemInfo.unique then
							RemoveFromTrunk(plate, toSlot, itemInfo["name"], toAmount)
							AddItem(src, toItemData.name, toAmount, fromSlot, toItemData.info, toItemData.created)
						end
					end
				else
					local itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
					TriggerEvent("qb-log:server:CreateLog", "trunk", "Dropped Item", "red", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) dropped new item; name: **"..itemInfo["name"].."**, amount: **" .. fromAmount .. "** - plate: *" .. plate .. "*")
				end
				local itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
				AddToTrunk(plate, toSlot, fromSlot, itemInfo["name"], fromAmount, fromItemData.info, fromItemData.created)
			elseif toType == "glovebox" then
				local plate = toInventory:sub((toType .. "-"):len() + 1, toInventory:len())
				local toItemData = Gloveboxes[plate].items[toSlot]
				RemoveItem(src, fromItemData.name, fromAmount, fromSlot)
				TriggerClientEvent("inventory:client:CheckWeapon", src, fromItemData.name)
				--Player.PlayerData.items[toSlot] = fromItemData
				if toItemData then
					--Player.PlayerData.items[fromSlot] = toItemData
					local itemInfo = QBCore.Shared.Items[toItemData.name:lower()]
					toAmount = tonumber(toAmount) or toItemData.amount
					if toItemData.name ~= fromItemData.name then
						RemoveFromGlovebox(plate, toSlot, itemInfo["name"], toAmount)
						AddItem(src, toItemData.name, toAmount, fromSlot, toItemData.info, toItemData.created)
						TriggerEvent("qb-log:server:CreateLog", "glovebox", "Swapped Item", "orange", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) swapped item; name: **"..itemInfo["name"].."**, amount: **" .. toAmount .. "** with name: **" .. fromItemData.name .. "**, amount: **" .. fromAmount .. "** - plate: *" .. plate .. "*")
					else
						if itemInfo.unique then
							RemoveFromGlovebox(plate, toSlot, itemInfo["name"], toAmount)
							AddItem(src, toItemData.name, toAmount, fromSlot, toItemData.info, toItemData.created)
						end
					end
				else
					local itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
					TriggerEvent("qb-log:server:CreateLog", "glovebox", "Dropped Item", "red", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) dropped new item; name: **"..itemInfo["name"].."**, amount: **" .. fromAmount .. "** - plate: *" .. plate .. "*")
				end
				local itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
				AddToGlovebox(plate, toSlot, fromSlot, itemInfo["name"], fromAmount, fromItemData.info, fromItemData.created)
			elseif toType == "stash" then
				local stashId = toInventory:sub((toType .. "-"):len() + 1, toInventory:len())
				if not Stashes[stashId] or not Stashes[stashId].items then
					TransactionLocks[src] = nil
					return
				end
				if stashId:sub(1, 4) == "bag_" and Config.BackpackItems and Config.BackpackItems[fromItemData.name] then
					QBCore.Functions.Notify(src, Lang:t('error.bag_in_bag'), "error")
					TransactionLocks[src] = nil
					return
				end
				local toItemData = Stashes[stashId].items[toSlot]
				RemoveItem(src, fromItemData.name, fromAmount, fromSlot)
				TriggerClientEvent("inventory:client:CheckWeapon", src, fromItemData.name)
				--Player.PlayerData.items[toSlot] = fromItemData
				if toItemData then
					--Player.PlayerData.items[fromSlot] = toItemData
					local itemInfo = QBCore.Shared.Items[toItemData.name:lower()]
					toAmount = tonumber(toAmount) or toItemData.amount
					if toItemData.name ~= fromItemData.name then
						--RemoveFromStash(stashId, fromSlot, itemInfo["name"], toAmount)
						RemoveFromStash(stashId, toSlot, itemInfo["name"], toAmount)
						AddItem(src, toItemData.name, toAmount, fromSlot, toItemData.info, toItemData.created)
						TriggerEvent("qb-log:server:CreateLog", "stash", "Swapped Item", "orange", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) swapped item; name: **"..itemInfo["name"].."**, amount: **" .. toAmount .. "** with name: **" .. fromItemData.name .. "**, amount: **" .. fromAmount .. "** - stash: *" .. stashId .. "*")
					else
						if itemInfo.unique then
							RemoveFromStash(stashId, toSlot, itemInfo["name"], toAmount)
							AddItem(src, toItemData.name, toAmount, fromSlot, toItemData.info, toItemData.created)
						--	TriggerEvent("qb-log:server:CreateLog", "robbing", "Swapped Item", "orange", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | *"..src.."*) swapped item; name: **"..itemInfo["name"].."**, amount: **" .. toAmount .. "** with name: **" .. fromItemData.name .. "**, amount: **" .. fromAmount .. "** with player: **".. GetPlayerName(OtherPlayer.PlayerData.source) .. "** (citizenid: *"..OtherPlayer.PlayerData.citizenid.."* | id: *"..OtherPlayer.PlayerData.source.."*)")
						end
					end
				else
					local itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
					TriggerEvent("qb-log:server:CreateLog", "stash", "Dropped Item", "red", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) dropped new item; name: **"..itemInfo["name"].."**, amount: **" .. fromAmount .. "** - stash: *" .. stashId .. "*")
				end
				local itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
				AddToStash(stashId, toSlot, fromSlot, itemInfo["name"], fromAmount, fromItemData.info, fromItemData.created)
			else
				-- drop
				toInventory = tonumber(toInventory)
				if toInventory == nil or toInventory == 0 then
					CreateNewDrop(src, fromSlot, toSlot, fromAmount)
				else
					if not Drops[toInventory] or not Drops[toInventory].items then
						TransactionLocks[src] = nil
						return
					end
					local toItemData = Drops[toInventory].items[toSlot]
					RemoveItem(src, fromItemData.name, fromAmount, fromSlot)
					TriggerClientEvent("inventory:client:CheckWeapon", src, fromItemData.name)
					if toItemData then
						local itemInfo = QBCore.Shared.Items[toItemData.name:lower()]
						toAmount = tonumber(toAmount) or toItemData.amount
						if toItemData.name ~= fromItemData.name then
							AddItem(src, toItemData.name, toAmount, fromSlot, toItemData.info, toItemData.created)
							RemoveFromDrop(toInventory, toSlot, itemInfo["name"], toAmount)
							TriggerEvent("qb-log:server:CreateLog", "drop", "Swapped Item", "orange", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) swapped item; name: **"..itemInfo["name"].."**, amount: **" .. toAmount .. "** with name: **" .. fromItemData.name .. "**, amount: **" .. fromAmount .. "** - dropid: *" .. toInventory .. "*")
						else
							if itemInfo.unique then
								AddItem(src, toItemData.name, toAmount, fromSlot, toItemData.info, toItemData.created)
								RemoveFromDrop(toInventory, toSlot, itemInfo["name"], toAmount)
							end
						end
					else
						local itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
						TriggerEvent("qb-log:server:CreateLog", "drop", "Dropped Item", "red", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) dropped new item; name: **"..itemInfo["name"].."**, amount: **" .. fromAmount .. "** - dropid: *" .. toInventory .. "*")
					end
					local itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
					AddToDrop(toInventory, toSlot, itemInfo["name"], fromAmount, fromItemData.info, fromItemData.created)
					if itemInfo["name"] == "radio" then
						TriggerClientEvent('Radio.Set', src, false)
					end
				end
			end
		else
			QBCore.Functions.Notify(src, "You don\'t have this item!", "error")
		end
	elseif fromType == "otherplayer" then
		local playerId = tonumber(fromInventory:sub((fromType .. "-"):len() + 1, fromInventory:len()))
		local OtherPlayer = QBCore.Functions.GetPlayer(playerId)
		if not OtherPlayer or not OtherPlayer.PlayerData or not OtherPlayer.PlayerData.items then
			TransactionLocks[src] = nil
			return
		end
		local fromItemData = OtherPlayer.PlayerData.items[fromSlot]
		fromAmount = tonumber(fromAmount) or fromItemData.amount
		if fromItemData and fromItemData.amount >= fromAmount then
			local itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
			if toInventory == "player" or toInventory == "hotbar" then
				if toSlot <= (Config.MaxPocketSlot or 20) and IsLargeItem and IsLargeItem(fromItemData.name) then
					QBCore.Functions.Notify(src, Lang:t('error.item_too_large_for_pockets'), "error")
					TransactionLocks[src] = nil
					return
				end
				local toItemData = GetItemBySlot(src, toSlot)
				RemoveItem(playerId, itemInfo["name"], fromAmount, fromSlot)
				TriggerClientEvent("inventory:client:CheckWeapon", OtherPlayer.PlayerData.source, fromItemData.name)
				if toItemData then
					local itemInfo = QBCore.Shared.Items[toItemData.name:lower()]
					toAmount = tonumber(toAmount) or toItemData.amount
					if toItemData.name ~= fromItemData.name then
						RemoveItem(src, toItemData.name, toAmount, toSlot)
						AddItem(playerId, itemInfo["name"], toAmount, fromSlot, toItemData.info, toItemData.created)
						TriggerEvent("qb-log:server:CreateLog", "robbing", "Swapped Item", "orange", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) swapped item; name: **"..toItemData.name.."**, amount: **" .. toAmount .. "** with item; **"..itemInfo["name"].."**, amount: **" .. toAmount .. "** from player: **".. GetPlayerName(OtherPlayer.PlayerData.source) .. "** (citizenid: *"..OtherPlayer.PlayerData.citizenid.."* | *"..OtherPlayer.PlayerData.source.."*)")
					else
						if itemInfo.unique then
							RemoveItem(src, toItemData.name, toAmount, toSlot)
							AddItem(playerId, itemInfo["name"], toAmount, fromSlot, toItemData.info, toItemData.created)
						end
					end
				else
					TriggerEvent("qb-log:server:CreateLog", "robbing", "Retrieved Item", "green", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) took item; name: **"..fromItemData.name.."**, amount: **" .. fromAmount .. "** from player: **".. GetPlayerName(OtherPlayer.PlayerData.source) .. "** (citizenid: *"..OtherPlayer.PlayerData.citizenid.."* | *"..OtherPlayer.PlayerData.source.."*)")
				end
				AddItem(src, fromItemData.name, fromAmount, toSlot, fromItemData.info, fromItemData.created)
			else
				local toItemData = OtherPlayer.PlayerData.items[toSlot]
				RemoveItem(playerId, itemInfo["name"], fromAmount, fromSlot)
				--Player.PlayerData.items[toSlot] = fromItemData
				if toItemData then
					--Player.PlayerData.items[fromSlot] = toItemData
					toAmount = tonumber(toAmount) or toItemData.amount
					if toItemData.name ~= fromItemData.name then
						itemInfo = QBCore.Shared.Items[toItemData.name:lower()]
						RemoveItem(playerId, itemInfo["name"], toAmount, toSlot)
						AddItem(playerId, itemInfo["name"], toAmount, fromSlot, toItemData.info, toItemData.created)
					end
				end
				itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
				AddItem(playerId, itemInfo["name"], fromAmount, toSlot, fromItemData.info, fromItemData.created)
			end
		else
			QBCore.Functions.Notify(src, "Item doesn't exist", "error")
		end
	elseif fromType == "trunk" then
		local plate = fromInventory:sub((fromType .. "-"):len() + 1, fromInventory:len())
		if not Trunks[plate] or not Trunks[plate].items then
			TransactionLocks[src] = nil
			return
		end
		local fromItemData = Trunks[plate].items[fromSlot]
		fromAmount = tonumber(fromAmount) or fromItemData.amount
		if fromItemData and fromItemData.amount >= fromAmount then
			local itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
			if toInventory == "player" or toInventory == "hotbar" then
				if toSlot <= (Config.MaxPocketSlot or 20) and IsLargeItem and IsLargeItem(fromItemData.name) then
					QBCore.Functions.Notify(src, Lang:t('error.item_too_large_for_pockets'), "error")
					TransactionLocks[src] = nil
					return
				end
				local toItemData = GetItemBySlot(src, toSlot)
				RemoveFromTrunk(plate, fromSlot, itemInfo["name"], fromAmount)
				if toItemData then
					local itemInfo = QBCore.Shared.Items[toItemData.name:lower()]
					toAmount = tonumber(toAmount) or toItemData.amount
					if toItemData.name ~= fromItemData.name then
						RemoveItem(src, toItemData.name, toAmount, toSlot)
						AddToTrunk(plate, fromSlot, toSlot, itemInfo["name"], toAmount, toItemData.info, toItemData.created)
						TriggerEvent("qb-log:server:CreateLog", "trunk", "Swapped Item", "orange", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) swapped item; name: **"..toItemData.name.."**, amount: **" .. toAmount .. "** with item; name: **"..itemInfo["name"].."**, amount: **" .. toAmount .. "** plate: *" .. plate .. "*")
					else
						if itemInfo.unique then
							RemoveItem(src, toItemData.name, toAmount, toSlot)
							AddToTrunk(plate, fromSlot, toSlot, itemInfo["name"], toAmount, toItemData.info, toItemData.created)
						end
						TriggerEvent("qb-log:server:CreateLog", "trunk", "Stacked Item", "orange", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) stacked item; name: **"..toItemData.name.."**, amount: **" .. toAmount .. "** from plate: *" .. plate .. "*")
					end
				else
					TriggerEvent("qb-log:server:CreateLog", "trunk", "Received Item", "green", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) received item; name: **"..fromItemData.name.."**, amount: **" .. fromAmount.. "** plate: *" .. plate .. "*")
				end
				AddItem(src, fromItemData.name, fromAmount, toSlot, fromItemData.info, fromItemData.created)
			else
				local toItemData = Trunks[plate].items[toSlot]
				RemoveFromTrunk(plate, fromSlot, itemInfo["name"], fromAmount)
				--Player.PlayerData.items[toSlot] = fromItemData
				if toItemData then
					--Player.PlayerData.items[fromSlot] = toItemData
					local itemInfo = QBCore.Shared.Items[toItemData.name:lower()]
					toAmount = tonumber(toAmount) or toItemData.amount
					if toItemData.name ~= fromItemData.name then
						RemoveFromTrunk(plate, toSlot, itemInfo["name"], toAmount)
						AddToTrunk(plate, fromSlot, toSlot, itemInfo["name"], toAmount, toItemData.info, toItemData.created)
					else
						if itemInfo.unique then
							RemoveFromTrunk(plate, toSlot, itemInfo["name"], toAmount)
							AddToTrunk(plate, fromSlot, toSlot, itemInfo["name"], toAmount, toItemData.info, toItemData.created)
						end
					end
				end
				itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
				AddToTrunk(plate, toSlot, fromSlot, itemInfo["name"], fromAmount, fromItemData.info, fromItemData.created)
			end
		else
			QBCore.Functions.Notify(src, "Item doesn\'t exist??", "error")
		end
	elseif fromType == "glovebox" then
		local plate = fromInventory:sub((fromType .. "-"):len() + 1, fromInventory:len())
		if not Gloveboxes[plate] or not Gloveboxes[plate].items then
			TransactionLocks[src] = nil
			return
		end
		local fromItemData = Gloveboxes[plate].items[fromSlot]
		fromAmount = tonumber(fromAmount) or fromItemData.amount
		if fromItemData and fromItemData.amount >= fromAmount then
			local itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
			if toInventory == "player" or toInventory == "hotbar" then
				if toSlot <= (Config.MaxPocketSlot or 20) and IsLargeItem and IsLargeItem(fromItemData.name) then
					QBCore.Functions.Notify(src, Lang:t('error.item_too_large_for_pockets'), "error")
					TransactionLocks[src] = nil
					return
				end
				local toItemData = GetItemBySlot(src, toSlot)
				RemoveFromGlovebox(plate, fromSlot, itemInfo["name"], fromAmount)
				if toItemData then
					local itemInfo = QBCore.Shared.Items[toItemData.name:lower()]
					toAmount = tonumber(toAmount) or toItemData.amount
					if toItemData.name ~= fromItemData.name then
						RemoveItem(src, toItemData.name, toAmount, toSlot)
						AddToGlovebox(plate, fromSlot, toSlot, itemInfo["name"], toAmount, toItemData.info, toItemData.created)
						TriggerEvent("qb-log:server:CreateLog", "glovebox", "Swapped", "orange", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src..")* swapped item; name: **"..toItemData.name.."**, amount: **" .. toAmount .. "** with item; name: **"..itemInfo["name"].."**, amount: **" .. toAmount .. "** plate: *" .. plate .. "*")
					else
						if itemInfo.unique then
							RemoveItem(src, toItemData.name, toAmount, toSlot)
							AddToGlovebox(plate, fromSlot, toSlot, itemInfo["name"], toAmount, toItemData.info, toItemData.created)
						end
						TriggerEvent("qb-log:server:CreateLog", "glovebox", "Stacked Item", "orange", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) stacked item; name: **"..toItemData.name.."**, amount: **" .. toAmount .. "** from plate: *" .. plate .. "*")
					end
				else
					TriggerEvent("qb-log:server:CreateLog", "glovebox", "Received Item", "green", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) received item; name: **"..fromItemData.name.."**, amount: **" .. fromAmount.. "** plate: *" .. plate .. "*")
				end
				AddItem(src, fromItemData.name, fromAmount, toSlot, fromItemData.info, fromItemData.created)
			else
				local toItemData = Gloveboxes[plate].items[toSlot]
				RemoveFromGlovebox(plate, fromSlot, itemInfo["name"], fromAmount)
				--Player.PlayerData.items[toSlot] = fromItemData
				if toItemData then
					local itemInfo = QBCore.Shared.Items[toItemData.name:lower()]
					--Player.PlayerData.items[fromSlot] = toItemData
					toAmount = tonumber(toAmount) or toItemData.amount
					if toItemData.name ~= fromItemData.name then
						RemoveFromGlovebox(plate, toSlot, itemInfo["name"], toAmount)
						AddToGlovebox(plate, fromSlot, toSlot, itemInfo["name"], toAmount, toItemData.info, toItemData.created)
					else
						if itemInfo.unique then
							RemoveFromGlovebox(plate, toSlot, itemInfo["name"], toAmount)
							AddToGlovebox(plate, fromSlot, toSlot, itemInfo["name"], toAmount, toItemData.info, toItemData.created)
						end
					end
				end
				itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
				AddToGlovebox(plate, toSlot, fromSlot, itemInfo["name"], fromAmount, fromItemData.info, fromItemData.created)
			end
		else
			QBCore.Functions.Notify(src, "Item doesn\'t exist??", "error")
		end
	elseif fromType == "stash" then
		local stashId = fromInventory:sub((fromType .. "-"):len() + 1, fromInventory:len())
		if not Stashes[stashId] or not Stashes[stashId].items then
			TransactionLocks[src] = nil
			return
		end
		local fromItemData = Stashes[stashId].items[fromSlot]
		fromAmount = tonumber(fromAmount) or fromItemData.amount
		if fromItemData and fromItemData.amount >= fromAmount then
			local itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
			if toInventory == "player" or toInventory == "hotbar" then
				if toSlot <= (Config.MaxPocketSlot or 20) and IsLargeItem and IsLargeItem(fromItemData.name) then
					QBCore.Functions.Notify(src, Lang:t('error.item_too_large_for_pockets'), "error")
					TransactionLocks[src] = nil
					return
				end
				local toItemData = GetItemBySlot(src, toSlot)
				RemoveFromStash(stashId, fromSlot, itemInfo["name"], fromAmount)
				if toItemData then
					local itemInfo = QBCore.Shared.Items[toItemData.name:lower()]
					toAmount = tonumber(toAmount) or toItemData.amount
					if toItemData.name ~= fromItemData.name then
						RemoveItem(src, toItemData.name, toAmount, toSlot)
						AddToStash(stashId, fromSlot, toSlot, itemInfo["name"], toAmount, toItemData.info, toItemData.created)
						TriggerEvent("qb-log:server:CreateLog", "stash", "Swapped Item", "orange", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) swapped item; name: **"..toItemData.name.."**, amount: **" .. toAmount .. "** with item; name: **"..fromItemData.name.."**, amount: **" .. fromAmount .. "** stash: *" .. stashId .. "*")
					else
						if itemInfo.unique then
							RemoveItem(src, toItemData.name, toAmount, toSlot)
							AddToStash(stashId, fromSlot, toSlot, itemInfo["name"], toAmount, toItemData.info, toItemData.created)
						end
						TriggerEvent("qb-log:server:CreateLog", "stash", "Stacked Item", "orange", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) stacked item; name: **"..toItemData.name.."**, amount: **" .. toAmount .. "** from stash: *" .. stashId .. "*")
					end
				else
					TriggerEvent("qb-log:server:CreateLog", "stash", "Received Item", "green", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) received item; name: **"..fromItemData.name.."**, amount: **" .. fromAmount.. "** stash: *" .. stashId .. "*")
				end
				SaveStashItems(stashId, Stashes[stashId].items)
				AddItem(src, fromItemData.name, fromAmount, toSlot, fromItemData.info, fromItemData.created)
			else
				local toItemData = Stashes[stashId].items[toSlot]
				RemoveFromStash(stashId, fromSlot, itemInfo["name"], fromAmount)
				--Player.PlayerData.items[toSlot] = fromItemData
				if toItemData then
					--Player.PlayerData.items[fromSlot] = toItemData
					local itemInfo = QBCore.Shared.Items[toItemData.name:lower()]
					toAmount = tonumber(toAmount) or toItemData.amount
					if toItemData.name ~= fromItemData.name then
						RemoveFromStash(stashId, toSlot, itemInfo["name"], toAmount)
						AddToStash(stashId, fromSlot, toSlot, itemInfo["name"], toAmount, toItemData.info, toItemData.created)
					else
						if itemInfo.unique then
							RemoveFromStash(stashId, toSlot, itemInfo["name"], toAmount)
							AddToStash(stashId, fromSlot, toSlot, itemInfo["name"], toAmount, toItemData.info, toItemData.created)
						end
					end
				end
				itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
				AddToStash(stashId, toSlot, fromSlot, itemInfo["name"], fromAmount, fromItemData.info, fromItemData.created)
			end
		else
			QBCore.Functions.Notify(src, "Item doesn\'t exist??", "error")
		end
	elseif fromType == "itemshop" then
		local shopType = fromInventory:sub((fromType .. "-"):len() + 1, fromInventory:len())
		if not ShopItems[shopType] or not ShopItems[shopType].items or not ShopItems[shopType].items[fromSlot] then return end
		local itemData = ShopItems[shopType].items[fromSlot]
		local itemInfo = QBCore.Shared.Items[itemData.name:lower()]
		if not itemInfo then return end

		fromAmount = math.floor(tonumber(fromAmount) or 1)
		if fromAmount <= 0 or fromAmount > 1000 then return end

		local bankBalance = Player.PlayerData.money["bank"] or 0
		local cashBalance = Player.PlayerData.money["cash"] or 0
		local itemPrice = tonumber(itemData.price) or 0
		local price = math.floor(itemPrice * fromAmount)
		if price < 0 then return end

		if (toInventory == "player" or toInventory == "hotbar") and toSlot <= (Config.MaxPocketSlot or 20) and IsLargeItem and IsLargeItem(itemData.name) then
			QBCore.Functions.Notify(src, Lang:t('error.item_too_large_for_pockets'), "error")
			return
		end

		if QBCore.Shared.SplitStr(shopType, "_")[1] == "Dealer" then
			if QBCore.Shared.SplitStr(itemData.name, "_")[1] == "weapon" then
				price = tonumber(itemData.price)
				if Player.Functions.RemoveMoney("cash", price, "dealer-item-bought") then
					itemData.info.serie = tostring(QBCore.Shared.RandomInt(2) .. QBCore.Shared.RandomStr(3) .. QBCore.Shared.RandomInt(1) .. QBCore.Shared.RandomStr(2) .. QBCore.Shared.RandomInt(3) .. QBCore.Shared.RandomStr(4))
					itemData.info.quality = 100
					if AddItem(src, itemData.name, 1, toSlot, itemData.info) then
						TriggerClientEvent('qb-drugs:client:updateDealerItems', src, itemData, 1)
						QBCore.Functions.Notify(src, Lang:t('success.item_bought', { item = itemInfo["label"] }), "success")
						TriggerEvent("qb-inventory:server:Log", "shop", "Dealer Item Bought", "**"..GetPlayerName(src) .. "** bought a " .. itemInfo["label"] .. " for $"..price, "shop")
					else
						Player.Functions.AddMoney("cash", price, "dealer-refund")
						QBCore.Functions.Notify(src, Lang:t('error.inventory_full'), "error")
					end
				else
					QBCore.Functions.Notify(src, Lang:t('error.not_enough_cash'), "error")
				end
			else
				if Player.Functions.RemoveMoney("cash", price, "dealer-item-bought") then
					if AddItem(src, itemData.name, fromAmount, toSlot, itemData.info) then
						TriggerClientEvent('qb-drugs:client:updateDealerItems', src, itemData, fromAmount)
						QBCore.Functions.Notify(src, Lang:t('success.item_bought', { item = itemInfo["label"] }), "success")
						TriggerEvent("qb-inventory:server:Log", "shop", "Dealer Item Bought", "**"..GetPlayerName(src) .. "** bought a " .. itemInfo["label"] .. " for $"..price, "shop")
					else
						Player.Functions.AddMoney("cash", price, "dealer-refund")
						QBCore.Functions.Notify(src, Lang:t('error.inventory_full'), "error")
					end
				else
					QBCore.Functions.Notify(src, Lang:t('error.not_enough_cash'), "error")
				end
			end
		elseif QBCore.Shared.SplitStr(shopType, "_")[1] == "Itemshop" then
			if cashBalance >= price then
				if AddItem(src, itemData.name, fromAmount, toSlot, itemData.info) then
					Player.Functions.RemoveMoney("cash", price, "itemshop-bought-item")
					if QBCore.Shared.SplitStr(itemData.name, "_")[1] == "weapon" then
						itemData.info.serie = tostring(QBCore.Shared.RandomInt(2) .. QBCore.Shared.RandomStr(3) .. QBCore.Shared.RandomInt(1) .. QBCore.Shared.RandomStr(2) .. QBCore.Shared.RandomInt(3) .. QBCore.Shared.RandomStr(4))
						itemData.info.quality = 100
					end
					QBCore.Functions.Notify(src, Lang:t('success.item_bought', { item = itemInfo["label"] }), "success")
					TriggerEvent("qb-inventory:server:Log", "shop", "Shop Item Bought", "**"..GetPlayerName(src) .. "** bought " .. fromAmount .. "x " .. itemInfo["label"] .. " for $"..price .. " in cash", "shop")
				else
					QBCore.Functions.Notify(src, Lang:t('error.inventory_full'), "error")
				end
			elseif bankBalance >= price then
				if AddItem(src, itemData.name, fromAmount, toSlot, itemData.info) then
					Player.Functions.RemoveMoney("bank", price, "itemshop-bought-item")
					if QBCore.Shared.SplitStr(itemData.name, "_")[1] == "weapon" then
						itemData.info.serie = tostring(QBCore.Shared.RandomInt(2) .. QBCore.Shared.RandomStr(3) .. QBCore.Shared.RandomInt(1) .. QBCore.Shared.RandomStr(2) .. QBCore.Shared.RandomInt(3) .. QBCore.Shared.RandomInt(4))
						itemData.info.quality = 100
					end
					QBCore.Functions.Notify(src, Lang:t('success.item_bought', { item = itemInfo["label"] }), "success")
					TriggerEvent("qb-inventory:server:Log", "shop", "Shop Item Bought", "**"..GetPlayerName(src) .. "** bought " .. fromAmount .. "x " .. itemInfo["label"] .. " for $"..price .. " via card", "shop")
				else
					QBCore.Functions.Notify(src, Lang:t('error.inventory_full'), "error")
				end
			else
				QBCore.Functions.Notify(src, Lang:t('error.not_enough_cash'), "error")
			end
		else
			if cashBalance >= price then
				if AddItem(src, itemData.name, fromAmount, toSlot, itemData.info) then
					Player.Functions.RemoveMoney("cash", price, "unkown-itemshop-bought-item")
					QBCore.Functions.Notify(src, Lang:t('success.item_bought', { item = itemInfo["label"] }), "success")
					TriggerEvent("qb-inventory:server:Log", "shop", "Shop Item Bought", "**"..GetPlayerName(src) .. "** bought " .. fromAmount .. "x " .. itemInfo["label"] .. " for $"..price, "shop")
				else
					QBCore.Functions.Notify(src, Lang:t('error.inventory_full'), "error")
				end
			elseif bankBalance >= price then
				if AddItem(src, itemData.name, fromAmount, toSlot, itemData.info) then
					Player.Functions.RemoveMoney("bank", price, "unkown-itemshop-bought-item")
					QBCore.Functions.Notify(src, Lang:t('success.item_bought', { item = itemInfo["label"] }), "success")
					TriggerEvent("qb-inventory:server:Log", "shop", "Shop Item Bought", "**"..GetPlayerName(src) .. "** bought " .. fromAmount .. "x " .. itemInfo["label"] .. " for $"..price, "shop")
				else
					QBCore.Functions.Notify(src, Lang:t('error.inventory_full'), "error")
				end
			else
				QBCore.Functions.Notify(src, Lang:t('error.not_enough_cash'), "error")
			end
		end
	elseif fromType == "crafting" then -- fromType
		local craftingId = fromInventory:sub((fromType .. "-"):len() + 1, fromInventory:len())
		local itemData = Config.CraftingItems[fromSlot]
		if hasCraftItems(src, itemData.costs, fromAmount) then
			TriggerClientEvent("inventory:client:CraftItems", src, itemData.name, itemData.costs, fromAmount, toSlot, itemData.points)
		else
			TriggerClientEvent("qb-inventory:client:closeinv", src)
			QBCore.Functions.Notify(src, Lang:t('error.wrong_items'), 'error')
		end
	elseif fromType == "attachment_crafting" then
		--local craftingId = fromInventory:sub((fromType .. "-"):len() + 1, fromInventory:len())
		local itemData = Config.AttachmentCrafting["items"][fromSlot]
		if hasCraftItems(src, itemData.costs, fromAmount) then
			TriggerClientEvent("inventory:client:CraftAttachment", src, itemData.name, itemData.costs, fromAmount, toSlot, itemData.points)
		else
			TriggerClientEvent("inventory:client:UpdatePlayerInventory", src, true)
			QBCore.Functions.Notify(src, Lang:t('error.wrong_items'), 'error')
		end
	else
		-- drop
		fromInventory = tonumber(fromInventory)
		if not Drops[fromInventory] or not Drops[fromInventory].items then
			TransactionLocks[src] = nil
			return
		end
		local fromItemData = Drops[fromInventory].items[fromSlot]
		fromAmount = tonumber(fromAmount) or fromItemData.amount
		if fromItemData and fromItemData.amount >= fromAmount then
			local itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
			if toInventory == "player" or toInventory == "hotbar" then
				if toSlot <= (Config.MaxPocketSlot or 20) and IsLargeItem and IsLargeItem(fromItemData.name) then
					QBCore.Functions.Notify(src, Lang:t('error.item_too_large_for_pockets'), "error")
					TransactionLocks[src] = nil
					return
				end
				local toItemData = GetItemBySlot(src, toSlot)
				RemoveFromDrop(fromInventory, fromSlot, itemInfo["name"], fromAmount)
				if toItemData then
					local itemInfo = QBCore.Shared.Items[toItemData.name:lower()]
					toAmount = tonumber(toAmount) and tonumber(toAmount) or toItemData.amount
					if toItemData.name ~= fromItemData.name then
						RemoveItem(src, toItemData.name, toAmount, toSlot)
						AddToDrop(fromInventory, toSlot, itemInfo["name"], toAmount, toItemData.info, toItemData.created)
						if itemInfo["name"] == "radio" then
							TriggerClientEvent('Radio.Set', src, false)
						end
						TriggerEvent("qb-log:server:CreateLog", "drop", "Swapped Item", "orange", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) swapped item; name: **"..toItemData.name.."**, amount: **" .. toAmount .. "** with item; name: **"..fromItemData.name.."**, amount: **" .. fromAmount .. "** - dropid: *" .. fromInventory .. "*")
					else
						if itemInfo.unique then
							RemoveItem(src, toItemData.name, toAmount, toSlot)
							AddToDrop(fromInventory, toSlot, itemInfo["name"], toAmount, toItemData.info, toItemData.created)
						end
						TriggerEvent("qb-log:server:CreateLog", "drop", "Stacked Item", "orange", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) stacked item; name: **"..toItemData.name.."**, amount: **" .. toAmount .. "** - from dropid: *" .. fromInventory .. "*")
					end
				else
					TriggerEvent("qb-log:server:CreateLog", "drop", "Received Item", "green", "**".. GetPlayerName(src) .. "** (citizenid: *"..Player.PlayerData.citizenid.."* | id: *"..src.."*) received item; name: **"..fromItemData.name.."**, amount: **" .. fromAmount.. "** -  dropid: *" .. fromInventory .. "*")
				end
				AddItem(src, fromItemData.name, fromAmount, toSlot, fromItemData.info, fromItemData.created)
			else
				toInventory = tonumber(toInventory)
				local toItemData = Drops[toInventory].items[toSlot]
				RemoveFromDrop(fromInventory, fromSlot, itemInfo["name"], fromAmount)
				--Player.PlayerData.items[toSlot] = fromItemData
				if toItemData then
					--Player.PlayerData.items[fromSlot] = toItemData
					local itemInfo = QBCore.Shared.Items[toItemData.name:lower()]
					toAmount = tonumber(toAmount) or toItemData.amount
					if toItemData.name ~= fromItemData.name then
						RemoveFromDrop(toInventory, toSlot, itemInfo["name"], toAmount)
						AddToDrop(fromInventory, fromSlot, itemInfo["name"], toAmount, toItemData.info, toItemData.created)
						if itemInfo["name"] == "radio" then
							TriggerClientEvent('Radio.Set', src, false)
						end
					else
						if itemInfo.unique then
							RemoveFromDrop(toInventory, toSlot, itemInfo["name"], toAmount)
							AddToDrop(fromInventory, fromSlot, itemInfo["name"], toAmount, toItemData.info, toItemData.created)
						end
					end
				end
				itemInfo = QBCore.Shared.Items[fromItemData.name:lower()]
				AddToDrop(toInventory, toSlot, itemInfo["name"], fromAmount, fromItemData.info, fromItemData.created)
				if itemInfo["name"] == "radio" then
					TriggerClientEvent('Radio.Set', src, false)
				end
			end
		else
			QBCore.Functions.Notify(src, "Item doesn't exist??", "error")
		end
	end
end)

RegisterNetEvent('qb-inventory:server:SaveStashItems', function(stashId, items)
    local src = source
    if not Stashes[stashId] or Stashes[stashId].isOpen ~= src then
        TriggerEvent('qb-inventory:server:Log', 'exploit', 'Unauthorized Stash Save', '**'..GetPlayerName(src)..'** attempted to save stash without opening it: '..tostring(stashId), 'exploit')
        return
    end
    MySQL.insert('INSERT INTO stashitems (stash, items) VALUES (:stash, :items) ON DUPLICATE KEY UPDATE items = :items', {
        ['stash'] = stashId,
        ['items'] = json.encode(items)
    })
end)

RegisterNetEvent('inventory:server:snowball', function(action)
	if action == "add" then
		AddItem(source, "weapon_snowball")
	elseif action == "remove" then
		RemoveItem(source, "weapon_snowball")
	end
end)

--#endregion Events

--#region Callbacks

QBCore.Functions.CreateCallback('qb-inventory:server:GetStashItems', function(_, cb, stashId)
	cb(GetStashItems(stashId))
end)

QBCore.Functions.CreateCallback('inventory:server:GetCurrentDrops', function(_, cb)
	cb(Drops)
end)

--#endregion Callbacks

--#region Commands

QBCore.Commands.Add("resetinv", "Reset Inventory (Admin Only)", {{name="type", help="stash/trunk/glovebox"},{name="id/plate", help="ID of stash or license plate"}}, true, function(source, args)
	local invType = args[1]:lower()
	table.remove(args, 1)
	local invId = table.concat(args, " ")
	if invType and invId then
		if invType == "trunk" then
			if Trunks[invId] then
				Trunks[invId].isOpen = false
			end
		elseif invType == "glovebox" then
			if Gloveboxes[invId] then
				Gloveboxes[invId].isOpen = false
			end
		elseif invType == "stash" then
			if Stashes[invId] then
				Stashes[invId].isOpen = false
			end
		else
			QBCore.Functions.Notify(source,  "Not a valid type.", "error")
		end
	else
		QBCore.Functions.Notify(source,  "Arguments not filled out correctly..", "error")
	end
end, "admin")

QBCore.Commands.Add("saveme", "Save Inventroy (Admin Only)", {}, true, function(source, args)
	SaveInventory(source)
end, "admin")

QBCore.Commands.Add("rob", "Rob Player", {}, false, function(source, _)
	TriggerClientEvent("police:client:RobPlayer", source)
end)

QBCore.Commands.Add("giveitem", "Give An Item (Admin Only)", {{name="id", help="Player ID"},{name="item", help="Name of the item (not a label)"}, {name="amount", help="Amount of items"}}, false, function(source, args)
	local id = tonumber(args[1])
	local Player = QBCore.Functions.GetPlayer(id)
	local amount = tonumber(args[3]) or 1
	local itemData = QBCore.Shared.Items[tostring(args[2]):lower()]
	if Player then
			if itemData then
				-- check iteminfo
				local info = {}
				if itemData["name"] == "id_card" then
					info.citizenid = Player.PlayerData.citizenid
					info.firstname = Player.PlayerData.charinfo.firstname
					info.lastname = Player.PlayerData.charinfo.lastname
					info.birthdate = Player.PlayerData.charinfo.birthdate
					info.gender = Player.PlayerData.charinfo.gender
					info.nationality = Player.PlayerData.charinfo.nationality
				elseif itemData["name"] == "driver_license" then
					info.citizenid = Player.PlayerData.citizenid
					info.firstname = Player.PlayerData.charinfo.firstname
					info.lastname = Player.PlayerData.charinfo.lastname
					info.birthdate = Player.PlayerData.charinfo.birthdate
					info.gender = Player.PlayerData.charinfo.gender
					info.nationality = Player.PlayerData.charinfo.nationality
					info.type = "Class C Driver License"
				elseif itemData["name"] == "weaponlicense" then
					info.citizenid = Player.PlayerData.citizenid
					info.firstname = Player.PlayerData.charinfo.firstname
					info.lastname = Player.PlayerData.charinfo.lastname
					info.birthdate = Player.PlayerData.charinfo.birthdate
					info.gender = Player.PlayerData.charinfo.gender
					info.nationality = Player.PlayerData.charinfo.nationality
				elseif itemData["type"] == "weapon" then
					amount = 1
					info.serie = tostring(QBCore.Shared.RandomInt(2) .. QBCore.Shared.RandomStr(3) .. QBCore.Shared.RandomInt(1) .. QBCore.Shared.RandomStr(2) .. QBCore.Shared.RandomInt(3) .. QBCore.Shared.RandomStr(4))
					info.quality = 100
				elseif itemData["name"] == "harness" then
					info.uses = 20
				elseif itemData["name"] == "syphoningkit" then
					info.gasamount = 0
				elseif itemData["name"] == "jerrycan" then
					info.gasamount = 0
				elseif itemData["name"] == "lockpick" then
					info.quality = 80
				elseif itemData["name"] == "markedbills" then
					info.worth = math.random(5000, 10000)
				elseif itemData["name"] == "labkey" then
					info.lab = exports["qb-methlab"]:GenerateRandomLab()
				elseif itemData["name"] == "printerdocument" then
					info.url = "https://cdn.discordapp.com/attachments/870094209783308299/870104331142189126/Logo_-_Display_Picture_-_Stylized_-_Red.png"
				end

				if AddItem(id, itemData["name"], amount, false, info) then
					QBCore.Functions.Notify(source, "You Have Given " ..GetPlayerName(id).." "..amount.." "..itemData["name"].. "", "success")
				else
					QBCore.Functions.Notify(source,  "Can\'t give item!", "error")
				end
			else
				QBCore.Functions.Notify(source,  "Item Does Not Exist", "error")
			end
	else
		QBCore.Functions.Notify(source,  "Player Is Not Online", "error")
	end
end, "admin")

QBCore.Commands.Add("randomitems", "Give Random Items (God Only)", {}, false, function(source, _)
	local filteredItems = {}
	for k, v in pairs(QBCore.Shared.Items) do
		if QBCore.Shared.Items[k]["type"] ~= "weapon" then
			filteredItems[#filteredItems+1] = v
		end
	end
	for _ = 1, 10, 1 do
		local randitem = filteredItems[math.random(1, #filteredItems)]
		local amount = math.random(1, 10)
		if randitem["unique"] then
			amount = 1
		end
		if AddItem(source, randitem["name"], amount) then
			TriggerClientEvent('inventory:client:ItemBox', source, QBCore.Shared.Items[randitem["name"]], 'add')
            Wait(500)
		end
	end
end, "god")

QBCore.Commands.Add('clearinv', 'Clear Players Inventory (Admin Only)', { { name = 'id', help = 'Player ID' } }, false, function(source, args)
    local playerId = args[1] ~= '' and tonumber(args[1]) or source
    local Player = QBCore.Functions.GetPlayer(playerId)
    if Player then
        ClearInventory(playerId)
    else
        QBCore.Functions.Notify(source, "Player not online", 'error')
    end
end, 'admin')

RegisterNetEvent('inventory:server:toggleItem', function(give, item, amount, info)
	local src = source
    if give == 0 or give == false then
		if HasItem(src, item, amount or 1) then
			if RemoveItem(src, item, amount or 1) then
				TriggerClientEvent('inventory:client:ItemBox', source, QBCore.Shared.Items[item], "remove", amount or 1)
			end
		end
    else
        local Player = QBCore.Functions.GetPlayer(src)
        if Player and QBCore.Functions.HasPermission(src, 'admin') then
            if AddItem(src, item, amount or 1, nil, info) then
                TriggerClientEvent('inventory:client:ItemBox', source, QBCore.Shared.Items[item], "add", amount or 1)
            end
        else
            TriggerEvent('qb-inventory:server:Log', 'exploit', 'Unauthorized toggleItem Attempt', '**'..GetPlayerName(src)..'** attempted to spawn item via toggleItem: '..tostring(item), 'exploit')
        end
    end
end)

-- Item's
CreateUsableItem("id_card", function(source, item)
	local src = source
	local PlayerPed = GetPlayerPed(source)
	local PlayerCoords = GetEntityCoords(PlayerPed)
	for k, v in pairs(QBCore.Functions.GetPlayers()) do
		local TargetPed = GetPlayerPed(v)
		local dist = #(PlayerCoords - GetEntityCoords(TargetPed))
		if dist < 3.0 then
			local data = {
				['DOB'] = item.info.birthdate,
				['Name'] = item.info.firstname,
				['Surname'] = item.info.lastname,
				['Sex'] = item.info.gender,
				['Identifier'] = item.info.citizenid,
				['Nationality'] = item.info.nationality,
				['pref'] = "sex"
			}

			if item.info.gender == 0 then
				data = {
					['DOB'] = item.info.birthdate,
					['Name'] = item.info.firstname,
					['Surname'] = item.info.lastname,
					['Sex'] = "M",
					['Identifier'] = item.info.citizenid,
					['Nationality'] = item.info.nationality,
					['pref'] = "Male"
				}
			elseif item.info.gender == 1 then
				data = {
					['DOB'] = item.info.birthdate,
					['Name'] = item.info.firstname,
					['Surname'] = item.info.lastname,
					['Sex'] = "F",
					['Identifier'] = item.info.citizenid,
					['Nationality'] = item.info.nationality,
					['pref'] = "Female"
				}
			end

			TriggerClientEvent("chat:showCID", -1, data, src, 1)
		end
	end
end)

CreateUsableItem("driver_license", function(source, item)
	local src = source
	local PlayerPed = GetPlayerPed(source)
	local PlayerCoords = GetEntityCoords(PlayerPed)
	for k, v in pairs(QBCore.Functions.GetPlayers()) do
		local TargetPed = GetPlayerPed(v)
		local dist = #(PlayerCoords - GetEntityCoords(TargetPed))
		if dist < 3.0 then
			local data = {
				['DOB'] = item.info.birthdate,
				['Name'] = item.info.firstname,
				['Surname'] = item.info.lastname,
				['Sex'] = item.info.gender,
				['Identifier'] = item.info.citizenid,
				['Nationality'] = item.info.nationality,
				['pref'] = "sex"
			}

			if item.info.gender == 0 then
				data = {
					['DOB'] = item.info.birthdate,
					['Name'] = item.info.firstname,
					['Surname'] = item.info.lastname,
					['Sex'] = "M",
					['Identifier'] = item.info.citizenid,
					['Nationality'] = item.info.nationality,
					['pref'] = "Male"
				}
			elseif item.info.gender == 1 then
				data = {
					['DOB'] = item.info.birthdate,
					['Name'] = item.info.firstname,
					['Surname'] = item.info.lastname,
					['Sex'] = "F",
					['Identifier'] = item.info.citizenid,
					['Nationality'] = item.info.nationality,
					['pref'] = "Female"
				}
			end

			TriggerClientEvent("chat:showCID", -1, data, src, 2)
		end
	end
end)

CreateUsableItem("weaponlicense", function(source, item)
	local src = source
	local PlayerPed = GetPlayerPed(source)
	local PlayerCoords = GetEntityCoords(PlayerPed)
	for k, v in pairs(QBCore.Functions.GetPlayers()) do
		local TargetPed = GetPlayerPed(v)
		local dist = #(PlayerCoords - GetEntityCoords(TargetPed))
		if dist < 3.0 then
			local data = {
				['DOB'] = item.info.birthdate,
				['Name'] = item.info.firstname,
				['Surname'] = item.info.lastname,
				['Sex'] = item.info.gender,
				['Identifier'] = item.info.citizenid,
				['Nationality'] = item.info.nationality,
				['pref'] = "sex"
			}

			if item.info.gender == 0 then
				data = {
					['DOB'] = item.info.birthdate,
					['Name'] = item.info.firstname,
					['Surname'] = item.info.lastname,
					['Sex'] = "M",
					['Identifier'] = item.info.citizenid,
					['Nationality'] = item.info.nationality,
					['pref'] = "Male"
				}
			elseif item.info.gender == 1 then
				data = {
					['DOB'] = item.info.birthdate,
					['Name'] = item.info.firstname,
					['Surname'] = item.info.lastname,
					['Sex'] = "F",
					['Identifier'] = item.info.citizenid,
					['Nationality'] = item.info.nationality,
					['pref'] = "Female"
				}
			end

			TriggerClientEvent("chat:showCID", -1, data, src, 3)
		end
	end
end)

local function GetItemCountByName(source, item)
    local Player = QBCore.Functions.GetPlayer(source)
    item = tostring(item):lower()
    local count = 0
    for k,v in pairs(Player.PlayerData.items) do
        if v.name == item then
            count = count + v.amount
        end
    end
    return count
end
exports("GetItemCountByName", GetItemCountByName)

-- =========================================================================
-- NOPIXEL 5.0 CONTAINER BACKPACKS USABLE ITEMS
-- =========================================================================
for bagName, bagConfig in pairs(Config.BackpackItems or {}) do
    CreateUsableItem(bagName, function(source, item)
        local src = source
        local bagId = item.info and item.info.bagId
        if not bagId or bagId == "" then
            bagId = "BAG-" .. math.random(10000, 99999) .. string.upper(QBCore.Shared.RandomStr(3))
            item.info = item.info or {}
            item.info.bagId = bagId
            SetItemData(src, item.name, item.slot, item.info)
        end
        TriggerClientEvent("inventory:client:OpenBagStash", src, bagId, bagConfig)
    end)
end

-- =========================================================================
-- NOPIXEL 5.0 WEAPON ATTACHMENT STRIPPER & MODDING SYSTEM
-- =========================================================================

RegisterNetEvent('inventory:server:DetachAttachment', function(weaponSlot, attachmentItem)
    local src = source
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return end

    weaponSlot = tonumber(weaponSlot)
    if not weaponSlot then return end

    local weaponItem = Player.PlayerData.items[weaponSlot]
    if not weaponItem or not weaponItem.info or not weaponItem.info.attachments then
        return QBCore.Functions.Notify(src, Lang:t('error.no_attachments_installed'), 'error')
    end

    local foundIndex = nil
    local detachedData = nil
    for idx, att in pairs(weaponItem.info.attachments) do
        if type(att) == "table" and (att.item == attachmentItem or att.component == attachmentItem) then
            foundIndex = idx
            detachedData = att
            break
        elseif type(att) == "string" and att == attachmentItem then
            foundIndex = idx
            detachedData = { item = att }
            break
        end
    end

    if not foundIndex or not detachedData then
        return QBCore.Functions.Notify(src, Lang:t('error.no_attachments_installed'), 'error')
    end

    local itemToGive = detachedData.item or attachmentItem
    local itemInfo = QBCore.Shared.Items[itemToGive:lower()]
    if not itemInfo then
        itemToGive = attachmentItem
    end

    -- Check if player has space for the detached item
    local totalWeight = GetTotalWeight(Player.PlayerData.items)
    local addWeight = (itemInfo and itemInfo.weight) or 1000
    if (totalWeight + addWeight) > (Config.MaxInventoryWeight or 250000) then
        return QBCore.Functions.Notify(src, Lang:t('error.inventory_full'), 'error')
    end

    -- Remove from weapon attachments
    table.remove(weaponItem.info.attachments, foundIndex)
    SetItemData(src, weaponItem.name, weaponSlot, weaponItem.info)

    -- Give detached attachment back to player
    AddItem(src, itemToGive, 1)
    TriggerClientEvent('inventory:client:ItemBox', src, QBCore.Shared.Items[itemToGive:lower()] or { name = itemToGive, label = itemToGive }, 'add', 1)

    -- Notify & Log
    QBCore.Functions.Notify(src, Lang:t('success.attachment_detached', { attachment = (itemInfo and itemInfo.label) or itemToGive }), 'success')
    TriggerEvent('qb-inventory:server:Log', 'weapons', 'Attachment Detached', '**' .. GetPlayerName(src) .. '** detached **' .. itemToGive .. '** from **' .. weaponItem.label .. '**', 'weapons')
    TriggerClientEvent("inventory:client:UpdatePlayerInventory", src, false)
end)

RegisterNetEvent('inventory:server:AttachAttachment', function(weaponSlot, attachmentSlot)
    local src = source
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return end

    weaponSlot = tonumber(weaponSlot)
    attachmentSlot = tonumber(attachmentSlot)
    if not weaponSlot or not attachmentSlot then return end

    local weaponItem = Player.PlayerData.items[weaponSlot]
    local attachmentItem = Player.PlayerData.items[attachmentSlot]
    if not weaponItem or not attachmentItem then return end

    weaponItem.info = weaponItem.info or {}
    weaponItem.info.attachments = weaponItem.info.attachments or {}

    -- Check if already installed
    for _, att in pairs(weaponItem.info.attachments) do
        local itemName = type(att) == "table" and (att.item or att.name) or att
        if itemName == attachmentItem.name then
            return QBCore.Functions.Notify(src, Lang:t('error.attachment_already_installed'), 'error')
        end
    end

    local attLabel = attachmentItem.label or attachmentItem.name
    local attName = attachmentItem.name

    -- Remove attachment from inventory
    if RemoveItem(src, attName, 1, attachmentSlot) then
        table.insert(weaponItem.info.attachments, {
            item = attName,
            label = attLabel,
            component = attName
        })
        SetItemData(src, weaponItem.name, weaponSlot, weaponItem.info)
        TriggerClientEvent('inventory:client:ItemBox', src, QBCore.Shared.Items[attName] or { name = attName, label = attLabel }, 'remove', 1)
        QBCore.Functions.Notify(src, Lang:t('success.attachment_attached', { attachment = attLabel }), 'success')
        TriggerEvent('qb-inventory:server:Log', 'weapons', 'Attachment Attached', '**' .. GetPlayerName(src) .. '** mounted **' .. attName .. '** on **' .. weaponItem.label .. '**', 'weapons')
        TriggerClientEvent("inventory:client:UpdatePlayerInventory", src, false)
    end
end)

---Frisk Player (Tactical Pat-down without opening inventory)
RegisterNetEvent('inventory:server:FriskPlayer', function(targetId)
    local src = source
    local Player = QBCore.Functions.GetPlayer(src)
    targetId = tonumber(targetId)
    if not Player or not targetId or targetId == src then return end

    local OtherPlayer = QBCore.Functions.GetPlayer(targetId)
    if not OtherPlayer then
        return QBCore.Functions.Notify(src, Lang:t('error.player_not_found'), "error")
    end

    local searcherPed = GetPlayerPed(src)
    local targetPed = GetPlayerPed(targetId)
    local dist = #(GetEntityCoords(searcherPed) - GetEntityCoords(targetPed))
    local maxDist = (Config.Robbery and Config.Robbery.friskDistance) or 2.5
    if dist > maxDist then
        return QBCore.Functions.Notify(src, Lang:t('error.frisk_too_far'), "error")
    end

    -- Count weapons or heavy items in target's inventory
    local weaponCount = 0
    if OtherPlayer.PlayerData.items then
        for _, item in pairs(OtherPlayer.PlayerData.items) do
            if item and item.name then
                if item.type == "weapon" or string.find(item.name:lower(), "weapon_") or (IsLargeItem and IsLargeItem(item.name)) then
                    weaponCount = weaponCount + 1
                end
            end
        end
    end

    -- Notify target player that they are being patted down
    TriggerClientEvent('QBCore:Notify', targetId, Lang:t('info.being_frisked', { player = Player.PlayerData.charinfo.firstname .. " " .. Player.PlayerData.charinfo.lastname }), "primary")

    -- Notify frisking player
    if weaponCount > 0 then
        QBCore.Functions.Notify(src, Lang:t('info.frisk_found_weapons', { count = weaponCount }), "error")
    else
        QBCore.Functions.Notify(src, Lang:t('info.frisk_clean'), "success")
    end
end)

-- =========================================================================
-- NOPIXEL 5.0 ARMOR PLATE USABLE ITEM & INSERTION
-- =========================================================================
QBCore.Functions.CreateUseableItem("armor_plate", function(source, item)
    local src = source
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return end
    local ped = GetPlayerPed(src)
    local currentArmour = GetPedArmour(ped)
    if currentArmour >= 100 then
        return QBCore.Functions.Notify(src, Lang:t('error.plates_full'), 'error')
    end
    TriggerClientEvent("inventory:client:UseArmorPlate", src, item and item.slot)
end)

RegisterNetEvent('inventory:server:FinishArmorPlate', function(slot)
    local src = source
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return end

    local plateItem = nil
    if slot then
        plateItem = GetItemBySlot(src, tonumber(slot))
    end
    if not plateItem or plateItem.name ~= "armor_plate" then
        plateItem = GetItemByName(src, "armor_plate")
    end

    if not plateItem then
        return QBCore.Functions.Notify(src, Lang:t('error.no_armor_plates'), 'error')
    end

    local ped = GetPlayerPed(src)
    local currentArmour = GetPedArmour(ped)
    if currentArmour >= 100 then
        return QBCore.Functions.Notify(src, Lang:t('error.plates_full'), 'error')
    end

    if RemoveItem(src, "armor_plate", 1, plateItem.slot) then
        local newArmour = math.min(100, currentArmour + 50)
        SetPedArmour(ped, newArmour)
        Player.Functions.SetMetaData('armor', newArmour)

        -- Refresh equipped vest quality in inventory if present
        for _, it in pairs(Player.PlayerData.items) do
            if it and (it.name == "armor" or it.name == "heavyarmor") then
                if not it.info then it.info = {} end
                it.info.quality = math.min(100, (it.info.quality or 50) + 50)
                SetItemData(src, it.name, it.slot, it.info)
                break
            end
        end

        TriggerClientEvent('inventory:client:ItemBox', src, QBCore.Shared.Items["armor_plate"] or { name = "armor_plate", label = "Armor Plate" }, 'remove', 1)
        QBCore.Functions.Notify(src, Lang:t('success.plate_inserted'), 'success')
        TriggerClientEvent("inventory:client:UpdatePlayerInventory", src, false)
        TriggerEvent('qb-inventory:server:Log', 'weapons', 'Armor Plate Inserted', '**' .. GetPlayerName(src) .. '** inserted a ceramic armor plate. New Armour: **' .. newArmour .. '%**', 'weapons')
    end
end)

-- Standard QBCore Exports for third-party scripts (housing, target, shops, etc.)
exports('OpenInventory', function(source, name, id, other)
    TriggerEvent('inventory:server:OpenInventory', name, id, other)
end)

exports('OpenInventoryById', function(source, targetId)
    local target = tonumber(targetId)
    if target then
        TriggerEvent('inventory:server:OpenInventory', "otherplayer", target)
    end
end)
