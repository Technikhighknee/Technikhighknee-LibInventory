local Lib = LibStub:NewLibrary("Technikhighknee-LibInventory", 1)
if not Lib then return end

LibStub("AceEvent-3.0"):Embed(Lib);

Lib.callbacks = Lib.callbacks
    or LibStub("CallbackHandler-1.0"):New(Lib);

function Lib:Invalidate()
    self.cache = nil;
    self.callbacks:Fire("InventoryChanged");
end

local function Scan()
    local items = {}

    for bag = 0, 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(
                bag, slot
            );

            if info and info.itemID then
                local _, _, _, equipLocation, icon =
                    C_Item.GetItemInfoInstant(info.itemID);
                
                items[#items + 1] = {
                    id = info.itemID,
                    link = info.hyperlink,
                    icon = info.iconFileID or icon,
                    quality = info.quality,
                    count = info.stackCount,
                    equipLocation = equipLocation,
                    bag = bag,
                    slot = slot
                };
            end
        end
    end

    return items;
end

function Lib:Query(predicate)
    if InCombatLockdown() then
        return {};
    end

    self.cache = self.cache or Scan();

    local result = {};

    for _, item in ipairs(self.cache) do 
        local copy = {};

        for key, value in pairs(item) do
            copy[key] = value;
        end

        if not predicate or predicate(copy) then
            result[#result + 1] = copy;
        end
    end

    return result;
end

function Lib:Equip(item, targetSlot)
    if InCombatLockdown() then
        return false, "combat";
    end

    if GetCursorInfo() then
        return false, "cursor-busy";
    end

    local current = C_Container.GetContainerItemInfo(
        item.bag, item.slot
    );

    if not current
        or current.itemID ~= item.id
        or (item.link and current.hyperlink ~= item.link)
    then
        self:Invalidate();

        return false, "item-moved";
    end

    if current.isLocked then
        return false, "item-locked";
    end

    C_Item.EquipItemByName(
        current.hyperlink or current.itemID,
        targetSlot
    );

    self:Invalidate();
    
    return true;
end

for _, event in ipairs({
    "BAG_UPDATE_DELAYED",
    "PLAYER_ENTERING_WORLD",
    "PLAYER_EQUIPMENT_CHANGED",
    "PLAYER_REGEN_ENABLED"
}) do
    Lib:RegisterEvent(event, "Invalidate");
end
