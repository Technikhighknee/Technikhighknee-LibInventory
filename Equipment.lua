local _, ns = ...;
local Lib = ns.TechnikhighkneeLibInventory;
if not Lib then return end

function Lib:CanEquip(slot)
    if InCombatLockdown() then
        return false, "combat";
    end

    if UnitCastingInfo("player") or UnitChannelInfo("player") then
        return false, "casting";
    end

    if GetCursorInfo() or SpellIsTargeting() then
        return false, "cursor-busy";
    end

    if UnitIsDeadOrGhost("player") then
        return false, "dead";
    end

    if slot and IsInventoryItemLocked(slot) then
        return false, "inventory-locked";
    end

    return true;
end

function Lib:Equip(item, targetSlot)
    local ok, reason = self:CanEquip(targetSlot);
    if not ok then return false, reason end

    local current;

    if item.guid then
        current = self:FindByGUID(item.guid);
    else
        current = self:ReadItem(item.bag, item.slot);

        if current and (current.id ~= item.id
            or (item.link and current.link ~= item.link)) then
            current = nil;
        end
    end

    if not current then return false, "item-moved" end
    if current.locked then return false, "item-locked" end

    C_Container.PickupContainerItem(
        current.bag, current.slot
    );

    if not CursorHasItem() then
        return false, "pickup-failed";
    end

    PickupInventoryItem(targetSlot);

    if CursorHasItem() then
        ClearCursor();
    end

    self:Invalidate();

    return true;
end

function Lib:Swap(first, second)
    if first == second then return true end

    local ok, reason = self:CanEquip(first);
    if not ok then return false, reason end

    ok, reason = self:CanEquip(second);
    if not ok then return false, reason end

    if not GetInventoryItemID("player", first) then
        first, second = second, first;
    end

    if not GetInventoryItemID("player", first) then
        return true;
    end

    local guid = self:GetEquippedGUID(first);

    PickupInventoryItem(first);

    if not CursorHasItem() then
        return false, "pickup-failed";
    end

    PickupInventoryItem(second);

    local held = CursorHasItem();

    if held then
        ClearCursor();
    end

    self:Invalidate();

    if held and self:GetEquippedGUID(second) ~= guid then
        return false, "swap-failed";
    end

    return true;
end
