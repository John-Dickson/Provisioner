-- Provisioner: auction house browse searches for every consumable, saved as a snapshot.
local _, ns = ...

local AH = C_AuctionHouse

local Scan = {}
ns.Scan = Scan

local CONSUMABLE_CLASS = (Enum.ItemClass and Enum.ItemClass.Consumable) or 0
local TRADEGOODS_CLASS = (Enum.ItemClass and Enum.ItemClass.Tradegoods) or 7
local TIMEOUT = 30 -- seconds without an answer before the scan gives up

-- The item classes searched, one after the other. This client files some consumables
-- under Trade Goods (Lesser Mana Oil, Lesser Wizard Oil), so that is searched too, and
-- only its items with a "Use:" effect are kept.
local CLASSES = { CONSUMABLE_CLASS, TRADEGOODS_CLASS }

local run -- the scan in progress, or nil
local index, indexedFor -- itemID -> snapshot entry

local QUALITIES = {
    "PoorQuality",
    "CommonQuality",
    "UncommonQuality",
    "RareQuality",
    "EpicQuality",
    "LegendaryQuality",
    "ArtifactQuality",
}

local function Query(classID)
    local filter = Enum.AuctionHouseFilter
    local filters = {}
    for _, name in ipairs(QUALITIES) do
        if filter[name] then
            filters[#filters + 1] = filter[name]
        end
    end
    local order = Enum.AuctionHouseSortOrder
    return {
        searchString = "",
        sorts = {
            { sortOrder = order.Price, reverseSort = false },
            { sortOrder = order.Name, reverseSort = false },
        },
        filters = filters,
        itemClassFilters = { { classID = classID } },
    }
end

-- A Trade Goods item the client already knows has no "Use:" effect: a plain reagent.
-- Items it hasn't loaded yet are kept, and the list hides them once read.
local function NoUse(itemID)
    if not (C_Item.IsItemDataCachedByID and C_Item.IsItemDataCachedByID(itemID)) or not C_Item.GetItemSpell then
        return false
    end
    local _, spellID = C_Item.GetItemSpell(itemID)
    return spellID == nil
end

-- Copy one search's results into the scan, so later searches can't change them.
local function Keep(results, classID)
    local fromTradeGoods = classID ~= CONSUMABLE_CLASS
    for _, result in ipairs(results or {}) do
        local key = result.itemKey
        if key and key.itemID and (result.totalQuantity or 0) > 0
            and not (fromTradeGoods and NoUse(key.itemID)) then
            run.items[#run.items + 1] = {
                id = key.itemID,
                ilvl = key.itemLevel or 0,
                sfx = key.itemSuffix or 0,
                pet = key.battlePetSpeciesID or 0,
                price = result.minPrice or 0,
                qty = result.totalQuantity or 0,
                tg = fromTradeGoods or nil,
            }
        end
    end
end

local function Finish(complete, problem)
    if not run then
        return
    end
    local items = run.items
    if #items > 0 or complete then
        ns.char.snapshot = { time = time(), items = items, complete = complete }
    end
    run = nil
    for _, item in ipairs(items) do
        ns.Effects.Get(item.id) -- start loading item details now
    end
    if problem then
        ns.Print(problem)
    end
    ns.Fire("SCAN_CHANGED")
    ns.FireSoon("ITEMS_CHANGED")
end

local function Send(current)
    ns.WhenReady("browse", function()
        if run ~= current then
            return
        end
        run.sent = true
        run.heard = GetTime()
        AH.SendBrowseQuery(Query(CLASSES[run.phase]))
    end)
end

-- One class is fully listed: start the next, or save the snapshot after the last.
local function PhaseDone(results)
    Keep(results, CLASSES[run.phase])
    if run.phase < #CLASSES then
        run.phase = run.phase + 1
        run.before = #run.items
        run.count = run.before
        run.sent = false
        run.askedAt = nil
        ns.Fire("SCAN_CHANGED")
        Send(run)
    else
        Finish(true)
    end
end

local function Collect()
    if not run or not run.sent then
        return
    end
    local results = AH.GetBrowseResults() or {}
    run.count = run.before + #results
    run.heard = GetTime()
    if AH.HasFullBrowseResults() then
        PhaseDone(results)
        return
    end
    ns.Fire("SCAN_CHANGED")
    if #results > (run.askedAt or 0) then
        run.askedAt = #results
        local current = run
        ns.WhenReady("browse-more", function()
            if run == current then
                AH.RequestMoreBrowseResults()
            end
        end)
    end
end

function Scan.Start()
    if run or not ns.ahOpen then
        return
    end
    run = { started = GetTime(), heard = GetTime(), count = 0, before = 0, phase = 1, items = {} }
    local current = run
    ns.Fire("SCAN_CHANGED")
    Send(current)
    local ticker
    ticker = C_Timer.NewTicker(1, function()
        if run ~= current then
            ticker:Cancel()
        elseif GetTime() - run.heard > TIMEOUT then
            ticker:Cancel()
            if run.sent then
                Keep(AH.GetBrowseResults(), CLASSES[run.phase])
            end
            Finish(false, "the auction house stopped answering, so the list may be incomplete.")
        end
    end)
end

function Scan.IsRunning()
    return run ~= nil
end

function Scan.Count()
    return run and run.count or 0
end

function Scan.Snapshot()
    return ns.char and ns.char.snapshot
end

-- The snapshot entry for an item, or nil.
function Scan.Find(itemID)
    local snapshot = Scan.Snapshot()
    if not snapshot then
        return nil
    end
    if indexedFor ~= snapshot then
        index = {}
        for _, item in ipairs(snapshot.items) do
            index[item.id] = item
        end
        indexedFor = snapshot
    end
    return index[itemID]
end

ns.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", Collect)
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", Collect)
