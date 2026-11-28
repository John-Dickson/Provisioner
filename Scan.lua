-- Provisioner: one auction house browse search for every consumable, saved as a snapshot.
local _, ns = ...

local AH = C_AuctionHouse

local Scan = {}
ns.Scan = Scan

local CONSUMABLE_CLASS = (Enum.ItemClass and Enum.ItemClass.Consumable) or 0
local TIMEOUT = 30 -- seconds without an answer before the scan gives up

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

local function Query()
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
        itemClassFilters = { { classID = CONSUMABLE_CLASS } },
    }
end

local function Finish(results, complete, problem)
    if not run then
        return
    end
    local items = {}
    for _, result in ipairs(results or {}) do
        local key = result.itemKey
        if key and key.itemID and (result.totalQuantity or 0) > 0 then
            items[#items + 1] = {
                id = key.itemID,
                ilvl = key.itemLevel or 0,
                sfx = key.itemSuffix or 0,
                pet = key.battlePetSpeciesID or 0,
                price = result.minPrice or 0,
                qty = result.totalQuantity or 0,
            }
        end
    end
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

local function Collect()
    if not run or not run.sent then
        return
    end
    local results = AH.GetBrowseResults() or {}
    run.count = #results
    run.heard = GetTime()
    if AH.HasFullBrowseResults() then
        Finish(results, true)
        return
    end
    ns.Fire("SCAN_CHANGED")
    if run.count > (run.askedAt or 0) then
        run.askedAt = run.count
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
    run = { started = GetTime(), heard = GetTime(), count = 0 }
    local current = run
    ns.Fire("SCAN_CHANGED")
    ns.WhenReady("browse", function()
        if run ~= current then
            return
        end
        run.sent = true
        run.heard = GetTime()
        AH.SendBrowseQuery(Query())
    end)
    local ticker
    ticker = C_Timer.NewTicker(1, function()
        if run ~= current then
            ticker:Cancel()
        elseif GetTime() - run.heard > TIMEOUT then
            ticker:Cancel()
            Finish(run.sent and AH.GetBrowseResults() or {}, false, "the auction house stopped answering, so the list may be incomplete.")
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

ns.On("AUCTION_HOUSE_BROWSE_FAILURE", function()
    if run and run.sent then
        Finish(AH.GetBrowseResults() or {}, false, "the auction house search failed, so the list may be incomplete.")
    end
end)

ns.Listen("AH_CLOSED", function()
    if run then
        run = nil
        ns.Fire("SCAN_CHANGED")
    end
end)
