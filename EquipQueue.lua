local _, ns = ...;
local Lib = ns.TechnikhighkneeLibInventory;
if not Lib then return end

local Queue = {};
Queue.__index = Queue;

local events = {
    "PLAYER_REGEN_ENABLED",
    "PLAYER_EQUIPMENT_CHANGED",
    "BAG_UPDATE_DELAYED",
    "ITEM_LOCK_CHANGED",
    "CURSOR_CHANGED",
    "PLAYER_ALIVE",
    "PLAYER_UNGHOST"
};

local unitEvents = {
    "UNIT_SPELLCAST_STOP",
    "UNIT_SPELLCAST_CHANNEL_STOP",
    "UNIT_SPELLCAST_INTERRUPTED",
    "UNIT_SPELLCAST_FAILED"
};

local retry = {
    combat = true,
    casting = true,
    ["cursor-busy"] = true,
    ["inventory-locked"] = true,
    ["item-locked"] = true,
    dead = true
};

function Lib:CreateEquipQueue(onChanged, onError)
    local queue = setmetatable({
        inventory = self,
        pending = {},
        listening = false,
        onChanged = onChanged,
        onError = onError
    }, Queue);

    queue.frame = CreateFrame("Frame");

    queue.frame:SetScript("OnEvent", function()
        queue:Schedule();
    end);

    return queue;
end

function Queue:HasWork()
    return self.active ~= nil or next(self.pending) ~= nil;
end

function Queue:UpdateEvents()
    local listening = not self.destroyed and self:HasWork();
    if self.listening == listening then return end

    self.listening = listening;

    if listening then
        for _, event in ipairs(events) do
            self.frame:RegisterEvent(event);
        end

        for _, event in ipairs(unitEvents) do
            self.frame:RegisterUnitEvent(event, "player");
        end
    else
        self.frame:UnregisterAllEvents();

        if self.scheduled then
            self.scheduled:Cancel();
            self.scheduled = nil;
        end
    end
end

function Queue:Changed()
    self:UpdateEvents();

    if self.onChanged then
        self.onChanged();
    end
end

function Queue:Schedule()
    if self.destroyed or self.scheduled or not self:HasWork() then
        return;
    end

    self.scheduled = C_Timer.NewTimer(0, function()
        self.scheduled = nil;

        if not self.destroyed and self:HasWork() then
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

    self:UpdateEvents();
    self.frame:SetScript("OnEvent", nil);

    if self.timeout then
        self.timeout:Cancel();
        self.timeout = nil;
    end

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
    if self.pending[request.slot] ~= request then
        self:UpdateEvents();
        return;
    end

    self.pending[request.slot] = nil;
    self:Changed();

    if reason and self.onError then
        self.onError(reason, request);
    end
end

function Queue:Begin(request)
    self.active = request;

    self.timeout = C_Timer.NewTimer(3, function()
        self.timeout = nil;
        request.timedOut = true;
        self:Schedule();
    end);

    self:Schedule();
end

function Queue:Complete(reason)
    local request = self.active;
    self.active = nil;

    if self.timeout then
        self.timeout:Cancel();
        self.timeout = nil;
    end

    self:Finish(request, reason);
end

function Queue:Process()
    if self.active then
        local request = self.active;

        if self.inventory:GetEquippedGUID(request.slot) == request.guid then
            self:Complete();

        elseif request.timedOut then
            self:Complete("equip-failed");

        else
            return;
        end
    end

    if self.destroyed or not self.inventory:CanEquip() then return end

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
                    self:Begin(request);
                    return;
                end

                if not retry[reason] then
                    self:Finish(request, reason);
                end
            end
        end
    end
end
