local _, ns = ...;
local Lib = ns.TechnikhighkneeLibInventory;
if not Lib then return end

LibStub("AceEvent-3.0"):Embed(Lib);

Lib.callbacks = Lib.callbacks
    or LibStub("CallbackHandler-1.0"):New(Lib);

Lib.cache = nil;

function Lib:ReadItem(bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot);
    if not info or not info.itemID then return end

    local _, _, _, equipLocation, icon =
        C_Item.GetItemInfoInstant(info.itemID);

    return {
        id = info.itemID,
        guid = C_Item.GetItemGUID(
            ItemLocation:CreateFromBagAndSlot(bag, slot)
        ),
        link = info.hyperlink,
        icon = info.iconFileID or icon,
        quality = info.quality,
        count = info.stackCount,
        equipLocation = equipLocation,
        locked = info.isLocked,
        bag = bag,
        slot = slot
    };
end

function Lib:Invalidate()
    self.cache = nil;
    self.callbacks:Fire("InventoryChanged");
end

function Lib:Query(predicate)
    if not self.cache then
        self.cache = {};

        for bag = 0, 4 do
            for slot = 1, C_Container.GetContainerNumSlots(bag) do
                local item = self:ReadItem(bag, slot);

                if item then
                    self.cache[#self.cache + 1] = item;
                end
            end
        end
    end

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

function Lib:FindByGUID(guid)
    if not guid then return end

    local location = C_Item.GetItemLocation(guid);
    if not location or not location:IsBagAndSlot() then return end

    local bag, slot = location:GetBagAndSlot();
    if bag < 0 or bag > 4 then return end

    local item = self:ReadItem(bag, slot);

    if item and item.guid == guid then
        return item;
    end
end

function Lib:GetEquippedGUID(slot)
    if not GetInventoryItemID("player", slot) then return end

    return C_Item.GetItemGUID(
        ItemLocation:CreateFromEquipmentSlot(slot)
    );
end

function Lib:GetEquippedCooldown(slot)
    return GetInventoryItemCooldown("player", slot);
end

function Lib:GetCooldown(item)
    local current = item.guid and self:FindByGUID(item.guid);
    if not current then return 0, 0, 0 end

    return C_Container.GetContainerItemCooldown(
        current.bag, current.slot
    );
end

for _, event in ipairs({
    "BAG_UPDATE_DELAYED",
    "PLAYER_ENTERING_WORLD",
    "PLAYER_EQUIPMENT_CHANGED",
    "PLAYER_REGEN_ENABLED"
}) do
    Lib:RegisterEvent(event, "Invalidate");
end
