-- Provisioner: shared namespace, events, internal messages, saved settings and helpers.
local addonName, ns = ...

ns.ADDON = addonName
ns.TITLE = "Provisioner"

---------------------------------------------------------------------------
-- Game events
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local eventHandlers = {}

-- Call fn(event, ...) whenever the game fires this event.
function ns.On(event, fn)
    local list = eventHandlers[event]
    if not list then
        -- Some events don't exist in every game client; skip those quietly.
        if not pcall(eventFrame.RegisterEvent, eventFrame, event) then
            return
        end
        list = {}
        eventHandlers[event] = list
    end
    list[#list + 1] = fn
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = eventHandlers[event]
    if not list then
        return
    end
    for i = 1, #list do
        xpcall(list[i], geterrorhandler(), event, ...)
    end
end)

---------------------------------------------------------------------------
-- Internal messages between the files of this addon
---------------------------------------------------------------------------
local listeners = {}
local soon = {}

function ns.Listen(message, fn)
    listeners[message] = listeners[message] or {}
    table.insert(listeners[message], fn)
end

function ns.Fire(message, ...)
    local list = listeners[message]
    if not list then
        return
    end
    for i = 1, #list do
        xpcall(list[i], geterrorhandler(), ...)
    end
end

-- Fire a message once, a moment from now, however many times this is called meanwhile.
function ns.FireSoon(message)
    if soon[message] then
        return
    end
    soon[message] = true
    C_Timer.After(0.2, function()
        soon[message] = nil
        ns.Fire(message)
    end)
end

---------------------------------------------------------------------------
-- Saved settings
---------------------------------------------------------------------------
local ACCOUNT_DEFAULTS = {
    effects = {}, -- itemID -> what the item does, read from its tooltip
    effectsVersion = 0,
    autoScan = true, -- scan when the tab opens and the last scan is old
    autoScanMinutes = 10,
}

local CHAR_DEFAULTS = {
    snapshot = nil, -- last scan: { time = ..., items = { ... } }
    usable = true, -- only items this character can use now
    wellFed = false, -- only food that gives a Well Fed buff
    group = true, -- group the list by stat
    bestValue = true, -- per stat, only the best item of each kind (cheapest on ties)
    capOn = false, -- limit the price per item
    cap = 0,
    cats = {}, -- ticked types; none ticked means all
    stat = "any",
    role = "any", -- limits the stats to one role's
    sortKey = "effect",
    sortDesc = true,
    collapsed = {},
    hidden = {}, -- itemID -> true: hidden with a right-click
    showHidden = false,
    favs = {}, -- itemID -> true: favourites on this character
    favsOnly = false, -- list only the favourites
    keep = 0, -- how many of an item to hold; buying fills up to this (0 = off)
    keepItem = {}, -- itemID -> amount: per-item override of keep
    keepBank = true, -- count the bank as well as the bags
}

local function ApplyDefaults(target, defaults)
    for key, value in pairs(defaults) do
        if target[key] == nil then
            if type(value) == "table" then
                target[key] = {}
            else
                target[key] = value
            end
        end
    end
end

ns.On("ADDON_LOADED", function(_, name)
    if name ~= addonName then
        return
    end
    ProvisionerDB = ProvisionerDB or {}
    ProvisionerCharDB = ProvisionerCharDB or {}
    ApplyDefaults(ProvisionerDB, ACCOUNT_DEFAULTS)
    -- Grouping became the default after characters had already saved it as off:
    -- switch it on once for them too.
    if ProvisionerCharDB.groupDefaultSet == nil then
        ProvisionerCharDB.group = true
        ProvisionerCharDB.groupDefaultSet = true
    end
    ApplyDefaults(ProvisionerCharDB, CHAR_DEFAULTS)
    ns.db = ProvisionerDB
    ns.char = ProvisionerCharDB
    if ns.db.effectsVersion ~= ns.Effects.VERSION then
        ns.db.effects = {}
        ns.db.effectsVersion = ns.Effects.VERSION
    end
    ns.Fire("LOADED")
end)

---------------------------------------------------------------------------
-- Auction house open/closed, and its message throttle
---------------------------------------------------------------------------
ns.ahOpen = false

local pending = {}
local pendingOrder = {}
local pumpTicker

local function Ready()
    return ns.ahOpen and C_AuctionHouse.IsThrottledMessageSystemReady()
end

local function Pump()
    while #pendingOrder > 0 and Ready() do
        local key = table.remove(pendingOrder, 1)
        local fn = pending[key]
        pending[key] = nil
        if fn then
            fn()
        end
    end
end

-- Run fn now if the auction house accepts a request, otherwise as soon as it does.
-- A second call with the same key before then replaces the first.
function ns.WhenReady(key, fn)
    if #pendingOrder == 0 and Ready() then
        fn()
        return
    end
    if not pending[key] then
        pendingOrder[#pendingOrder + 1] = key
    end
    pending[key] = fn
end

ns.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", Pump)

ns.On("AUCTION_HOUSE_SHOW", function()
    ns.ahOpen = true
    if not pumpTicker then
        pumpTicker = C_Timer.NewTicker(0.5, Pump)
    end
    ns.Fire("AH_OPEN")
end)

ns.On("AUCTION_HOUSE_CLOSED", function()
    ns.ahOpen = false
    wipe(pending)
    wipe(pendingOrder)
    if pumpTicker then
        pumpTicker:Cancel()
        pumpTicker = nil
    end
    ns.Fire("AH_CLOSED")
end)

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
function ns.Money(copper)
    copper = math.floor((copper or 0) + 0.5)
    if GetMoneyString then
        return GetMoneyString(copper, true)
    end
    return GetCoinTextureString(copper)
end

function ns.Print(text)
    print("|cff66bbffProvisioner|r: " .. text)
end

function ns.ItemInfo(itemID)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    return getInfo(itemID)
end

---------------------------------------------------------------------------
-- Slash command
---------------------------------------------------------------------------
SLASH_PROVISIONER1 = "/provisioner"
SLASH_PROVISIONER2 = "/prov"
SlashCmdList.PROVISIONER = function(msg)
    msg = (msg or ""):match("^%s*(.-)%s*$")
    local why = msg:match("^[Ww][Hh][Yy]%s+(.+)$")
    msg = msg:lower()
    if why then
        local id = tonumber(why:match("item:(%d+)") or why:match("^(%d+)$") or "")
        if not id then
            local _, link = ns.ItemInfo(why)
            id = link and tonumber(link:match("item:(%d+)"))
        end
        if id then
            ns.Bar.Explain(id)
        else
            ns.Print("shift-click the item into the command, e.g. /prov why [Elixir of Minor Strength]")
        end
    elseif msg == "reread" then
        wipe(ns.db.effects)
        ns.Effects.ResetSession()
        ns.Print("Item effects will be read again from the tooltips.")
        ns.FireSoon("ITEMS_CHANGED")
    elseif msg == "unhide" then
        local n = 0
        for _ in pairs(ns.char.hidden) do
            n = n + 1
        end
        wipe(ns.char.hidden)
        ns.Print("Showing " .. n .. " hidden item(s) again.")
        ns.FireSoon("ITEMS_CHANGED")
    elseif msg == "bar" then
        ns.char.buffBar = not ns.char.buffBar
        ns.Print("Missing buffs bar: " .. (ns.char.buffBar and "on" or "off"))
        ns.Bar.Refresh()
    elseif msg:match("^keep") then
        local n = tonumber(msg:match("^keep%s+(%d+)$") or "")
        if n then
            ns.char.keep = n
            ns.Print(n > 0 and ("Buying now fills up to " .. n .. " of an item, unless you set its own amount.")
                or "Keep amount off: the quantity starts at 1.")
            ns.Fire("KEEP_CHANGED")
        else
            ns.Print("Keep amount: " .. (ns.char.keep or 0) .. ". Set it with /prov keep <number> (0 = off).")
        end
    elseif msg == "autoscan" then
        ns.db.autoScan = not ns.db.autoScan
        ns.Print("Scan when the tab opens: " .. (ns.db.autoScan and "on" or "off"))
    else
        ns.Print("open the Provisions tab at the auction house.")
        ns.Print("/prov bar - show or hide the Missing buffs bar")
        ns.Print("/prov why <item> - say why an item is or isn't on the bar")
        ns.Print("/prov autoscan - turn scanning when the tab opens on or off")
        ns.Print("/prov reread - read every item's effects again")
        ns.Print("/prov unhide - show every item you hid on this character")
        ns.Print("/prov keep <number> - how many of an item to hold; buying fills up to it (0 = off)")
    end
end
