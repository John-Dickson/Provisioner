-- Provisioner: the "Provisions" tab at the auction house.
local _, ns = ...

local UI = {}
ns.UI = UI

local E -- ns.Effects, set when the frame is built

local ROW_H = 20
local SIDE_ROW_H = 18
local SIDEBAR_W = 150
local DETAIL_W = 214
local LADDER_ROWS = 8
local TOP_H = 28
local QUESTION_MARK = "Interface\\Icons\\INV_Misc_QuestionMark"
local HIGHLIGHT = "Interface\\QuestFrame\\UI-QuestTitleHighlight"

-- List columns to the right of the item name, which takes the remaining width.
local COLUMNS = {
    { key = "effect", label = "Effect", width = 112, justify = "LEFT", desc = true },
    { key = "req", label = "Lvl", width = 28, justify = "CENTER" },
    { key = "price", label = "Price", width = 92, justify = "RIGHT" },
    { key = "qty", label = "Avail", width = 44, justify = "RIGHT", desc = true },
}
local NAME_RIGHT
do
    local right = -6
    for i = #COLUMNS, 1, -1 do
        local col = COLUMNS[i]
        col.left = right - col.width
        right = col.left - 4
    end
    NAME_RIGHT = right
end

local selectedID -- itemID shown in the details panel
local searchText = ""

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function Label(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function QualityColor(quality)
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality or 1]
    if c then
        return c.r, c.g, c.b
    end
    return 1, 1, 1
end

-- The star for favourites: the auction house's own one, or a raid-target star.
local STAR_ATLAS = "auctionhouse-icon-favorite"
local STAR_FILE = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local hasStarAtlas

local function StarAtlas()
    if hasStarAtlas == nil then
        hasStarAtlas = (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(STAR_ATLAS)) and true or false
    end
    return hasStarAtlas
end

local function SetStarArt(tex)
    if StarAtlas() then
        tex:SetAtlas(STAR_ATLAS)
    else
        tex:SetTexture(STAR_FILE)
    end
end

-- A lit star, or a faded grey one.
local function ShowStar(tex, on)
    tex:SetDesaturated(not on)
    tex:SetAlpha(on and 1 or 0.35)
end

local function StarMarkup(size)
    if StarAtlas() and CreateAtlasMarkup then
        return CreateAtlasMarkup(STAR_ATLAS, size, size)
    end
    return "|T" .. STAR_FILE .. ":" .. size .. "|t"
end

local function Cap()
    if ns.char.capOn and (ns.char.cap or 0) > 0 then
        return ns.char.cap
    end
    return nil
end

-- How many of an item to hold: its own amount, or the default (0 = off).
local function KeepTarget(itemID)
    return ns.char.keepItem[itemID] or ns.char.keep or 0
end

-- Items bought this session that may not be in the bags yet (they can come by mail):
-- itemID -> { base = count when first bought, qty = bought since }.
local incoming = {}

local function Have(itemID)
    local count = (C_Item and C_Item.GetItemCount) or GetItemCount
    local n = count(itemID, ns.char.keepBank and true or false) or 0
    local inc = incoming[itemID]
    if inc then
        if n >= inc.base + inc.qty then
            incoming[itemID] = nil -- it has arrived
        else
            n = inc.base + inc.qty
        end
    end
    return n
end

-- The quantity to start with: enough to reach the keep amount, or 1 when it is off.
local function SuggestedQty(itemID)
    local target = KeepTarget(itemID)
    if target <= 0 then
        return 1
    end
    return math.max(target - Have(itemID), 0)
end

local function Ago(seconds)
    if seconds < 90 then
        return "just now"
    elseif seconds < 3600 then
        return math.floor(seconds / 60 + 0.5) .. " min ago"
    elseif seconds < 86400 then
        return math.floor(seconds / 3600 + 0.5) .. " h ago"
    end
    return math.floor(seconds / 86400 + 0.5) .. " days ago"
end

local function MakeScroll(parent, rowHeight, init)
    local box = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
    local bar = CreateFrame("EventFrame", nil, parent, "WowTrimScrollBar")
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(rowHeight)
    view:SetElementInitializer("Button", init)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    return box, bar
end

local function SetData(box, list)
    local retain = ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition
    box:SetDataProvider(CreateDataProvider(list), retain)
end

local function Check(parent, text, onClick)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    local fs = cb.Text or cb.text
    if fs then
        fs:SetText(text)
        fs:SetFontObject("GameFontHighlightSmall")
    end
    cb:SetScript("OnClick", function(self)
        onClick(self:GetChecked() and true or false)
    end)
    return cb
end

---------------------------------------------------------------------------
-- Building the list
---------------------------------------------------------------------------
local function PassesBase(item, e, level, cap)
    if (item.qty or 0) <= 0 or e.junk then
        return false
    end
    -- From the Trade Goods search: only items that work like a consumable.
    if item.tg and (e.cat == "other" or e.use == "") then
        return false
    end
    if ns.char.favsOnly then
        if not ns.char.favs[item.id] then
            return false
        end
    elseif ns.char.hidden[item.id] and not ns.char.showHidden then
        return false
    end
    if searchText ~= "" and not e.name:lower():find(searchText, 1, true) then
        return false
    end
    if cap and item.price > cap then
        return false
    end
    if ns.char.usable then
        if (e.req or 0) > level or E.Blocked(item.id) then
            return false
        end
    end
    if ns.char.wellFed and not e.wellFed then
        return false
    end
    return true
end

local roleSet -- sections of the chosen role, or nil; set at the start of Build

local function InRole(key)
    return not roleSet or roleSet[key] == true
end

local function PassesStat(e, stat)
    if stat ~= "any" then
        return E.SectionValue(e, stat) > 0
    end
    if not roleSet then
        return true
    end
    for key in pairs(roleSet) do
        if E.SectionValue(e, key) > 0 then
            return true
        end
    end
    return false
end

local function SortValue(row, key, focus)
    local e, item = row.e, row.item
    if key == "name" then
        return e.name
    elseif key == "req" then
        return e.req or 0
    elseif key == "price" then
        return item.price
    elseif key == "qty" then
        return item.qty
    end
    if focus and focus ~= "any" and focus ~= "nostat" then
        return E.SectionValue(e, focus)
    end
    return E.MainValue(e)
end

-- Favourites are pinned to the top of their section. With subgroup, rows of the same
-- subgroup (sharpening stones, wizard oils) stay together.
local function SortRows(rows, focus, subgroup)
    local key, desc = ns.char.sortKey, ns.char.sortDesc
    local favs = ns.char.favs
    if subgroup then
        for _, row in ipairs(rows) do
            row.sub = subgroup(row)
        end
    end
    table.sort(rows, function(a, b)
        local fa, fb = favs[a.item.id] == true, favs[b.item.id] == true
        if fa ~= fb then
            return fa
        end
        if subgroup and a.sub ~= b.sub then
            return a.sub < b.sub
        end
        local va, vb = SortValue(a, key, focus), SortValue(b, key, focus)
        if va ~= vb then
            if desc then
                return va > vb
            end
            return va < vb
        end
        if a.item.price ~= b.item.price then
            return a.item.price < b.item.price
        end
        return a.e.name < b.e.name
    end)
end

-- Buffs of different kinds stack, so "best value" keeps the best of each kind.
-- Food, drink and food & drink share one Well Fed buff, so they count as one kind.
-- Items with a drawback, or that only work against one enemy type, are kept as their
-- own kind, so they show next to the best normal item rather than replacing it.
local function Kind(e, statKey)
    local kind = e.cat
    if kind == "drink" or kind == "fooddrink" then
        kind = "food"
    end
    -- Food or drink whose buff is not Well Fed (Rumsey Rum, Raptor Punch) stacks with it.
    if kind == "food" and not e.wellFed and E.HasAnyStat(e) then
        kind = "foodbuff"
    end
    if e.drawback then
        kind = kind .. ":drawback"
    end
    -- A 2 minute elixir does not replace an hour-long one of the same stat.
    if E.IsShortBuff(e) then
        kind = kind .. ":short"
    end
    -- Only the stats that are limited ("in Westfall", "vs Demons") count apart.
    local limit = e.limited and e.limited[statKey]
    if limit then
        kind = kind .. ":" .. limit
    end
    -- Items that restore health and mana together (Rejuvenation) are dearer than a plain
    -- health or mana item, so they count apart in those two sections.
    if (statKey == "hp" or statKey == "mp") and e.hp and e.mp then
        kind = kind .. ":both"
    end
    -- Protection potions share one section, but a fire one is no use against frost.
    if e.school then
        kind = kind .. ":" .. e.school
    end
    return kind
end

-- For one stat, keep only the item of each kind with the biggest bonus, and the
-- cheapest of those when several give the same.
local function BestForStat(rows, statKey, out, seen)
    local best = {}
    for _, row in ipairs(rows) do
        local value = E.StatValue(row.e, statKey)
        -- A character without mana (warrior, rogue) has no use for health-and-mana items.
        if statKey == "hp" and row.e.mp and roleSet and not roleSet.mp then
            value = 0
        end
        if value > 0 then
            local kind = Kind(row.e, statKey)
            local top = best[kind]
            if not top or value > top.value or (value == top.value and row.item.price < top.row.item.price) then
                best[kind] = { value = value, row = row }
            end
        end
    end
    for _, top in pairs(best) do
        if not seen[top.row] then
            seen[top.row] = true
            out[#out + 1] = top.row
        end
    end
end

-- The best rows for a section. A merged section (Resistance, Movement) keeps the best
-- for each of its stats, so the best fire and the best frost resistance both stay.
-- "Other effects" items do such different things that they are all kept.
local function BestRows(rows, key)
    local out, seen = {}, {}
    if E.OWN_SECTION[key] then
        for _, row in ipairs(rows) do
            if row.e.cat == key then
                out[#out + 1] = row
            end
        end
        return out
    end
    if key == "nostat" then
        for _, row in ipairs(rows) do
            if E.IsOther(row.e) and row.e.cat ~= "alcohol" then
                out[#out + 1] = row
            end
        end
        return out
    end
    local section = E.SectionInfo(key)
    for _, member in ipairs(section and section.members or { key }) do
        BestForStat(rows, member, out, seen)
    end
    return out
end

-- Temporary weapon enhancements: the best for each stat of the role (best sharpening
-- stone, best wizard oil, best mana oil), and every one with no stat (Shadow Oil).
local function BestWeaponRows(rows)
    local out, seen = {}, {}
    for _, s in ipairs(E.SECTIONS) do
        if InRole(s.key) then
            for _, row in ipairs(BestRows(rows, s.key)) do
                if not seen[row] then
                    seen[row] = true
                    out[#out + 1] = row
                end
            end
        end
    end
    for _, row in ipairs(rows) do
        if not seen[row] and not E.HasAnyStat(row.e) then
            out[#out + 1] = row
        end
    end
    return out
end

-- Order of the kinds in the weapon group: the position of the item's first stat in
-- the section list, so stones sort with stones and oils with oils.
local function WeaponKind(row)
    for i, s in ipairs(E.SECTIONS) do
        if E.SectionValue(row.e, s.key) > 0 then
            return i
        end
    end
    return #E.SECTIONS + 1
end

-- Best value keeps the favourites too, so a better or cheaper item shows next to a
-- favourite instead of replacing it.
local function WithFavourites(best, all)
    local seen = {}
    for _, row in ipairs(best) do
        seen[row.item.id] = true
    end
    for _, row in ipairs(all) do
        if ns.char.favs[row.item.id] and not seen[row.item.id] then
            seen[row.item.id] = true
            best[#best + 1] = row
        end
    end
    return best
end

-- Work out the sidebar counts and the rows of the list.
local function Build()
    local snapshot = ns.Scan.Snapshot()
    local items = snapshot and snapshot.items or {}
    local level = UnitLevel("player")
    local cap = Cap()
    -- Favourites are picked by hand, so the role and Best value don't thin them out.
    local favsOnly = ns.char.favsOnly
    local bestValue = ns.char.bestValue and not favsOnly
    roleSet = not favsOnly and E.RoleSections(ns.char.role) or nil
    if ns.char.stat ~= "any" and (not E.SectionInfo(ns.char.stat) or not InRole(ns.char.stat)) then
        ns.char.stat = "any" -- part of a merged section now, or not in the chosen role
    end
    if ns.char.cat then -- from the single-choice type filter
        if ns.char.cat ~= "all" then
            ns.char.cats[ns.char.cat] = true
        end
        ns.char.cat = nil
    end
    local cats, stat = ns.char.cats, ns.char.stat
    local anyCat = next(cats) == nil
    local catCounts, statCounts = { all = 0 }, { any = 0 }
    local pool = {}
    local waiting = 0
    for _, item in ipairs(items) do
        local e = E.Get(item.id)
        if not e then
            waiting = waiting + 1
        elseif PassesBase(item, e, level, cap) then
            if PassesStat(e, stat) then
                catCounts.all = catCounts.all + 1
                catCounts[e.cat] = (catCounts[e.cat] or 0) + 1
            end
            if anyCat or cats[e.cat] then
                if PassesStat(e, "any") then
                    statCounts.any = statCounts.any + 1
                end
                for _, s in ipairs(E.SECTIONS) do
                    if InRole(s.key) and E.SectionValue(e, s.key) > 0 then
                        statCounts[s.key] = (statCounts[s.key] or 0) + 1
                    end
                end
                if PassesStat(e, stat) then
                    pool[#pool + 1] = { item = item, e = e }
                end
            end
        end
    end

    local rows = {}
    if ns.char.group then
        local groups = {}
        -- Stones and oils share one group instead of spreading across their stats. It
        -- goes just above Resistance (where Resistance would be, when the role hides it).
        local weaponGroup = {
            key = "weapon",
            label = "Temporary weapon enhancements",
            color = "ffe0c060",
            focus = stat ~= "any" and stat or nil,
        }
        for _, s in ipairs(E.SECTIONS) do
            if s.key == "resist" then
                groups[#groups + 1] = weaponGroup
                weaponGroup = nil
            end
            if (stat == "any" or stat == s.key) and InRole(s.key) then
                groups[#groups + 1] = { key = s.key, label = s.label, color = E.Color(s.group) }
            end
        end
        if weaponGroup then
            groups[#groups + 1] = weaponGroup
        end
        if stat == "any" and not roleSet then
            groups[#groups + 1] = { key = "enhance", label = "Item enhancements", color = "ffa0c0ff" }
            groups[#groups + 1] = { key = "camp", label = "Camp gear", color = "ffd8b070" }
            groups[#groups + 1] = { key = "explosive", label = "Explosives", color = "ffff7050" }
            groups[#groups + 1] = { key = "nostat", label = "Other effects", color = "ffbbbbbb" }
        end
        for _, group in ipairs(groups) do
            local members = {}
            for _, row in ipairs(pool) do
                local fits
                local isWeapon = row.e.cat == "weapon"
                if group.key == "weapon" then
                    fits = isWeapon
                elseif E.OWN_SECTION[group.key] then
                    fits = row.e.cat == group.key
                elseif group.key == "nostat" then
                    fits = E.IsOther(row.e) and not isWeapon
                else
                    fits = not isWeapon and E.SectionValue(row.e, group.key) > 0
                end
                if fits then
                    local focus = group.key
                    if group.key == "weapon" then
                        focus = group.focus -- the picked stat, or none
                    end
                    members[#members + 1] = { item = row.item, e = row.e, focus = focus }
                end
            end
            if bestValue then
                local best = group.key == "weapon" and BestWeaponRows(members) or BestRows(members, group.key)
                members = WithFavourites(best, members)
            end
            if #members > 0 then
                local collapsed = ns.char.collapsed[group.key]
                rows[#rows + 1] = {
                    header = true,
                    key = group.key,
                    label = group.label,
                    color = group.color,
                    count = #members,
                    collapsed = collapsed,
                }
                if not collapsed then
                    if group.key == "weapon" then
                        SortRows(members, group.focus, WeaponKind)
                    else
                        SortRows(members, group.key)
                    end
                    for _, row in ipairs(members) do
                        rows[#rows + 1] = row
                    end
                end
            end
        end
    else
        if bestValue then
            local keep = {}
            if stat == "any" then
                for _, s in ipairs(E.SECTIONS) do
                    if InRole(s.key) then
                        for _, row in ipairs(BestRows(pool, s.key)) do
                            keep[row] = true
                        end
                    end
                end
            end
            if stat == "any" and not roleSet then
                for _, row in ipairs(BestRows(pool, "nostat")) do
                    keep[row] = true
                end
                for key in pairs(E.OWN_SECTION) do
                    for _, row in ipairs(BestRows(pool, key)) do
                        keep[row] = true
                    end
                end
            elseif stat ~= "any" then
                for _, row in ipairs(BestRows(pool, stat)) do
                    keep[row] = true
                end
            end
            for _, row in ipairs(pool) do
                if ns.char.favs[row.item.id] then
                    keep[row] = true -- favourites always stay, next to anything better
                end
            end
            local kept = {}
            for _, row in ipairs(pool) do
                if keep[row] then
                    kept[#kept + 1] = row
                end
            end
            pool = kept
        end
        for _, row in ipairs(pool) do
            row.focus = stat ~= "any" and stat or nil
            rows[#rows + 1] = row
        end
        SortRows(rows, stat)
    end

    local side = { { kind = "header", label = "Type" } }
    side[#side + 1] = { kind = "cat", key = "all", label = "All", count = catCounts.all }
    for _, c in ipairs(E.CATEGORIES) do
        if (catCounts[c.key] or 0) > 0 or cats[c.key] then
            side[#side + 1] = { kind = "cat", key = c.key, label = c.label, count = catCounts[c.key] or 0 }
        end
    end
    side[#side + 1] = { kind = "header", label = "Stat" }
    side[#side + 1] = { kind = "stat", key = "any", label = "Any", count = statCounts.any }
    for _, s in ipairs(E.SECTIONS) do
        if InRole(s.key) and ((statCounts[s.key] or 0) > 0 or stat == s.key) then
            side[#side + 1] = {
                kind = "stat",
                key = s.key,
                label = s.label,
                color = E.Color(s.group),
                count = statCounts[s.key] or 0,
            }
        end
    end
    return rows, side, waiting, #items
end

---------------------------------------------------------------------------
-- Sidebar
---------------------------------------------------------------------------
local function OnSideClick(row)
    local data = row.data
    if not data then
        return
    end
    if data.kind == "cat" then
        if data.key == "all" then
            wipe(ns.char.cats)
        else
            ns.char.cats[data.key] = not ns.char.cats[data.key] or nil
        end
    elseif data.kind == "stat" then
        ns.char.stat = data.key
    end
    UI.Rebuild()
end

local function InitSideRow(row, data)
    if not row.label then
        row.sel = row:CreateTexture(nil, "BACKGROUND")
        row.sel:SetAllPoints()
        row.sel:SetColorTexture(1, 0.82, 0, 0.18)
        row:SetHighlightTexture(HIGHLIGHT, "ADD")
        row.count = Label(row, "GameFontDisableSmall", "RIGHT")
        row.count:SetPoint("RIGHT", -6, 0)
        row.label = Label(row)
        row.label:SetPoint("LEFT", 8, 0)
        row.label:SetPoint("RIGHT", row.count, "LEFT", -4, 0)
        row.box = row:CreateTexture(nil, "ARTWORK")
        row.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
        row.box:SetSize(16, 16)
        row.box:SetPoint("LEFT", 4, 0)
        row.check = row:CreateTexture(nil, "OVERLAY")
        row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        row.check:SetAllPoints(row.box)
        row:SetScript("OnClick", OnSideClick)
    end
    row.data = data
    local isType = data.kind == "cat"
    row.box:SetShown(isType)
    row.check:Hide()
    if data.kind == "header" then
        row:EnableMouse(false)
        row.sel:Hide()
        row.label:SetFontObject("GameFontNormalSmall")
        row.label:SetPoint("LEFT", 2, 0)
        row.label:SetText(data.label)
        row.count:SetText("")
        return
    end
    row:EnableMouse(true)
    row.label:SetFontObject("GameFontHighlightSmall")
    row.label:SetPoint("LEFT", isType and 22 or 8, 0)
    row.label:SetText(data.color and ("|c" .. data.color .. data.label .. "|r") or data.label)
    row.count:SetText(data.count)
    if isType then
        local ticked
        if data.key == "all" then
            ticked = next(ns.char.cats) == nil
        else
            ticked = ns.char.cats[data.key] and true or false
        end
        row.check:SetShown(ticked)
        row.sel:Hide()
    else
        row.sel:SetShown(ns.char.stat == data.key)
    end
end

---------------------------------------------------------------------------
-- Item list
---------------------------------------------------------------------------
-- Hide an item on this character, or show it again.
function UI.SetHidden(itemID, hide)
    local e = E.Get(itemID)
    local name = e and e.name or ("item " .. itemID)
    if hide then
        ns.char.hidden[itemID] = true
        ns.char.favs[itemID] = nil
        ns.Print("Hid " .. name .. " on this character. Tick Show hidden to find it again.")
    else
        ns.char.hidden[itemID] = nil
        ns.Print(name .. " will show again.")
    end
    UI.Rebuild()
    ns.Fire("BAR_SETTINGS")
end

-- Make an item a favourite on this character, or stop it being one.
function UI.SetFavourite(itemID, on)
    if on then
        ns.char.favs[itemID] = true
        ns.char.hidden[itemID] = nil -- a favourite is never hidden
    else
        ns.char.favs[itemID] = nil
    end
    UI.Rebuild()
    ns.Fire("BAR_SETTINGS") -- favourites come first on the buffs bar
end

local function LinkInChat(itemID)
    local _, link = ns.ItemInfo(itemID)
    if link then
        ChatEdit_InsertLink(link)
    end
end

local function ShowRowMenu(row)
    local data = row.data
    local id = data.item.id
    local hidden = ns.char.hidden[id]
    local fav = ns.char.favs[id]
    MenuUtil.CreateContextMenu(row, function(_, root)
        if root.CreateTitle then
            root:CreateTitle(data.e.name)
        end
        root:CreateButton(fav and "Remove from favourites" or "Add to favourites", function()
            UI.SetFavourite(id, not fav)
        end)
        root:CreateButton(hidden and "Show again on this character" or "Hide on this character", function()
            UI.SetHidden(id, not hidden)
        end)
        root:CreateButton("Link in chat", function()
            LinkInChat(id)
        end)
    end)
end

local function OnItemClick(row, button)
    local data = row.data
    if not data then
        return
    end
    if button == "RightButton" then
        if not data.header then
            GameTooltip:Hide()
            ShowRowMenu(row)
        end
        return
    end
    if data.header then
        ns.char.collapsed[data.key] = not ns.char.collapsed[data.key] or nil
        UI.Rebuild()
        return
    end
    if IsModifiedClick("CHATLINK") then
        LinkInChat(data.item.id)
        return
    end
    UI.SelectItem(data.item.id)
end

local function OnItemEnter(row)
    local data = row.data
    if not data or data.header then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if GameTooltip.SetItemByID then
        GameTooltip:SetItemByID(data.item.id)
    else
        GameTooltip:SetHyperlink("item:" .. data.item.id)
    end
    if ns.char.favs[data.item.id] then
        GameTooltip:AddLine(StarMarkup(14) .. " Favourite on this character", 1, 0.82, 0)
    end
    if ns.char.hidden[data.item.id] then
        GameTooltip:AddLine("Hidden on this character. Right-click to show it again.", 1, 0.5, 0.5)
    else
        GameTooltip:AddLine("Right-click for options, such as hiding it on this character.", 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

local function InitItemRow(row, data)
    if not row.icon then
        row.stripe = row:CreateTexture(nil, "BACKGROUND")
        row.stripe:SetAllPoints()
        row.sel = row:CreateTexture(nil, "BORDER")
        row.sel:SetAllPoints()
        row.sel:SetColorTexture(1, 0.82, 0, 0.2)
        row:SetHighlightTexture(HIGHLIGHT, "ADD")

        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(ROW_H - 4, ROW_H - 4)
        row.icon:SetPoint("LEFT", 4, 0)
        row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.star = row:CreateTexture(nil, "OVERLAY")
        row.star:SetSize(12, 12)
        row.star:SetPoint("TOPLEFT", row.icon, "TOPLEFT", -3, 3)
        SetStarArt(row.star)
        row.name = Label(row, "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
        row.name:SetPoint("RIGHT", row, "RIGHT", NAME_RIGHT, 0)
        row.cols = {}
        for _, col in ipairs(COLUMNS) do
            local fs = Label(row, "GameFontHighlightSmall", col.justify)
            fs:SetPoint("LEFT", row, "RIGHT", col.left, 0)
            fs:SetWidth(col.width)
            row.cols[col.key] = fs
        end

        row.toggle = row:CreateTexture(nil, "ARTWORK")
        row.toggle:SetSize(14, 14)
        row.toggle:SetPoint("LEFT", 5, 0)
        row.groupLabel = Label(row, "GameFontNormal")
        row.groupLabel:SetPoint("LEFT", row.toggle, "RIGHT", 5, 0)
        row.groupCount = Label(row, "GameFontDisableSmall")
        row.groupCount:SetPoint("LEFT", row.groupLabel, "RIGHT", 6, 0)

        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetScript("OnClick", OnItemClick)
        row:SetScript("OnEnter", OnItemEnter)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
    row.data = data

    local isHeader = data.header and true or false
    row.icon:SetShown(not isHeader)
    row.star:SetShown(not isHeader and ns.char.favs[data.item.id] == true)
    row.name:SetShown(not isHeader)
    for _, fs in pairs(row.cols) do
        fs:SetShown(not isHeader)
    end
    row.toggle:SetShown(isHeader)
    row.groupLabel:SetShown(isHeader)
    row.groupCount:SetShown(isHeader)

    if isHeader then
        row.stripe:SetColorTexture(1, 1, 1, 0.08)
        row.sel:Hide()
        row.toggle:SetTexture(data.collapsed and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
        row.groupLabel:SetText("|c" .. data.color .. data.label .. "|r")
        row.groupCount:SetText("(" .. data.count .. ")")
        return
    end

    local e, item = data.e, data.item
    row.stripe:SetColorTexture(1, 1, 1, 0.025)
    row.sel:SetShown(item.id == selectedID)
    row.icon:SetTexture(e.icon or QUESTION_MARK)
    if ns.char.hidden[item.id] then
        row.name:SetText(e.name .. " |cffff6060(hidden)|r")
    else
        row.name:SetText(e.name)
    end
    row.name:SetTextColor(QualityColor(e.quality))
    row.cols.effect:SetText(E.Summary(e, data.focus))
    local req = e.req or 0
    row.cols.req:SetText(req > 1 and req or "")
    if req > UnitLevel("player") then
        row.cols.req:SetTextColor(1, 0.25, 0.25)
    else
        row.cols.req:SetTextColor(0.8, 0.8, 0.8)
    end
    row.cols.price:SetText(ns.Money(item.price))
    row.cols.qty:SetText(item.qty)
end

local function SortBy(key, desc)
    if ns.char.sortKey == key then
        ns.char.sortDesc = not ns.char.sortDesc
    else
        ns.char.sortKey = key
        ns.char.sortDesc = desc and true or false
    end
    UI.Rebuild()
end

local function HeaderButton(parent, text, key, desc)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(18)
    b.text = Label(b, "GameFontNormalSmall")
    b.text:SetPoint("LEFT", 2, 0)
    b.text:SetText(text)
    b.arrow = b:CreateTexture(nil, "ARTWORK")
    b.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    b.arrow:SetSize(9, 8)
    b.arrow:SetPoint("LEFT", b.text, "RIGHT", 3, 0)
    b:SetHighlightTexture(HIGHLIGHT, "ADD")
    b.key = key
    b:SetScript("OnClick", function()
        SortBy(key, desc)
    end)
    return b
end

---------------------------------------------------------------------------
-- Details panel
---------------------------------------------------------------------------
local function Quantity()
    local n = tonumber(UI.qty:GetText() or "") or 0
    return math.max(math.floor(n), 0)
end

local refreshing = false

function UI.RefreshDetail()
    local d = UI.detail
    if not d or refreshing then
        return
    end
    refreshing = true
    local ok, err = pcall(UI.FillDetail, d)
    refreshing = false
    if not ok then
        geterrorhandler()(err)
    end
end

function UI.FillDetail(d)
    local item = selectedID and ns.Scan.Find(selectedID)
    local e = selectedID and E.Get(selectedID)
    if not item or not e then
        d.empty:Show()
        d.body:Hide()
        return
    end
    d.empty:Hide()
    d.body:Show()

    d.hide:SetChecked(ns.char.hidden[selectedID] and true or false)
    ShowStar(d.fav.tex, ns.char.favs[selectedID] == true)
    local own = ns.char.keepItem[selectedID]
    if not d.keep:HasFocus() then
        local text = own and tostring(own) or ""
        if d.keep:GetText() ~= text then
            d.keep:SetText(text)
        end
    end
    local default = ns.char.keep or 0
    if d.keep.Instructions then
        d.keep.Instructions:SetText(default > 0 and tostring(default) or "off")
        d.keepNote:SetText("have " .. Have(selectedID))
    else
        d.keepNote:SetText("have " .. Have(selectedID) .. (own and "" or ", default " .. (default > 0 and default or "off")))
    end
    d.icon.tex:SetTexture(e.icon or QUESTION_MARK)
    d.name:SetText(e.name)
    d.name:SetTextColor(QualityColor(e.quality))
    local sub = E.CategoryLabel(e.cat)
    if (e.req or 0) > 1 then
        sub = sub .. "  ·  level " .. e.req
    end
    d.sub:SetText(sub)
    local text = E.Describe(e)
    local reason = E.Blocked(selectedID)
    if reason then
        text = text .. "\n|cffff4040" .. reason .. "|r"
    end
    d.effects:SetText(text)

    local cur = ns.Buy.Current()
    local cap = Cap()
    local tiers = (cur and cur.id == selectedID) and cur.tiers or {}
    for i = 1, LADDER_ROWS do
        local line = d.ladder[i]
        local tier = tiers[i]
        if tier then
            line.left:SetText(tier.qty)
            line.right:SetText(ns.Money(tier.unit))
            local over = cap and tier.unit > cap
            line.right:SetAlpha(over and 0.45 or 1)
            line.left:SetAlpha(over and 0.45 or 1)
        else
            line.left:SetText("")
            line.right:SetText("")
        end
    end
    if cur and cur.loading and #tiers == 0 then
        d.ladder[1].left:SetText("|cffbbbbbbLoading prices...|r")
    elseif cur and not cur.loading and #tiers == 0 then
        d.ladder[1].left:SetText("|cffbbbbbbNone for sale|r")
    end

    -- commodity: true for one pooled stock (potions), false for separate auctions
    -- bought whole (oils, on this client), nil until the prices are in.
    local commodity = cur and cur.commodity
    local priced = commodity ~= nil
    local auctions = commodity == false
    d.max:SetEnabled(priced)

    -- A suggested quantity stops at what is for sale within the price limit and your gold.
    if priced and #tiers > 0 and (cur.state or "idle") == "idle" and UI.qty:GetText() == UI.autoQty then
        local n = tostring(math.min(SuggestedQty(selectedID), ns.Buy.MaxQty(cap)))
        if n ~= UI.autoQty then
            UI.autoQty = n
            UI.qty:SetText(n)
        end
    end

    local qty = Quantity()
    local state = cur and cur.state or "idle"
    local status = cur and cur.msg or ""
    if state == "confirm" and cur.quote then
        local q = cur.quote
        d.total:SetText("Total: " .. ns.Money(q.total))
        local lines = { q.qty .. " at " .. ns.Money(q.unit) .. " each" }
        if cap and q.unit > cap then
            lines[#lines + 1] = "|cffff4040Above your price limit.|r"
        end
        if q.expected and q.total > q.expected then
            lines[#lines + 1] = "|cffffa040Dearer than listed; someone bought first.|r"
        end
        status = table.concat(lines, "\n")
    elseif qty == 0 and priced and KeepTarget(selectedID) > 0 and Have(selectedID) >= KeepTarget(selectedID) then
        d.total:SetText("")
        status = "|cff80ff80You have " .. Have(selectedID) .. ", enough to keep " .. KeepTarget(selectedID) .. ".|r"
    elseif qty == 0 and priced and #tiers > 0 and SuggestedQty(selectedID) > 0 then
        d.total:SetText("")
        status = "|cffffa040None for sale within your price limit and gold.|r"
    elseif qty > 0 and #tiers > 0 then
        local total, enough = ns.Buy.Cost(qty)
        local color = total > GetMoney() and "|cffff4040" or ""
        d.total:SetText(color .. "Total: " .. ns.Money(total) .. (color ~= "" and "|r" or ""))
        local nextAuction = auctions and state == "idle" and ns.Buy.NextAuction(qty)
        if nextAuction then
            -- Each click buys one whole auction, so say which comes next.
            local over = cap and nextAuction.unit > cap
            local lines = {}
            if qty > nextAuction.size then
                lines[1] = "|cffbbbbbbSold as separate auctions: one click buys each.|r"
            end
            lines[#lines + 1] = (over and "|cffff4040" or "") .. "Next: " .. nextAuction.size .. " for "
                .. ns.Money(nextAuction.total) .. (over and ", above your price limit|r" or "")
            status = table.concat(lines, "\n")
        elseif auctions and state == "idle" then
            -- Every auction holds more than asked for; buying one would buy them all.
            local small = ns.Buy.SmallestAuction()
            d.total:SetText("")
            status = "|cffffa040Each auction is bought whole, and the smallest holds " .. small.size .. " ("
                .. ns.Money(small.total) .. ").|r\nSet Quantity to " .. small.size .. " to buy it."
        elseif not enough then
            status = "|cffffa040Only part of that many is for sale.|r"
        end
    else
        d.total:SetText("")
    end
    if UI.restock and state == "idle" and status == "" then
        status = "|cff80c0ffRestocking: use the button under the list.|r"
    end
    d.status:SetText(status)

    local canBuy = cur and not cur.loading and #tiers > 0 and ns.ahOpen
    if state == "quoting" then
        d.buy:SetText("Getting price...")
        d.buy:Disable()
    elseif state == "confirm" then
        d.buy:SetText("Confirm")
        d.buy:Enable()
    elseif state == "buying" then
        d.buy:SetText("Buying...")
        d.buy:Disable()
    else
        d.buy:SetText("Buy")
        local fits = not auctions or ns.Buy.NextAuction(qty) ~= nil
        d.buy:SetEnabled((canBuy and qty > 0 and fits) and true or false)
    end
    d.cancel:SetShown(state == "quoting" or state == "confirm")
end

-- Put the suggested quantity in the box, remembering it so that a bag change can
-- update it later, unless the player has typed their own.
function UI.ApplySuggestedQty()
    if not selectedID or not UI.qty then
        return
    end
    local n = tostring(SuggestedQty(selectedID))
    UI.autoQty = n
    if UI.qty:GetText() ~= n then
        UI.qty:SetText(n)
    end
end

-- Restock: the favourites that are short of their keep amount, one after another.
local function Need(itemID)
    local target = KeepTarget(itemID)
    return target > 0 and math.max(target - Have(itemID), 0) or 0
end

-- The favourites to restock: short of their keep amount, for sale within the price
-- limit, and usable now. Sorted by name.
local function RestockIDs()
    local cap = Cap()
    local level = UnitLevel("player")
    local ids = {}
    for id in pairs(ns.char.favs) do
        local item = ns.Scan.Find(id)
        local e = E.Get(id)
        if item and e and (item.qty or 0) > 0 and Need(id) > 0 and (not cap or item.price <= cap)
            and (e.req or 0) <= level and not E.Blocked(id) then
            ids[#ids + 1] = id
        end
    end
    table.sort(ids, function(a, b)
        return E.Get(a).name < E.Get(b).name
    end)
    return ids
end

-- What to buy of a commodity now: what is needed, within the price limit and gold.
local function RestockQty(itemID)
    return math.min(Need(itemID), ns.Buy.MaxQty(Cap()))
end

-- The restock run, the item it is on, and that item's prices once they are loaded.
local function RestockCurrent()
    local r = UI.restock
    local id = r and r.ids[r.i]
    local cur = ns.Buy.Current()
    if not id or not cur or cur.id ~= id then
        return r, id, nil
    end
    return r, id, cur
end

-- Move the run on past items that have enough. Asking for a price needs a click on
-- this client (the game blocks it otherwise), so the button does that.
local function RestockStep()
    local r, id, cur = RestockCurrent()
    if not r or not id or not cur or cur.loading or cur.state ~= "idle" or not ns.ahOpen then
        return
    end
    if Need(id) <= 0 then
        local i = r.i
        C_Timer.After(0, function()
            if UI.restock == r and r.i == i then
                UI.RestockNext()
            end
        end)
        return
    end
end

function UI.StartRestock()
    local ids = RestockIDs()
    if #ids == 0 then
        return
    end
    UI.restock = { ids = ids, i = 0 }
    UI.RestockNext()
end

function UI.StopRestock(message)
    UI.restock = nil
    local cur = ns.Buy.Current()
    if cur and (cur.state == "quoting" or cur.state == "confirm") then
        ns.Buy.Cancel()
    end
    if message then
        ns.Print(message)
    end
    UI.UpdateRestockButton()
    UI.RefreshDetail()
end

function UI.RestockNext()
    local r = UI.restock
    if not r then
        return
    end
    local cur = ns.Buy.Current()
    if cur and (cur.state == "quoting" or cur.state == "confirm") then
        ns.Buy.Cancel()
    end
    r.i = r.i + 1
    while r.ids[r.i] and Need(r.ids[r.i]) <= 0 do
        r.i = r.i + 1
    end
    local id = r.ids[r.i]
    if not id then
        UI.StopRestock("Restock done.")
        return
    end
    r.sure = false
    UI.SelectItem(id)
    UI.ApplySuggestedQty()
    RestockStep() -- in case this item was already selected and priced
    UI.UpdateRestockButton()
end

local ORANGE, GREY = "|cffffa040", "|cff999999"

-- Rough cost of a restock, from the scan's cheapest prices.
local function RestockEstimate(ids)
    local total = 0
    for _, id in ipairs(ids) do
        local item = ns.Scan.Find(id)
        if item then
            total = total + Need(id) * item.price
        end
    end
    return total
end

-- The restock button: its text, whether it can be clicked, and what a click does.
local function RestockButton()
    if not ns.ahOpen then
        return "Open the auction house to restock", false
    end
    local r, id, cur = RestockCurrent()
    if not r then
        local ids = RestockIDs()
        if #ids > 0 then
            return "Restock " .. #ids .. (#ids == 1 and " item" or " items") .. ", about "
                .. ns.Money(RestockEstimate(ids)), true, UI.StartRestock
        elseif next(ns.char.favs) == nil then
            return "No favourites to restock", false
        elseif (ns.char.keep or 0) <= 0 and next(ns.char.keepItem) == nil then
            return "Set a keep amount to restock", false
        end
        return "Favourites stocked up", false
    end
    local e = id and E.Get(id)
    local name = e and e.name or "?"
    local step = "  " .. GREY .. "(" .. r.i .. "/" .. #r.ids .. ")|r"
    if not cur or cur.loading then
        return "Getting prices of " .. name .. "..." .. step, false
    end
    local cap = Cap()
    if cur.state == "quoting" then
        return "Getting the price of " .. cur.quote.qty .. " " .. name .. "..." .. step, false
    elseif cur.state == "buying" then
        return "Buying " .. name .. "..." .. step, false
    elseif cur.state == "confirm" then
        local q = cur.quote
        local what = q.qty .. " " .. name .. " for " .. ns.Money(q.total)
        local over = cap and q.unit > cap
        local rose = q.expected and q.total > q.expected * 1.1 + 100
        if (over or rose) and not r.sure then
            return ORANGE .. (over and "Over your limit: " or "Price rose: ") .. what .. "|r" .. step, true, function()
                r.sure = true
            end
        elseif over or rose then
            return ORANGE .. "Click again to buy " .. what .. "|r" .. step, true, ns.Buy.Confirm
        end
        return "Buy " .. what .. step, true, ns.Buy.Confirm
    end
    if #cur.tiers == 0 then
        return "No " .. name .. " for sale" .. step, false
    end
    if cur.commodity then
        local qty = RestockQty(id)
        if qty <= 0 then
            return "No " .. name .. " within your limit and gold" .. step, false
        end
        -- First click asks for the price, the second buys at it.
        return "Get the price of " .. qty .. " " .. name .. step, true, function()
            ns.Buy.Purchase(RestockQty(id))
        end
    end
    -- Whole auctions: the next one towards what is needed, if it is within the limit.
    local tier = ns.Buy.NextAuction(Need(id))
    if not tier then
        local small = ns.Buy.SmallestAuction()
        return "Every auction of " .. name .. " holds " .. small.size .. " or more" .. step, false
    end
    if (cap and tier.unit > cap) or tier.total > GetMoney() then
        return "No " .. name .. " within your limit and gold" .. step, false
    end
    return "Buy " .. tier.size .. " " .. name .. " for " .. ns.Money(tier.total) .. step, true, function()
        ns.Buy.Purchase(Need(id))
        ns.Buy.Confirm()
    end
end

function UI.SelectItem(itemID)
    if selectedID ~= itemID then
        selectedID = itemID
        UI.ApplySuggestedQty()
        ns.Buy.Select(ns.Scan.Find(itemID))
    end
    if UI.list and UI.list.ForEachFrame then
        UI.list:ForEachFrame(function(row)
            local data = row.data
            if data and not data.header and row.sel then
                row.sel:SetShown(data.item.id == selectedID)
            end
        end)
    end
    UI.RefreshDetail()
end

---------------------------------------------------------------------------
-- Refreshing
---------------------------------------------------------------------------
function UI.UpdateStatus()
    local f = UI.frame
    if not f then
        return
    end
    UI.UpdateRestockButton()
    if ns.Scan.IsRunning() then
        f.status:SetText("Scanning: " .. ns.Scan.Count())
        f.scan:Disable()
        return
    end
    f.scan:SetEnabled(ns.ahOpen)
    local snapshot = ns.Scan.Snapshot()
    if not snapshot then
        f.status:SetText("|cffbbbbbbNo scan yet. Press Scan.|r")
        return
    end
    local text = #snapshot.items .. " items, " .. Ago(time() - snapshot.time)
    if UI.waiting and UI.waiting > 0 then
        text = text .. "  |cffbbbbbb(reading " .. UI.waiting .. ")|r"
    end
    f.status:SetText(text)
end

function UI.Rebuild()
    local f = UI.frame
    if not f or not f:IsShown() then
        return
    end
    if UI.roleDropdown and UI.roleDropdown.GenerateMenu then
        UI.roleDropdown:GenerateMenu() -- the role may have changed from the buffs bar
    end
    local rows, side, waiting, total = Build()
    UI.waiting = waiting
    SetData(UI.list, rows)
    SetData(UI.side, side)
    for _, b in ipairs(f.headers) do
        local active = ns.char.sortKey == b.key
        b.arrow:SetShown(active)
        if active then
            if ns.char.sortDesc then
                b.arrow:SetTexCoord(0, 0.5625, 0, 1)
            else
                b.arrow:SetTexCoord(0, 0.5625, 1, 0)
            end
        end
    end
    if #rows == 0 then
        if total == 0 then
            f.emptyList:SetText(ns.Scan.IsRunning() and "" or "Press Scan to search the auction house.")
        elseif ns.char.favsOnly and next(ns.char.favs) == nil then
            f.emptyList:SetText("No favourites yet.\nRight-click an item, or click the star\nin its details, to add it.")
        elseif ns.char.favsOnly then
            f.emptyList:SetText("None of your favourites are for sale\nwith these filters.")
        else
            f.emptyList:SetText("Nothing matches these filters.")
        end
        f.emptyList:Show()
    else
        f.emptyList:Hide()
    end
    UI.UpdateStatus()
    UI.RefreshDetail()
end

function UI.OnShow()
    UI.Rebuild()
    local snapshot = ns.Scan.Snapshot()
    local stale = not snapshot or (time() - snapshot.time) > (ns.db.autoScanMinutes or 10) * 60
    if ns.db.autoScan and stale and ns.ahOpen then
        ns.Scan.Start()
    end
end

---------------------------------------------------------------------------
-- Creating the frame
---------------------------------------------------------------------------
local function BuildTopBar(f)
    f.scan = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.scan:SetSize(70, 22)
    f.scan:SetPoint("TOPLEFT", 2, -2)
    f.scan:SetText("Scan")
    f.scan:SetScript("OnClick", function()
        ns.Scan.Start()
    end)

    f.status = Label(f)
    f.status:SetPoint("LEFT", f.scan, "RIGHT", 8, 0)

    local money = CreateFrame("Frame", "ProvisionerMaxPrice", f, "MoneyInputFrameTemplate")
    money:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -5)
    MoneyInputFrame_SetCopper(money, ns.char.cap or 0)
    MoneyInputFrame_SetOnValueChangedFunc(money, function()
        ns.char.cap = MoneyInputFrame_GetCopper(money) or 0
        UI.Rebuild()
    end)
    f.money = money

    local capCheck = Check(f, "Max each", function(on)
        ns.char.capOn = on
        UI.Rebuild()
    end)
    capCheck:SetPoint("RIGHT", money, "LEFT", -64, 1)
    capCheck:SetChecked(ns.char.capOn)
    capCheck:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Price limit")
        GameTooltip:AddLine("Hide items that cost more than this each, and only buy the ones at or under it.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    capCheck:SetScript("OnLeave", GameTooltip_Hide)

    local search = CreateFrame("EditBox", "ProvisionerSearch", f, "SearchBoxTemplate")
    search:SetSize(150, 20)
    search:SetPoint("RIGHT", capCheck, "LEFT", -10, -1)
    search:SetAutoFocus(false)
    search:HookScript("OnTextChanged", function(self)
        searchText = (self:GetText() or ""):lower()
        UI.Rebuild()
    end)

    -- Favourites: a toggle that lists only the items starred on this character.
    local favs = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    favs:SetSize(96, 22)
    favs:SetPoint("RIGHT", search, "LEFT", -10, 1)
    favs:SetText("Favourites")
    favs.star = favs:CreateTexture(nil, "OVERLAY")
    favs.star:SetSize(14, 14)
    favs.star:SetPoint("LEFT", 6, 0)
    SetStarArt(favs.star)
    local fs = favs:GetFontString()
    if fs then
        fs:ClearAllPoints()
        fs:SetPoint("LEFT", favs.star, "RIGHT", 3, 0)
        fs:SetPoint("RIGHT", -6, 0)
    end
    favs:SetScript("OnClick", function()
        ns.char.favsOnly = not ns.char.favsOnly
        if not ns.char.favsOnly and UI.restock then
            UI.StopRestock()
        end
        UI.UpdateFavButton()
        UI.Rebuild()
    end)
    favs:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Favourites")
        GameTooltip:AddLine("List only the items you starred on this character. Click again to see everything.", 1, 1, 1, true)
        GameTooltip:AddLine("Right-click an item, or click the star in its details, to add or remove it.", 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine("Role and Best value don't apply to this list; the other filters still do.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    favs:SetScript("OnLeave", GameTooltip_Hide)
    f.favs = favs


    f.status:SetPoint("RIGHT", favs, "LEFT", -6, 0)
    UI.UpdateFavButton()
end

-- The Restock bar under the list, shown in the Favourites view.
function UI.UpdateRestockButton()
    local f = UI.frame
    if not f or not f.footer then
        return
    end
    local show = ns.char.favsOnly and true or false
    f.footer:SetShown(show)
    UI.listBar:SetPoint("BOTTOMRIGHT", UI.listInset, "BOTTOMRIGHT", -4, show and 36 or 6)
    if not show then
        return
    end
    local text, enabled, action = RestockButton()
    f.restock:SetText(text)
    f.restock:SetEnabled(enabled and true or false)
    f.restock.action = action
    local running = UI.restock ~= nil
    local cur = ns.Buy.Current()
    f.skipRestock:SetShown(running)
    f.stopRestock:SetShown(running)
    f.skipRestock:SetEnabled(not (cur and cur.state == "buying"))
    if running then
        f.restock:SetPoint("RIGHT", f.skipRestock, "LEFT", -4, 0)
    else
        f.restock:SetPoint("RIGHT", f.footer, "RIGHT", -4, 0)
    end
end

function UI.UpdateFavButton()
    local b = UI.frame and UI.frame.favs
    if not b then
        return
    end
    local on = ns.char.favsOnly
    ShowStar(b.star, on)
    if on then
        b:LockHighlight()
    else
        b:UnlockHighlight()
    end
end

-- Keep in stock: the amounts in the menu, and a box to type any other.
local KEEP_PRESETS = { 0, 1, 5, 10, 20, 40, 60, 100, 200 }
local KEEP_IS_PRESET = {}
for _, n in ipairs(KEEP_PRESETS) do
    KEEP_IS_PRESET[n] = true
end
local MAX_KEEP = 9999

local function PopupEditBox(dialog)
    return dialog.GetEditBox and dialog:GetEditBox() or dialog.EditBox or dialog.editBox
end

local function AcceptKeep(dialog)
    local box = PopupEditBox(dialog)
    local n = box and tonumber(box:GetText())
    if n then
        ns.char.keep = math.min(math.max(math.floor(n), 0), MAX_KEEP)
        ns.Fire("KEEP_CHANGED")
    end
end

StaticPopupDialogs["PROVISIONER_KEEP"] = {
    text = "How many of each item do you want to keep in stock?\n(0 turns it off)",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    hasEditBox = 1,
    maxLetters = 4,
    OnShow = function(dialog)
        local box = PopupEditBox(dialog)
        if box then
            if box.SetNumeric then
                box:SetNumeric(true)
            end
            box:SetText(tostring(ns.char.keep or 0))
            box:HighlightText()
            box:SetFocus()
        end
    end,
    OnAccept = AcceptKeep,
    EditBoxOnEnterPressed = function(box)
        local dialog = box:GetParent()
        AcceptKeep(dialog)
        dialog:Hide()
    end,
    EditBoxOnEscapePressed = function(box)
        box:GetParent():Hide()
    end,
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
    preferredIndex = STATICPOPUPS_NUMDIALOGS,
}

local function BuildSidebar(f)
    local side = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
    side:SetPoint("TOPLEFT", 0, -TOP_H)
    side:SetPoint("BOTTOMLEFT", 0, 0)
    side:SetWidth(SIDEBAR_W)

    local role = CreateFrame("DropdownButton", nil, side, "WowStyle1DropdownTemplate")
    role:SetPoint("TOPLEFT", side, "TOPLEFT", 6, -6)
    role:SetPoint("TOPRIGHT", side, "TOPRIGHT", -6, -6)
    role:SetupMenu(function(_, root)
        root:CreateRadio("Automatic (from talents)", function()
            return not ns.char.roleManual
        end, function()
            ns.Bar.SetRole("auto")
        end)
        for _, r in ipairs(E.ROLES) do
            root:CreateRadio(r.label, function()
                return ns.char.roleManual and ns.char.role == r.key
            end, function()
                ns.Bar.SetRole(r.key)
            end)
        end
    end)
    role:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Role")
        GameTooltip:AddLine("Show only the stats that matter for this role.", 1, 1, 1, true)
        GameTooltip:AddLine("Mana and rage items show for classes that use them, whatever the role.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    role:SetScript("OnLeave", GameTooltip_Hide)
    UI.roleDropdown = role

    local box, bar = MakeScroll(side, SIDE_ROW_H, InitSideRow)
    bar:SetPoint("TOPRIGHT", side, "TOPRIGHT", -4, -36)
    bar:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -4, 104)
    box:SetPoint("TOPLEFT", side, "TOPLEFT", 4, -34)
    box:SetPoint("BOTTOMRIGHT", bar, "BOTTOMLEFT", -2, 0)
    UI.side = box

    local usable = Check(side, "Usable now", function(on)
        ns.char.usable = on
        UI.Rebuild()
    end)
    usable:SetPoint("BOTTOMLEFT", 6, 34)
    usable:SetChecked(ns.char.usable)

    local best = Check(side, "Best value", function(on)
        ns.char.bestValue = on
        UI.Rebuild()
    end)
    best:SetPoint("BOTTOMLEFT", 6, 56)

    local showHidden = Check(side, "Show hidden", function(on)
        ns.char.showHidden = on
        UI.Rebuild()
    end)
    showHidden:SetPoint("BOTTOMLEFT", 6, 78)
    showHidden:SetChecked(ns.char.showHidden)
    showHidden:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Show hidden")
        GameTooltip:AddLine("Show the items you hid on this character, so you can bring them back.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    showHidden:SetScript("OnLeave", GameTooltip_Hide)
    best:SetChecked(ns.char.bestValue)
    best:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Best value")
        GameTooltip:AddLine("For each stat, show only the biggest bonus you can use within your price limit, and only the cheapest item when several give the same.", 1, 1, 1, true)
        GameTooltip:AddLine("Food, elixirs, flasks, scrolls and potions each keep their best, because their buffs stack.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    best:SetScript("OnLeave", GameTooltip_Hide)

    -- Other filters: the less used options, in a dropdown.
    local other = CreateFrame("DropdownButton", nil, side, "WowStyle1DropdownTemplate")
    other:SetPoint("BOTTOMLEFT", side, "BOTTOMLEFT", 6, 6)
    other:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -6, 6)
    local function Toggle(key)
        return function()
            return ns.char[key] and true or false
        end, function()
            ns.char[key] = not ns.char[key]
            UI.Rebuild()
        end
    end
    other:SetupMenu(function(_, root)
        root:CreateCheckbox("Well Fed only", Toggle("wellFed"))
        root:CreateCheckbox("Group by stat", Toggle("group"))
        root:CreateDivider()
        if root.CreateTitle then
            root:CreateTitle("Buying")
        end
        local keepMenu = root:CreateButton("Keep in stock: " .. ((ns.char.keep or 0) > 0 and ns.char.keep or "off"))
        for _, n in ipairs(KEEP_PRESETS) do
            keepMenu:CreateRadio(n == 0 and "Off (start at 1)" or tostring(n), function()
                return (ns.char.keep or 0) == n
            end, function()
                ns.char.keep = n
                ns.Fire("KEEP_CHANGED")
            end)
        end
        keepMenu:CreateDivider()
        local keep = ns.char.keep or 0
        keepMenu:CreateRadio(KEEP_IS_PRESET[keep] and "Custom amount..." or ("Custom: " .. keep .. "..."), function()
            return not KEEP_IS_PRESET[ns.char.keep or 0]
        end, function()
            StaticPopup_Show("PROVISIONER_KEEP")
            return MenuResponse and MenuResponse.Close
        end)
        root:CreateCheckbox("Count the bank too", function()
            return ns.char.keepBank and true or false
        end, function()
            ns.char.keepBank = not ns.char.keepBank
            ns.Fire("KEEP_CHANGED")
        end)
    end)
    local function OtherText()
        return "Other filters"
    end
    if other.SetSelectionText then
        other:SetSelectionText(OtherText)
    end
    if other.SetDefaultText then
        other:SetDefaultText(OtherText())
    end
    if other.OverrideText then
        other:OverrideText(OtherText())
    end
    other:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Other filters")
        GameTooltip:AddLine("Well Fed only, Group by stat, and how many of an item to keep in stock.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    other:SetScript("OnLeave", GameTooltip_Hide)
    UI.otherDropdown = other
end

local function BuildList(f)
    local inset = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
    inset:SetPoint("TOPLEFT", SIDEBAR_W + 4, -TOP_H)
    inset:SetPoint("BOTTOMRIGHT", -(DETAIL_W + 4), 0)

    local header = CreateFrame("Frame", nil, inset)
    header:SetPoint("TOPLEFT", 4, -4)
    header:SetPoint("TOPRIGHT", -18, -4)
    header:SetHeight(18)
    f.headers = {}
    local nameButton = HeaderButton(header, "Item", "name", false)
    nameButton:SetPoint("LEFT", header, "LEFT", 22, 0)
    nameButton:SetPoint("RIGHT", header, "RIGHT", NAME_RIGHT, 0)
    f.headers[#f.headers + 1] = nameButton
    for _, col in ipairs(COLUMNS) do
        local b = HeaderButton(header, col.label, col.key, col.desc)
        b:SetPoint("LEFT", header, "RIGHT", col.left, 0)
        b:SetWidth(col.width)
        f.headers[#f.headers + 1] = b
    end

    local box, bar = MakeScroll(inset, ROW_H, InitItemRow)
    bar:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -4, -26)
    bar:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -4, 6)
    box:SetPoint("TOPLEFT", inset, "TOPLEFT", 4, -24)
    box:SetPoint("BOTTOMRIGHT", bar, "BOTTOMLEFT", -2, 0)
    UI.list = box
    UI.listBar = bar
    UI.listInset = inset

    -- Restock bar, at the bottom of the Favourites view: one button that buys each
    -- favourite up to its keep amount, a click per purchase, with Skip and Stop.
    local footer = CreateFrame("Frame", nil, inset)
    footer:SetPoint("BOTTOMLEFT", 4, 4)
    footer:SetPoint("BOTTOMRIGHT", -4, 4)
    footer:SetHeight(30)
    footer.line = footer:CreateTexture(nil, "ARTWORK")
    footer.line:SetColorTexture(1, 1, 1, 0.12)
    footer.line:SetPoint("TOPLEFT")
    footer.line:SetPoint("TOPRIGHT")
    footer.line:SetHeight(1)
    footer:Hide()
    f.footer = footer

    local stop = CreateFrame("Button", nil, footer, "UIPanelButtonTemplate")
    stop:SetSize(52, 22)
    stop:SetPoint("RIGHT", -4, -1)
    stop:SetText("Stop")
    stop:SetScript("OnClick", function()
        UI.StopRestock()
    end)
    f.stopRestock = stop

    local skip = CreateFrame("Button", nil, footer, "UIPanelButtonTemplate")
    skip:SetSize(52, 22)
    skip:SetPoint("RIGHT", stop, "LEFT", -4, 0)
    skip:SetText("Skip")
    skip:SetScript("OnClick", function()
        UI.RestockNext()
    end)
    f.skipRestock = skip

    local restock = CreateFrame("Button", nil, footer, "UIPanelButtonTemplate")
    restock:SetHeight(22)
    restock:SetPoint("LEFT", 4, -1)
    restock:SetPoint("RIGHT", footer, "RIGHT", -4, -1)
    restock:SetScript("OnClick", function(self)
        if self.action then
            self.action()
        end
        UI.UpdateRestockButton()
    end)
    restock:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Restock")
        GameTooltip:AddLine("Buys each favourite up to its keep amount, one item after another, one click per purchase.", 1, 1, 1, true)
        GameTooltip:AddLine("Keep amounts: the Keep box in the details, or Other filters for the default. Your price limit applies, and a price well above the scan's asks for a second click.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    restock:SetScript("OnLeave", GameTooltip_Hide)
    local fs = restock:GetFontString()
    if fs then
        fs:SetWordWrap(false)
        fs:SetPoint("LEFT", 8, 0)
        fs:SetPoint("RIGHT", -8, 0)
    end
    f.restock = restock

    f.emptyList = inset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.emptyList:SetPoint("CENTER", box, "CENTER")
end

local function BuildDetail(f)
    local d = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
    d:SetPoint("TOPRIGHT", 0, -TOP_H)
    d:SetPoint("BOTTOMRIGHT", 0, 0)
    d:SetWidth(DETAIL_W)
    UI.detail = d

    d.empty = d:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    d.empty:SetPoint("CENTER")
    d.empty:SetWidth(DETAIL_W - 30)
    d.empty:SetText("Pick an item to see its prices and buy it.\n\nShift-click links it in chat.")

    local body = CreateFrame("Frame", nil, d)
    body:SetAllPoints()
    d.body = body

    d.icon = CreateFrame("Button", nil, body)
    d.icon:SetSize(36, 36)
    d.icon:SetPoint("TOPLEFT", 10, -10)
    d.icon.tex = d.icon:CreateTexture(nil, "ARTWORK")
    d.icon.tex:SetAllPoints()
    d.icon:SetScript("OnEnter", function(self)
        if selectedID then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetHyperlink("item:" .. selectedID)
            GameTooltip:Show()
        end
    end)
    d.icon:SetScript("OnLeave", GameTooltip_Hide)

    d.fav = CreateFrame("Button", nil, body)
    d.fav:SetSize(20, 20)
    d.fav:SetPoint("TOPRIGHT", -8, -10)
    d.fav.tex = d.fav:CreateTexture(nil, "ARTWORK")
    d.fav.tex:SetAllPoints()
    SetStarArt(d.fav.tex)
    d.fav:SetHighlightTexture(HIGHLIGHT, "ADD")
    d.fav:SetScript("OnClick", function()
        if selectedID then
            UI.SetFavourite(selectedID, not ns.char.favs[selectedID])
        end
    end)
    d.fav:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(ns.char.favs[selectedID] and "Remove from favourites" or "Add to favourites")
        GameTooltip:Show()
    end)
    d.fav:SetScript("OnLeave", GameTooltip_Hide)

    d.name = body:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    d.name:SetPoint("TOPLEFT", d.icon, "TOPRIGHT", 8, 0)
    d.name:SetPoint("RIGHT", d.fav, "LEFT", -4, 0)
    d.name:SetJustifyH("LEFT")
    d.name:SetMaxLines(2)

    d.sub = Label(body, "GameFontDisableSmall")
    d.sub:SetPoint("BOTTOMLEFT", d.icon, "BOTTOMRIGHT", 8, 0)
    d.sub:SetPoint("RIGHT", -8, 0)

    d.effects = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    d.effects:SetPoint("TOPLEFT", d.icon, "BOTTOMLEFT", 0, -10)
    d.effects:SetPoint("RIGHT", -10, 0)
    d.effects:SetJustifyH("LEFT")
    d.effects:SetJustifyV("TOP")
    d.effects:SetHeight(84)

    local prices = Label(body, "GameFontNormalSmall")
    prices:SetPoint("TOPLEFT", d.effects, "BOTTOMLEFT", 0, -6)
    prices:SetText("For sale (cheapest first)")
    d.ladder = {}
    for i = 1, LADDER_ROWS do
        local left = Label(body, "GameFontHighlightSmall")
        local right = Label(body, "GameFontHighlightSmall", "RIGHT")
        local y = -4 - (i - 1) * 14
        left:SetPoint("TOPLEFT", prices, "BOTTOMLEFT", 4, y)
        right:SetPoint("TOPRIGHT", prices, "BOTTOMLEFT", DETAIL_W - 30, y)
        d.ladder[i] = { left = left, right = right }
    end

    d.buy = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
    d.buy:SetSize(120, 24)
    d.buy:SetPoint("BOTTOMLEFT", 10, 10)
    d.buy:SetScript("OnClick", function()
        local cur = ns.Buy.Current()
        if cur and cur.state == "confirm" then
            ns.Buy.Confirm()
        elseif cur and cur.commodity == false then
            -- A whole auction at the price shown under Next: one click buys it.
            ns.Buy.Purchase(Quantity())
            ns.Buy.Confirm()
        else
            ns.Buy.Purchase(Quantity())
        end
    end)

    d.cancel = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
    d.cancel:SetSize(66, 24)
    d.cancel:SetPoint("LEFT", d.buy, "RIGHT", 4, 0)
    d.cancel:SetText("Cancel")
    d.cancel:SetScript("OnClick", function()
        ns.Buy.Cancel()
    end)

    d.status = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    d.status:SetPoint("BOTTOMLEFT", d.buy, "TOPLEFT", 0, 6)
    d.status:SetPoint("RIGHT", -10, 0)
    d.status:SetJustifyH("LEFT")
    d.status:SetJustifyV("BOTTOM")
    d.status:SetHeight(28)

    d.total = Label(body, "GameFontHighlight")
    d.total:SetPoint("BOTTOMLEFT", d.status, "TOPLEFT", 0, 4)

    local qtyLabel = Label(body, "GameFontNormalSmall")
    qtyLabel:SetPoint("BOTTOMLEFT", d.total, "TOPLEFT", 0, 10)
    qtyLabel:SetWidth(54)
    qtyLabel:SetText("Quantity")

    -- How many to hold. Empty means the default, which shows greyed in the box.
    local keepLabel = Label(body, "GameFontNormalSmall")
    keepLabel:SetPoint("BOTTOMLEFT", qtyLabel, "TOPLEFT", 0, 14)
    keepLabel:SetWidth(54)
    keepLabel:SetText("Keep")
    local ok, keep = pcall(CreateFrame, "EditBox", "ProvisionerKeep", body, "InputBoxInstructionsTemplate")
    if not ok then
        keep = CreateFrame("EditBox", "ProvisionerKeep", body, "InputBoxTemplate")
    end
    keep:SetSize(56, 20)
    keep:SetPoint("LEFT", keepLabel, "RIGHT", 10, 0)
    keep:SetAutoFocus(false)
    keep:SetNumeric(true)
    keep:SetMaxLetters(4)
    keep:SetScript("OnEnterPressed", EditBox_ClearFocus)
    keep:SetScript("OnEscapePressed", EditBox_ClearFocus)
    keep:HookScript("OnTextChanged", function(self, userInput)
        if not userInput or not selectedID then
            return
        end
        ns.char.keepItem[selectedID] = tonumber(self:GetText() or "")
        UI.ApplySuggestedQty()
        UI.RefreshDetail()
    end)
    keep:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Keep")
        GameTooltip:AddLine("How many of this item you want to hold. The quantity fills up to it.", 1, 1, 1, true)
        GameTooltip:AddLine("Leave it empty to use the default (" .. ((ns.char.keep or 0) > 0 and ns.char.keep or "off") .. "), set under Other filters or with /prov keep.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    keep:HookScript("OnLeave", GameTooltip_Hide)
    d.keep = keep
    d.keepNote = Label(body, "GameFontDisableSmall")
    d.keepNote:SetPoint("LEFT", keep, "RIGHT", 6, 0)
    d.keepNote:SetPoint("RIGHT", -8, 0)

    d.hide = Check(body, "Hide on this character", function(on)
        if selectedID then
            UI.SetHidden(selectedID, on)
        end
    end)
    d.hide:SetPoint("BOTTOMLEFT", keepLabel, "TOPLEFT", -4, 8)

    local qty = CreateFrame("EditBox", "ProvisionerQuantity", body, "InputBoxTemplate")
    qty:SetSize(56, 20)
    qty:SetPoint("LEFT", qtyLabel, "RIGHT", 10, 0)
    qty:SetAutoFocus(false)
    qty:SetNumeric(true)
    qty:SetMaxLetters(5)
    qty:SetText("1")
    qty:SetScript("OnEnterPressed", EditBox_ClearFocus)
    qty:SetScript("OnEscapePressed", EditBox_ClearFocus)
    qty:HookScript("OnTextChanged", function()
        UI.RefreshDetail()
    end)
    UI.qty = qty

    d.max = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
    d.max:SetSize(50, 20)
    d.max:SetPoint("LEFT", qty, "RIGHT", 6, 0)
    d.max:SetText("Max")
    d.max:SetScript("OnClick", function()
        qty:SetText(ns.Buy.MaxQty(Cap()))
    end)
    d.max:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Max")
        GameTooltip:AddLine("As many as you can afford, stopping at your price limit if it is on.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    d.max:SetScript("OnLeave", GameTooltip_Hide)
end

local function Create()
    if UI.frame or not AuctionHouseFrame then
        return
    end
    E = ns.Effects
    local f = CreateFrame("Frame", "ProvisionerFrame", AuctionHouseFrame)
    f:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", 8, -28)
    f:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -6, 28)
    f:Hide()
    UI.frame = f
    BuildTopBar(f)
    BuildSidebar(f)
    BuildList(f)
    BuildDetail(f)
    f:SetScript("OnShow", UI.OnShow)
    LibStub("LibAHTab-1-0"):CreateTab("ProvisionerTab", f, "Provisions", "Provisioner")
end

ns.Listen("AH_OPEN", function()
    if AuctionHouseFrame then
        Create()
    else
        C_Timer.After(0, Create)
    end
    UI.UpdateStatus()
end)

ns.On("ADDON_LOADED", function(_, name)
    if name == "Blizzard_AuctionHouseUI" then
        C_Timer.After(0, function()
            if ns.ahOpen then
                Create()
            end
        end)
    end
end)

ns.Listen("ITEMS_CHANGED", UI.Rebuild)

-- The keep amount or the bag contents changed: update the suggested quantity,
-- unless the player typed their own.
local function UpdateKeep(force)
    if not UI.frame or not UI.frame:IsShown() or not selectedID then
        return
    end
    if force == true or UI.qty:GetText() == UI.autoQty then
        UI.ApplySuggestedQty()
    end
    UI.RefreshDetail()
end
-- After a purchase, count what was bought until it reaches the bags, and move the
-- restock on once this item has enough.
ns.Listen("BOUGHT", function(itemID, qty)
    local count = (C_Item and C_Item.GetItemCount) or GetItemCount
    local inc = incoming[itemID]
    if not inc then
        inc = { base = count(itemID, ns.char.keepBank and true or false) or 0, qty = 0 }
        incoming[itemID] = inc
    end
    inc.qty = inc.qty + (qty or 0)
    local cur = ns.Buy.Current()
    local countDown = cur and cur.id == itemID and cur.commodity == false and UI.qty
        and UI.qty:GetText() ~= UI.autoQty
    if countDown then
        UI.qty:SetText(math.max(Quantity() - (qty or 0), 0))
    end
    local r = UI.restock
    if r then
        r.sure = false
    end
    C_Timer.After(0.3, function()
        UpdateKeep(not countDown)
        RestockStep()
    end)
end)
-- Forget purchases once some of them have been taken from the mail.
ns.On("MAIL_CLOSED", function()
    local count = (C_Item and C_Item.GetItemCount) or GetItemCount
    for id, inc in pairs(incoming) do
        if (count(id, ns.char.keepBank and true or false) or 0) > inc.base then
            incoming[id] = nil
        end
    end
end)

-- The game names the blocked function only as UNKNOWN() here, so any block of this
-- addon while a price is awaited means that price won't come.
local function OnBlocked(_, addon)
    if addon == ns.ADDON then
        ns.Buy.Blocked()
    end
end
ns.On("ADDON_ACTION_BLOCKED", OnBlocked)
ns.On("ADDON_ACTION_FORBIDDEN", OnBlocked)
ns.Listen("KEEP_CHANGED", function()
    UpdateKeep(true)
end)
ns.On("BAG_UPDATE_DELAYED", function()
    UpdateKeep(false)
end)
ns.Listen("BUY_CHANGED", function()
    UI.RefreshDetail()
    if UI.restock then
        RestockStep()
    end
    UI.UpdateRestockButton()
end)
ns.Listen("SCAN_CHANGED", function()
    if UI.frame and UI.frame:IsShown() then
        if ns.Scan.IsRunning() then
            UI.UpdateStatus()
        else
            UI.Rebuild()
        end
    end
end)

ns.On("PLAYER_MONEY", function()
    if UI.frame and UI.frame:IsShown() then
        UI.RefreshDetail()
    end
end)

ns.Listen("AH_CLOSED", function()
    selectedID = nil
    UI.restock = nil
end)
