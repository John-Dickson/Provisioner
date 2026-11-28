-- Provisioner: prices for the selected item, and buying it.
local _, ns = ...

local AH = C_AuctionHouse

local Buy = {}
ns.Buy = Buy

-- The selected item:
-- { id, key, tiers = { { unit, qty, total?, auctionID? } }, commodity, loading,
--   state = "idle" | "quoting" | "confirm" | "buying", quote, msg }
local cur

local function Sorts()
    return { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
end

local function Changed()
    ns.Fire("BUY_CHANGED")
end

-- Waiting for the house: a price that doesn't come, or one that runs out.
local PRICE_WAIT = 6 -- seconds for a price to come back
local QUOTE_TIME = 25 -- seconds a price holds, when the client doesn't say
local timer

local function StopTimer()
    if timer then
        timer:Cancel()
        timer = nil
    end
end

local function After(seconds, c, state, fn)
    StopTimer()
    timer = C_Timer.NewTimer(seconds, function()
        timer = nil
        if cur == c and c.state == state then
            fn(c)
        end
    end)
end

-- Keep the snapshot's cheapest price and amount in step with what the search found.
local function UpdateSnapshot(c)
    local item = ns.Scan.Find(c.id)
    if not item then
        return
    end
    local qty = 0
    for _, tier in ipairs(c.tiers) do
        qty = qty + tier.qty
    end
    item.qty = qty
    if c.tiers[1] then
        item.price = math.floor(c.tiers[1].unit + 0.5)
    end
    ns.FireSoon("ITEMS_CHANGED")
end

function Buy.Current()
    return cur
end

function Buy.Search()
    local c = cur
    if not c or not ns.ahOpen then
        return
    end
    c.loading = true
    Changed()
    ns.WhenReady("search", function()
        if cur == c then
            AH.SendSearchQuery(c.key, Sorts(), true)
        end
    end)
end

function Buy.Select(item)
    if cur and (cur.state == "quoting" or cur.state == "confirm") and cur.commodity then
        AH.CancelCommoditiesPurchase()
    end
    if not item then
        cur = nil
        Changed()
        return
    end
    cur = {
        id = item.id,
        key = AH.MakeItemKey(item.id, item.ilvl, item.sfx, item.pet),
        tiers = {},
        state = "idle",
        msg = "",
    }
    Buy.Search()
end

-- Total price for qty items, buying the cheapest first, and whether that many are for sale.
function Buy.Cost(qty)
    if not cur then
        return 0, false
    end
    local left, total = qty, 0
    for _, tier in ipairs(cur.tiers) do
        if left <= 0 then
            break
        end
        local take = math.min(left, tier.qty)
        total = total + take * tier.unit
        left = left - take
    end
    return total, left <= 0
end

-- The most you can buy without going over the price cap or your gold.
function Buy.MaxQty(cap)
    if not cur then
        return 0
    end
    if not cur.commodity then
        local tier = cur.tiers[1]
        if tier and (not cap or tier.unit <= cap) and tier.total <= GetMoney() then
            return tier.qty
        end
        return 0
    end
    local money, total, qty = GetMoney(), 0, 0
    for _, tier in ipairs(cur.tiers) do
        if cap and tier.unit > cap then
            break
        end
        local afford = math.floor((money - total) / tier.unit)
        local take = math.min(tier.qty, afford)
        qty = qty + take
        total = total + take * tier.unit
        if take < tier.qty then
            break
        end
    end
    return qty
end

-- First click: get a price from the server (or, for a single auction, show it).
function Buy.Purchase(qty)
    local c = cur
    if not c or c.state ~= "idle" or c.loading or not ns.ahOpen then
        return
    end
    if c.commodity then
        if not qty or qty <= 0 then
            return
        end
        -- Asking for a price needs a click on this client, so it can't wait for the
        -- house to be free; if the house is busy, the player clicks again.
        if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
            c.msg = "|cffffa040The auction house is busy; click again in a moment.|r"
            Changed()
            return
        end
        c.state = "quoting"
        c.quote = { qty = qty, expected = (Buy.Cost(qty)) }
        c.msg = ""
        if not pcall(AH.StartCommoditiesPurchase, c.id, qty) then
            c.state, c.quote = "idle", nil
            c.msg = "|cffff4040Couldn't ask for a price. Click again.|r"
        else
            After(PRICE_WAIT, c, "quoting", function()
                c.state, c.quote = "idle", nil
                c.msg = "|cffffa040No price came back. Click again.|r"
                Changed()
            end)
        end
    else
        local tier = c.tiers[1]
        if not tier then
            return
        end
        c.state = "confirm"
        c.quote = { qty = tier.qty, total = tier.total, unit = tier.unit, auctionID = tier.auctionID }
        c.msg = ""
    end
    Changed()
end

-- Second click: buy at the price shown.
function Buy.Confirm()
    local c = cur
    if not c or c.state ~= "confirm" or not ns.ahOpen then
        return
    end
    StopTimer()
    c.state = "buying"
    if c.commodity then
        AH.ConfirmCommoditiesPurchase(c.id, c.quote.qty)
    else
        AH.PlaceBid(c.quote.auctionID, c.quote.total)
    end
    Changed()
end

function Buy.Cancel()
    local c = cur
    if not c or (c.state ~= "quoting" and c.state ~= "confirm") then
        return
    end
    StopTimer()
    if c.commodity then
        AH.CancelCommoditiesPurchase()
    end
    c.state = "idle"
    c.quote = nil
    Changed()
end

-- The game blocked a call: give up waiting for it.
function Buy.Blocked()
    local c = cur
    if c and c.state == "quoting" then
        StopTimer()
        c.state, c.quote = "idle", nil
        c.msg = "|cffff4040The game wants a click for that. Click again.|r"
        Changed()
    end
end

local function Done(message)
    StopTimer()
    local c = cur
    c.state = "idle"
    c.quote = nil
    c.msg = message
    Buy.Search()
end

---------------------------------------------------------------------------
-- Search results
---------------------------------------------------------------------------
ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, itemID)
    local c = cur
    if not c or c.id ~= itemID then
        return
    end
    local tiers = {}
    for i = 1, AH.GetNumCommoditySearchResults(itemID) or 0 do
        local r = AH.GetCommoditySearchResultInfo(itemID, i)
        if r then
            local qty = (r.quantity or 0) - (r.numOwnerItems or 0)
            if qty > 0 then
                tiers[#tiers + 1] = { unit = r.unitPrice, qty = qty }
            end
        end
    end
    c.commodity = true
    c.tiers = tiers
    c.loading = false
    UpdateSnapshot(c)
    Changed()
end)

ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(_, itemKey)
    local c = cur
    if not c or not itemKey or itemKey.itemID ~= c.id then
        return
    end
    local tiers = {}
    for i = 1, AH.GetNumItemSearchResults(itemKey) or 0 do
        local r = AH.GetItemSearchResultInfo(itemKey, i)
        if r and r.buyoutAmount and not r.containsOwnerItem then
            local qty = math.max(r.quantity or 1, 1)
            tiers[#tiers + 1] = {
                unit = r.buyoutAmount / qty,
                qty = qty,
                total = r.buyoutAmount,
                auctionID = r.auctionID,
            }
        end
    end
    table.sort(tiers, function(a, b)
        return a.unit < b.unit
    end)
    c.commodity = false
    c.tiers = tiers
    c.loading = false
    UpdateSnapshot(c)
    Changed()
end)

---------------------------------------------------------------------------
-- Buying
---------------------------------------------------------------------------
ns.On("COMMODITY_PRICE_UPDATED", function(_, unitPrice, totalPrice)
    local c = cur
    if not c or c.state ~= "quoting" then
        return
    end
    c.state = "confirm"
    c.quote.unit = unitPrice
    c.quote.total = totalPrice
    -- A price holds for a short while; after that it has to be asked for again.
    local left = AH.GetQuoteDurationRemaining and AH.GetQuoteDurationRemaining()
    After(left and left > 0 and left or QUOTE_TIME, c, "confirm", function()
        c.state, c.quote = "idle", nil
        c.msg = "|cffffa040The price ran out. Click to get it again.|r"
        Changed()
    end)
    Changed()
end)

ns.On("COMMODITY_PRICE_UNAVAILABLE", function()
    if cur and cur.state == "quoting" then
        Done("|cffff4040That many are no longer for sale.|r")
    end
end)

ns.On("COMMODITY_PURCHASE_SUCCEEDED", function()
    if cur and cur.state == "buying" then
        ns.Fire("BOUGHT", cur.id, cur.quote.qty)
        Done("|cff40ff40Bought " .. cur.quote.qty .. ".|r")
    end
end)

ns.On("COMMODITY_PURCHASE_FAILED", function()
    if cur and cur.state == "buying" then
        Done("|cffff4040The purchase failed.|r")
    end
end)

ns.On("AUCTION_HOUSE_PURCHASE_COMPLETED", function()
    if cur and cur.state == "buying" and not cur.commodity then
        ns.Fire("BOUGHT", cur.id, cur.quote.qty)
        Done("|cff40ff40Bought " .. cur.quote.qty .. ".|r")
    end
end)

ns.On("AUCTION_HOUSE_SHOW_ERROR", function()
    if cur and cur.state == "buying" then
        Done("|cffff4040The purchase failed.|r")
    end
end)

ns.Listen("AH_CLOSED", function()
    StopTimer()
    cur = nil
end)
