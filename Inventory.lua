local Lib = LibStub:NewLibrary("Technikhighknee-LibInventory", 2);
if not Lib then return end

LibStub("AceEvent-3.0"):Embed(Lib);

Lib.callbacks = Lib.callbacks
    or LibStub("CallbackHandler-1.0"):New(Lib);

Lib.cache = nil;

local Queue = {};
Queue.__index = Queue;

local function ReadItem(bag, slot)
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
                local item = ReadItem(bag, slot);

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

    local item = ReadItem(bag, slot);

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

local function CanEquip(slot)
    if InCombatLockdown() then
        return false, "combat";
    end

    if GetCursorInfo() or SpellIsTargeting() then
        return false, "cursor-busy";
    end

    if UnitIsDeadOrGhost("player") then
        return false, "dead";
    end

    if IsInventoryItemLocked(slot) then
        return false, "item-locked";
    end

    return true;
end

function Lib:Equip(item, targetSlot)
    local ok, reason = CanEquip(targetSlot);
    if not ok then return false, reason end

    local current;

    if item.guid then
        current = self:FindByGUID(item.guid);
    else
        current = ReadItem(item.bag, item.slot);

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

    local ok, reason = CanEquip(first);
    if not ok then return false, reason end

    ok, reason = CanEquip(second);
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

function Lib:CreateEquipQueue(onChanged, onError)
    local queue = setmetatable({
        inventory = self,
        pending = {},
        onChanged = onChanged,
        onError = onError
    }, Queue);

    local frame = CreateFrame("Frame");
    queue.frame = frame;

    for _, event in ipairs({
        "PLAYER_REGEN_ENABLED",
        "PLAYER_EQUIPMENT_CHANGED",
        "BAG_UPDATE_DELAYED",
        "ITEM_LOCK_CHANGED",
        "CURSOR_CHANGED",
        "PLAYER_ALIVE",
        "PLAYER_UNGHOST"
    }) do
        frame:RegisterEvent(event);
    end

    frame:SetScript("OnEvent", function()
        queue:Schedule();
    end);

    return queue;
end

function Queue:Changed()
    if self.onChanged then
        self.onChanged();
    end
end

function Queue:Schedule()
    if self.destroyed or self.scheduled then return end

    self.scheduled = true;

    C_Timer.After(0, function()
        self.scheduled = false;

        if not self.destroyed then
            self:Process();
        end
    end);
end

function Queue:GetPending(slot)
    return self.pending[slot];
end

function Queue:IsBusy()
    return self.active ~= nil;
end

function Queue:Cancel(slot)
    self.pending[slot] = nil;
    self:Changed();
end

function Queue:Clear()
    self.pending = {};
    self:Changed();
end

function Queue:Destroy()
    self.destroyed = true;

    self.frame:UnregisterAllEvents();
    self.frame:SetScript("OnEvent", nil);

    self.pending = {};
    self.active = nil;
end

function Queue:Equip(item, slot)
    if self.destroyed then
        return false, "queue-destroyed";
    end

    if not item.guid then
        return false, "missing-guid";
    end

    if self.active
        and self.active.guid == item.guid
        and self.active.slot ~= slot
    then
        return false, "equip-in-progress";
    end

    for otherSlot, pending in pairs(self.pending) do
        if pending.guid == item.guid and otherSlot ~= slot then
            self.pending[otherSlot] = nil;
        end
    end

    self.pending[slot] = {
        guid = item.guid,
        link = item.link,
        slot = slot
    };

    self:Changed();
    self:Schedule();

    return true;
end

function Queue:Finish(request, reason)
    if self.pending[request.slot] ~= request then return end

    self.pending[request.slot] = nil;
    self:Changed();

    if reason and self.onError then
        self.onError(reason, request);
    end
end

function Queue:Process()
    if self.active then
        local request = self.active;

        if self.inventory:GetEquippedGUID(request.slot) == request.guid then
            self.active = nil;
            self:Finish(request);

        elseif GetTime() >= request.deadline then
            self.active = nil;
            self:Finish(request, "equip-failed");

        else
            return;
        end
    end

    if InCombatLockdown()
        or GetCursorInfo()
        or SpellIsTargeting()
        or UnitIsDeadOrGhost("player")
    then
        return;
    end

    for slot, request in pairs(self.pending) do
        if self.inventory:GetEquippedGUID(slot) == request.guid then
            self:Finish(request);

        else
            local item = self.inventory:FindByGUID(request.guid);

            if not item then
                self:Finish(request, "item-moved");

            else
                local ok, reason = self.inventory:Equip(item, slot);

                if ok then
                    self.active = request;
                    request.deadline = GetTime() + 3;

                    self:Schedule();

                    C_Timer.After(3, function()
                        self:Schedule();
                    end);

                    return;
                end

                if reason ~= "combat"
                    and reason ~= "item-locked"
                    and reason ~= "cursor-busy"
                    and reason ~= "dead"
                then
                    self:Finish(request, reason);
                end
            end
        end
    end
end

for _, event in ipairs({
    "BAG_UPDATE_DELAYED",
    "PLAYER_ENTERING_WORLD",
    "PLAYER_EQUIPMENT_CHANGED",
    "PLAYER_REGEN_ENABLED"
}) do
    Lib:RegisterEvent(event, "Invalidate");
end
