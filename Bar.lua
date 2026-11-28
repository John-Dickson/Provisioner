-- Provisioner: the "Missing buffs" bar. One button per buff you lack, using the best
-- item in your bags for it. Clicking a button uses the item.
local _, ns = ...

local Bar = {}
ns.Bar = Bar

local E -- ns.Effects

local BUTTON = 36
local GAP = 4
local MAX_BUTTONS = 12

local frame
local buttons = {}
local pending = false
local queued = false
local lastCycle = 0
local RefreshSoon -- defined near the end

-- The role to plan for when the Role dropdown says "Any role".
local CLASS_ROLE = {
    WARRIOR = "melee",
    ROGUE = "melee",
    HUNTER = "ranged",
    MAGE = "spell",
    WARLOCK = "spell",
    PRIEST = "healer",
}

local function Role()
    local role = ns.char.role
    if role and role ~= "any" then
        return role
    end
    local _, class = UnitClass("player")
    return CLASS_ROLE[class]
end

---------------------------------------------------------------------------
-- Automatic role from class and talents
---------------------------------------------------------------------------
-- Role for the talent tree with the most points. Feral counts as tank.
local TREE_ROLE = {
    ["Arms"] = "melee",
    ["Fury"] = "melee",
    ["Protection"] = "tank",
    ["Holy"] = "healer",
    ["Discipline"] = "healer",
    ["Restoration"] = "healer",
    ["Shadow"] = "spell",
    ["Balance"] = "spell",
    ["Elemental"] = "spell",
    ["Feral"] = "tank",
    ["Feral Combat"] = "tank",
    ["Enhancement"] = "melee",
    ["Retribution"] = "melee",
}

-- Before any talents: what each class most likely levels as.
local LEVELING_ROLE = {
    WARRIOR = "melee",
    ROGUE = "melee",
    HUNTER = "ranged",
    MAGE = "spell",
    WARLOCK = "spell",
    PRIEST = "healer",
    PALADIN = "melee",
    SHAMAN = "melee",
    DRUID = "melee",
}

local function MainTree()
    if not GetNumTalentTabs or not GetTalentTabInfo then
        return nil
    end
    local bestName, bestPoints = nil, 0
    for i = 1, GetNumTalentTabs() or 0 do
        local r = { GetTalentTabInfo(i) }
        -- Newer clients: id, name, description, icon, points. Older: name, icon, points.
        local name, points
        if type(r[5]) == "number" then
            name, points = r[2], r[5]
        else
            name, points = r[1], r[3]
        end
        if type(points) == "number" and points > bestPoints then
            bestName, bestPoints = name, points
        end
    end
    return bestName
end

function Bar.AutoRole()
    local _, class = UnitClass("player")
    local tree = MainTree()
    if class == "ROGUE" or class == "HUNTER" or class == "MAGE" or class == "WARLOCK" then
        return LEVELING_ROLE[class]
    end
    return (tree and TREE_ROLE[tree]) or LEVELING_ROLE[class] or "any"
end

-- Set the role from talents, unless the player picked one themselves.
function Bar.UpdateAutoRole()
    if not ns.char or ns.char.roleManual then
        return
    end
    local role = Bar.AutoRole()
    if role ~= ns.char.role then
        ns.char.role = role
        RefreshSoon()
        ns.FireSoon("ITEMS_CHANGED")
    end
end

-- Called when the player picks a role in a menu. "auto" goes back to automatic.
function Bar.SetRole(role)
    if role == "auto" then
        ns.char.roleManual = false
        ns.char.role = Bar.AutoRole()
    else
        ns.char.roleManual = true
        ns.char.role = role
    end
    Bar.Refresh()
    ns.FireSoon("ITEMS_CHANGED")
    ns.Fire("BAR_SETTINGS")
end

function Bar.RoleLabel()
    local label = "Any role"
    for _, r in ipairs(ns.Effects.ROLES) do
        if r.key == (ns.char.role or "any") then
            label = r.label
        end
    end
    if not ns.char.roleManual then
        label = label .. " (auto)"
    end
    return label
end

---------------------------------------------------------------------------
-- What you have, and what is already active
---------------------------------------------------------------------------
local function BagItems()
    local out = {}
    local getSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, getSlots(bag) or 0 do
            local id, count
            if C_Container and C_Container.GetContainerItemInfo then
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info then
                    id, count = info.itemID, info.stackCount
                end
            else
                local _, c, _, _, _, _, _, _, _, itemID = GetContainerItemInfo(bag, slot)
                id, count = itemID, c
            end
            if id then
                out[id] = (out[id] or 0) + (count or 1)
            end
        end
    end
    return out
end

local function PlayerAuras()
    local names, ids = {}, {}
    for i = 1, 40 do
        local name, spellID
        if C_UnitAuras and C_UnitAuras.GetBuffDataByIndex then
            local data = C_UnitAuras.GetBuffDataByIndex("player", i)
            if not data then
                break
            end
            name, spellID = data.name, data.spellId
        else
            local n, _, _, _, _, _, _, _, _, sid = UnitBuff("player", i)
            if not n then
                break
            end
            name, spellID = n, sid
        end
        if name then
            names[name] = true
        end
        if spellID then
            ids[spellID] = true
        end
    end
    return names, ids
end

-- Slots already filled by an active buff.
local function ActiveSlots()
    local active = {}
    local ok, names, ids = pcall(PlayerAuras)
    if not ok then
        return active
    end
    if names["Well Fed"] then
        active.wellfed = true
    end
    if GetWeaponEnchantInfo and GetWeaponEnchantInfo() then
        active.weapon = true -- the main hand already has a stone or oil on it
    end
    for _, e in pairs(ns.db.effects) do
        if e.spellID and ids[e.spellID] then
            local key = E.BuffSlot(e) or E.ShortBuffSlot(e)
            if key then
                active[key] = true
            end
        end
    end
    return active
end

---------------------------------------------------------------------------
-- Choosing the items
---------------------------------------------------------------------------
-- How good an item is for the role: the position of its most important stat in the
-- role's list (lower is better), then the amount.
local function Rank(e, list)
    for i, section in ipairs(list) do
        local value = E.SectionValue(e, section)
        if value > 0 then
            return i, value
        end
    end
    return nil
end

local function SectionKeys()
    local keys = {}
    for _, section in ipairs(E.SECTIONS) do
        keys[#keys + 1] = section.key
    end
    return keys
end

-- The missing slots, each with its candidates best first.
function Bar.Compute()
    E = ns.Effects
    local list = E.RoleList(Role() or "any") or SectionKeys()
    local level = UnitLevel("player")
    local active = ActiveSlots()
    local slots, order = {}, {}
    for id, count in pairs(BagItems()) do
        local e = E.Get(id)
        if e and (e.req or 0) <= level and not E.Blocked(id) and not ns.char.hidden[id] then
            local key, label, slotOrder = E.BuffSlot(e)
            if key and not active[key] then
                local rank, value = Rank(e, list)
                local fav = ns.char.favs and ns.char.favs[id] == true
                -- A favourite always counts, even when none of its stats is in the role.
                if not rank and fav then
                    rank, value = #list + 1, E.MainValue(e)
                end
                if rank then
                    local slot = slots[key]
                    if not slot then
                        slot = { key = key, label = label, order = slotOrder, items = {} }
                        slots[key] = slot
                        order[#order + 1] = slot
                    end
                    slot.items[#slot.items + 1] =
                        { id = id, e = e, count = count, rank = rank, value = value, fav = fav }
                end
            end
        end
    end
    for _, slot in ipairs(order) do
        table.sort(slot.items, function(a, b)
            if a.fav ~= b.fav then
                return a.fav -- favourites first
            end
            if a.rank ~= b.rank then
                return a.rank < b.rank
            end
            if a.value ~= b.value then
                return a.value > b.value
            end
            return a.e.name < b.e.name
        end)
        slot.pick = 1
        local chosen = ns.char.slotChoice[slot.key]
        for i, item in ipairs(slot.items) do
            if item.id == chosen then
                slot.pick = i
            end
        end
    end
    table.sort(order, function(a, b)
        if a.order ~= b.order then
            return a.order < b.order
        end
        return a.label < b.label
    end)
    return order
end

-- Print why an item is or isn't on the bar (/prov why <item>).
function Bar.Explain(itemID)
    E = ns.Effects
    local say = ns.Print
    local e = E.Get(itemID)
    if not e then
        say("item " .. itemID .. " is still loading; try again in a moment.")
        return
    end
    local name = e.name
    if e.partial then
        say(name .. ": its tooltip had no \"Use:\" text when read, so no effect is known yet.")
        return
    end
    local count = BagItems()[itemID]
    if not count then
        say(name .. " is not in your bags.")
    end
    local key, label = E.BuffSlot(e)
    if not key then
        local minutes = E.DurationMinutes(e)
        if minutes and minutes < 10 then
            say(name .. " lasts under 10 minutes, so it counts as a combat item, not a buff.")
        else
            say(name .. " (" .. E.CategoryLabel(e.cat) .. ") is not a lasting buff the bar tracks.")
        end
        return
    end
    say(name .. " fills the slot \"" .. label .. "\": " .. E.Summary(e))
    if (e.req or 0) > UnitLevel("player") then
        say("You need level " .. e.req .. ".")
    end
    local reason = E.Blocked(itemID)
    if reason then
        say("You can't use it: " .. reason)
    end
    if ns.char.hidden[itemID] then
        say("You hid it on this character. Tick Show hidden in the Provisions tab to bring it back.")
    end
    if ActiveSlots()[key] then
        say("That buff is already active, so the slot is not shown.")
    end
    local list = E.RoleList(Role() or "any") or SectionKeys()
    if ns.char.favs and ns.char.favs[itemID] then
        say("It is a favourite, so it comes first in its slot unless you picked another with right-click.")
    elseif not Rank(e, list) then
        say("None of its stats is in your role (" .. (Role() or "any") .. ").")
    end
end

---------------------------------------------------------------------------
-- The frame
---------------------------------------------------------------------------
local function SavePosition()
    local point, _, relativePoint, x, y = frame:GetPoint()
    ns.char.barPoint = { point, relativePoint, x, y }
end

local function ShowTitleMenu(owner)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        local roleMenu = root:CreateButton("Role: " .. Bar.RoleLabel())
        roleMenu:CreateRadio("Automatic (from talents)", function()
            return not ns.char.roleManual
        end, function()
            Bar.SetRole("auto")
        end)
        for _, r in ipairs(ns.Effects.ROLES) do
            roleMenu:CreateRadio(r.label, function()
                return ns.char.roleManual and (ns.char.role or "any") == r.key
            end, function()
                Bar.SetRole(r.key)
            end)
        end
        root:CreateButton(ns.char.barLocked and "Unlock position" or "Lock position", function()
            ns.char.barLocked = not ns.char.barLocked
        end)
        root:CreateButton("Hide the bar (/prov bar shows it)", function()
            ns.char.buffBar = false
            Bar.Refresh()
        end)
    end)
end

local function OnButtonEnter(self)
    local slot = self.slot
    if not slot then
        return
    end
    local item = slot.items[slot.pick]
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetItemByID(item.id)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Missing: " .. slot.label, 1, 0.82, 0)
    if #slot.items > 1 then
        GameTooltip:AddLine("Other choices in your bags:", 0.8, 0.8, 0.8)
        for i, other in ipairs(slot.items) do
            if i ~= slot.pick then
                local mark = other.fav and " |cffffd100(favourite)|r" or ""
                GameTooltip:AddLine("  " .. other.e.name .. mark .. "  " .. E.Summary(other.e), 1, 1, 1)
            end
        end
        GameTooltip:AddLine("Right-click for the next choice.", 0.6, 0.6, 0.6)
    end
    GameTooltip:AddLine("Click to use.", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function Cycle(self)
    local slot = self.slot
    if not slot or #slot.items < 2 or InCombatLockdown() then
        return
    end
    local nextPick = slot.pick % #slot.items + 1
    ns.char.slotChoice[slot.key] = slot.items[nextPick].id
    Bar.Refresh()
    if GameTooltip:GetOwner() == self then
        OnButtonEnter(self)
    end
end

local function MakeButton(i)
    local b = CreateFrame("Button", "ProvisionerBuffButton" .. i, frame, "SecureActionButtonTemplate")
    b:SetSize(BUTTON, BUTTON)
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("type1", "item")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b.more = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.more:SetPoint("TOPRIGHT", -2, -2)
    b:HookScript("OnClick", function(self, button)
        if button == "RightButton" and GetTime() - lastCycle > 0.25 then
            lastCycle = GetTime()
            Cycle(self)
        end
    end)
    b:SetScript("OnEnter", OnButtonEnter)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:Hide()
    return b
end

local function Create()
    if frame then
        return
    end
    frame = CreateFrame("Frame", "ProvisionerBuffBar", UIParent)
    frame:SetSize(BUTTON, BUTTON + 16)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    local p = ns.char.barPoint
    if p then
        frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, -180)
    end

    local handle = CreateFrame("Button", nil, frame)
    handle:SetPoint("TOPLEFT")
    handle:SetPoint("TOPRIGHT")
    handle:SetHeight(14)
    handle:RegisterForDrag("LeftButton")
    handle:RegisterForClicks("RightButtonUp")
    handle.text = handle:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    handle.text:SetPoint("LEFT", 2, 0)
    handle.text:SetText("Missing buffs")
    handle:SetScript("OnDragStart", function()
        if not ns.char.barLocked and not InCombatLockdown() then
            frame:StartMoving()
        end
    end)
    handle:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        SavePosition()
    end)
    handle:SetScript("OnClick", ShowTitleMenu)
    handle:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Missing buffs")
        GameTooltip:AddLine("Buffs you don't have, with the best item for each in your bags.", 1, 1, 1, true)
        GameTooltip:AddLine("Drag to move. Right-click to change role, lock or hide.", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    handle:SetScript("OnLeave", GameTooltip_Hide)

    for i = 1, MAX_BUTTONS do
        buttons[i] = MakeButton(i)
        buttons[i]:SetPoint("TOPLEFT", frame, "TOPLEFT", (i - 1) * (BUTTON + GAP), -16)
    end
end

-- Rebuild the bar. Buttons that use items can't change during combat, so that waits.
function Bar.Refresh()
    if not ns.char then
        return
    end
    if InCombatLockdown() then
        pending = true
        return
    end
    pending = false
    if not ns.char.buffBar then
        if frame then
            frame:Hide()
        end
        return
    end
    Create()
    local slots = Bar.Compute()
    local shown = 0
    for i = 1, MAX_BUTTONS do
        local b = buttons[i]
        local slot = slots[i]
        b.slot = slot
        if slot then
            local item = slot.items[slot.pick]
            b:SetAttribute("item", "item:" .. item.id)
            b.icon:SetTexture(item.e.icon)
            b.count:SetText(item.count > 1 and item.count or "")
            b.more:SetText(#slot.items > 1 and ("+" .. (#slot.items - 1)) or "")
            b:Show()
            shown = shown + 1
        else
            b:SetAttribute("item", nil)
            b:Hide()
        end
    end
    frame:SetWidth(math.max(shown, 3) * (BUTTON + GAP))
    frame:SetShown(shown > 0)
end

function RefreshSoon()
    if queued then
        return
    end
    queued = true
    C_Timer.After(0.3, function()
        queued = false
        Bar.Refresh()
    end)
end

ns.Listen("LOADED", function()
    if ns.char.buffBar == nil then
        ns.char.buffBar = true
    end
    ns.char.slotChoice = ns.char.slotChoice or {}
    if ns.char.roleManual == nil then
        -- A role picked before automatic roles existed counts as the player's choice.
        ns.char.roleManual = (ns.char.role or "any") ~= "any"
    end
end)

local function UpdateRoleSoon()
    C_Timer.After(1, Bar.UpdateAutoRole)
end
ns.On("PLAYER_ENTERING_WORLD", UpdateRoleSoon)
ns.On("CHARACTER_POINTS_CHANGED", UpdateRoleSoon)
ns.On("PLAYER_TALENT_UPDATE", UpdateRoleSoon)
ns.On("ACTIVE_TALENT_GROUP_CHANGED", UpdateRoleSoon)

ns.On("PLAYER_ENTERING_WORLD", RefreshSoon)
ns.On("BAG_UPDATE_DELAYED", RefreshSoon)
ns.On("PLAYER_EQUIPMENT_CHANGED", RefreshSoon)
ns.On("PLAYER_LEVEL_UP", RefreshSoon)
ns.On("UNIT_AURA", function(_, unit)
    if unit == "player" then
        RefreshSoon()
    end
end)
ns.On("UNIT_INVENTORY_CHANGED", function(_, unit)
    if unit == "player" then
        RefreshSoon() -- also fires when a stone or oil wears off
    end
end)
ns.On("PLAYER_REGEN_ENABLED", function()
    if pending then
        RefreshSoon()
    end
end)
ns.Listen("ITEMS_CHANGED", RefreshSoon)
ns.Listen("BAR_SETTINGS", RefreshSoon)
C_Timer.NewTicker(30, function()
    if not InCombatLockdown() then
        RefreshSoon()
    end
end)
