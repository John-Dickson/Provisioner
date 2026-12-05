-- Provisioner: work out what each consumable does by reading its tooltip.
-- The text patterns are for English game clients.
local _, ns = ...

local Effects = {}
ns.Effects = Effects

-- Bump this when the reading rules change, so saved results are read again.
Effects.VERSION = 14

local CONSUMABLE_CLASS = (Enum.ItemClass and Enum.ItemClass.Consumable) or 0

---------------------------------------------------------------------------
-- Stats, in the order they are listed
---------------------------------------------------------------------------
local GROUP_COLORS = {
    primary = "fff0f0f0",
    tank = "ffe6cc80",
    physical = "ffff9a4d",
    caster = "ff7fb2ff",
    regen = "ff66dd77",
    resist = "ffc08cff",
    restore = "ffa0e0a0",
    utility = "ff80d8d8",
}

local STATS = {
    { key = "sta", short = "Sta", label = "Stamina", group = "primary" },
    { key = "str", short = "Str", label = "Strength", group = "primary" },
    { key = "agi", short = "Agi", label = "Agility", group = "primary" },
    { key = "int", short = "Int", label = "Intellect", group = "primary" },
    { key = "spi", short = "Spi", label = "Spirit", group = "primary" },
    { key = "all", short = "All", label = "All stats", group = "primary" },
    { key = "armor", short = "Armor", label = "Armor", group = "tank" },
    { key = "def", short = "Def", label = "Defense", group = "tank" },
    { key = "dodge", short = "Dodge", label = "Dodge", group = "tank" },
    { key = "parry", short = "Parry", label = "Parry", group = "tank" },
    { key = "block", short = "Block", label = "Block", group = "tank" },
    { key = "resil", short = "Resil", label = "Resilience", group = "tank" },
    { key = "maxhp", short = "HP", label = "Maximum health", group = "tank" },
    { key = "ap", short = "AP", label = "Attack power", group = "physical" },
    { key = "rap", short = "RAP", label = "Ranged attack power", group = "physical" },
    { key = "crit", short = "Crit", label = "Critical strike", group = "physical" },
    { key = "hit", short = "Hit", label = "Hit", group = "physical" },
    { key = "haste", short = "Haste", label = "Haste", group = "physical" },
    { key = "exp", short = "Exp", label = "Expertise", group = "physical" },
    { key = "arp", short = "ArP", label = "Armor penetration", group = "physical" },
    { key = "sharpdmg", short = "Sharp", label = "Sharp weapon damage", group = "physical" },
    { key = "bluntdmg", short = "Blunt", label = "Blunt weapon damage", group = "physical" },
    { key = "rangeddmg", short = "Ranged", label = "Ranged weapon damage", group = "physical" },
    { key = "physdmg", short = "Phys", label = "Physical damage", group = "physical" },
    -- Extra damage that sometimes goes off when you hit in melee (Dragonbreath Chili,
    -- Shadow Oil). No number to compare, like Free action.
    {
        key = "meleeproc",
        short = "Melee proc",
        label = "Melee proc (damage on hit)",
        group = "physical",
        flag = true,
    },
    { key = "sp", short = "SP", label = "Spell power", group = "caster" },
    { key = "heal", short = "Heal", label = "Healing", group = "caster" },
    { key = "scrit", short = "SCrit", label = "Spell critical strike", group = "caster" },
    { key = "shit", short = "SHit", label = "Spell hit", group = "caster" },
    { key = "maxmp", short = "Mana", label = "Maximum mana", group = "caster" },
    { key = "firesp", short = "FireSP", label = "Fire spell damage", group = "caster" },
    { key = "frostsp", short = "FrostSP", label = "Frost spell damage", group = "caster" },
    { key = "shadowsp", short = "ShadSP", label = "Shadow spell damage", group = "caster" },
    { key = "holysp", short = "HolySP", label = "Holy spell damage", group = "caster" },
    { key = "naturesp", short = "NatSP", label = "Nature spell damage", group = "caster" },
    { key = "arcanesp", short = "ArcSP", label = "Arcane spell damage", group = "caster" },
    { key = "mp5", short = "MP5", label = "Mana every 5 sec", group = "regen" },
    { key = "hp5", short = "HP5", label = "Health every 5 sec", group = "regen" },
    { key = "resall", short = "Res", label = "All resistances", group = "resist" },
    { key = "fire", short = "FireR", label = "Fire resistance", group = "resist" },
    { key = "frost", short = "FrostR", label = "Frost resistance", group = "resist" },
    { key = "shadow", short = "ShadR", label = "Shadow resistance", group = "resist" },
    { key = "nature", short = "NatR", label = "Nature resistance", group = "resist" },
    { key = "arcane", short = "ArcR", label = "Arcane resistance", group = "resist" },
    { key = "speed", short = "Speed", label = "Movement speed", group = "utility" },
    { key = "swim", short = "Swim", label = "Swim speed", group = "utility" },
    { key = "freeaction", short = "Free action", label = "Free action", group = "utility", flag = true },
    { key = "fishing", short = "Fish", label = "Fishing", group = "utility" },
    { key = "herbalism", short = "Herb", label = "Herbalism", group = "utility" },
    { key = "mining", short = "Mine", label = "Mining", group = "utility" },
    { key = "skinning", short = "Skin", label = "Skinning", group = "utility" },
    { key = "cooking", short = "Cook", label = "Cooking", group = "utility" },
    { key = "firstaid", short = "FAid", label = "First Aid", group = "utility" },
    { key = "lockpicking", short = "Lock", label = "Lockpicking", group = "utility" },
    -- Not buffs: what the item restores. Kept in e.hp / e.mp rather than e.stats.
    { key = "hp", short = "hp", label = "Restores health", group = "restore", restore = true },
    { key = "mp", short = "mana", label = "Restores mana", group = "caster", restore = true },
    { key = "rage", short = "rage", label = "Restores rage", group = "physical", restore = true },
    { key = "absorb", short = "absorb", label = "Protection (absorbs damage)", group = "resist", restore = true },
}
Effects.STATS = STATS

local STAT_INFO = {}
for _, stat in ipairs(STATS) do
    STAT_INFO[stat.key] = stat
end

-- Sections for the sidebar and for grouping. Each stat is its own section, except
-- these, which share one.
local MERGED = {
    {
        key = "resist",
        label = "Resistance",
        group = "resist",
        members = { "resall", "fire", "frost", "shadow", "nature", "arcane" },
    },
    { key = "movement", label = "Movement", group = "utility", members = { "speed", "swim", "freeaction" } },
    {
        key = "weapondmg",
        label = "Weapon damage",
        group = "physical",
        members = { "sharpdmg", "bluntdmg", "rangeddmg" },
    },
}

local SECTIONS, SECTION_INFO = {}, {}
do
    local mergedOf = {}
    for _, section in ipairs(MERGED) do
        for _, member in ipairs(section.members) do
            mergedOf[member] = section
        end
    end
    for _, stat in ipairs(STATS) do
        local section = mergedOf[stat.key]
        if not section then
            section = { key = stat.key, label = stat.label, group = stat.group, members = { stat.key } }
        end
        if not SECTION_INFO[section.key] then
            SECTION_INFO[section.key] = section
            SECTIONS[#SECTIONS + 1] = section
        end
    end
end
Effects.SECTIONS = SECTIONS

-- Roles for the Role dropdown, and the sections that matter to each.
Effects.ROLES = {
    { key = "any", label = "Any role" },
    {
        key = "melee",
        label = "Melee",
        sections = {
            "str", "agi", "sta", "all", "ap", "crit", "hit", "haste", "exp", "arp",
            "weapondmg", "physdmg", "meleeproc", "hp", "movement",
        },
    },
    {
        key = "ranged",
        label = "Ranged",
        sections = {
            "agi", "sta", "int", "all", "rap", "ap", "crit", "hit", "haste", "arp",
            "weapondmg", "mp5", "mp", "hp", "movement",
        },
    },
    {
        key = "spell",
        label = "Spell damage",
        sections = {
            "int", "spi", "sta", "all", "sp", "firesp", "frostsp", "shadowsp", "holysp",
            "naturesp", "arcanesp", "scrit", "shit", "haste", "maxmp", "mp5", "mp", "hp",
        },
    },
    {
        key = "healer",
        label = "Healer",
        sections = { "int", "spi", "sta", "all", "heal", "mp5", "maxmp", "scrit", "haste", "mp", "hp" },
    },
    {
        key = "tank",
        label = "Tank",
        sections = {
            "sta", "armor", "def", "dodge", "parry", "block", "maxhp", "hp5", "resist", "str",
            "agi", "all", "hit", "exp", "meleeproc", "hp", "absorb",
        },
    },
}

-- What each class spends, whatever its role: Enhancement shamans, Retribution
-- paladins and feral druids are melee but still drink mana potions, and only
-- warriors and druids (bear form) use rage.
local CLASS_POWER = {
    WARRIOR = { rage = true },
    ROGUE = {},
    DRUID = { mana = true, rage = true },
}
local POWER_SECTIONS = {
    { power = "rage", sections = { "rage" } },
    { power = "mana", sections = { "int", "maxmp", "mp5", "mp" } },
}

-- The powers the player's class uses: { mana = true, rage = true }.
function Effects.PlayerPowers()
    local _, class = UnitClass("player")
    return CLASS_POWER[class] or { mana = true }
end

local roleLists, roleSets = {}, {}

-- The role's sections in order of importance, then the sections for the class's own
-- power (mana, rage), or nil for "any role".
function Effects.RoleList(role)
    if roleLists[role] then
        return roleLists[role]
    end
    local base
    for _, r in ipairs(Effects.ROLES) do
        if r.key == role then
            base = r.sections
        end
    end
    if not base then
        return nil
    end
    local list, set = {}, {}
    local function add(key)
        if not set[key] then
            set[key] = true
            list[#list + 1] = key
        end
    end
    for _, key in ipairs(base) do
        add(key)
    end
    local powers = Effects.PlayerPowers()
    for _, p in ipairs(POWER_SECTIONS) do
        if powers[p.power] then
            for _, key in ipairs(p.sections) do
                add(key)
            end
        end
    end
    roleLists[role], roleSets[role] = list, set
    return list
end

-- The set of section keys for a role, or nil for "any role".
function Effects.RoleSections(role)
    if not Effects.RoleList(role) then
        return nil
    end
    return roleSets[role]
end

-- The section a stat belongs to ("fire" belongs to "resist").
local SECTION_OF = {}
for _, section in ipairs(SECTIONS) do
    for _, member in ipairs(section.members) do
        SECTION_OF[member] = section.key
    end
end

function Effects.SectionOf(statKey)
    return SECTION_OF[statKey] or statKey
end

-- Tooltip phrases and the stats they mean. Longer, more specific phrases come first,
-- because each match is blanked out before the next phrase is looked for.
local PHRASES = {
    -- Mana oils: "restores 5 mana to the caster every 5 seconds and increases healing
    -- done by up to 10". The amount comes before the phrase, not after the next "by".
    { "mana to the caster every 5 seconds", "mp5", before = true },
    { "mana every 5 seconds", "mp5" },
    { "mana every 5 sec", "mp5" },
    { "mana per 5 seconds", "mp5" },
    { "mana per 5 sec", "mp5" },
    { "mana regeneration", "mp5" },
    { "health every 5 seconds", "hp5" },
    { "health every 5 sec", "hp5" },
    { "health per 5 seconds", "hp5" },
    { "health per 5 sec", "hp5" },
    { "health regeneration", "hp5" },
    { "sharp weapon damage", "sharpdmg" },
    { "damage of a blunt weapon", "bluntdmg" },
    { "blunt weapon damage", "bluntdmg" },
    { "bow or gun that increases its damage", "rangeddmg" },
    { "physical damage", "physdmg" },
    { "ranged attack power", "rap" },
    { "attack power", "ap" },
    { "spell critical strike rating", "scrit" },
    { "spell critical strike", "scrit" },
    { "spell crit rating", "scrit" },
    { "spell critical", "scrit" },
    { "chance to hit with spells", "shit" },
    { "spell hit rating", "shit" },
    { "spell hit", "shit" },
    -- School damage phrases are added below, ahead of the plain "spell damage".
    { "spell damage and healing", "sp", "heal" },
    { "damage and healing done by magical spells and effects", "sp", "heal" },
    { "damage done by magical spells and effects", "sp" },
    { "spell power", "sp" },
    { "spell damage", "sp" },
    { "magical damage", "sp" },
    { "healing done by spells and effects", "heal" },
    { "healing spells", "heal" },
    { "healing", "heal" },
    { "chance to critically hit", "crit" },
    { "critical hit", "crit" },
    { "critical strike rating", "crit" },
    { "critical strike chance", "crit" },
    { "critical strike", "crit" },
    { "crit rating", "crit" },
    { "hit rating", "hit" },
    { "chance to hit", "hit" },
    { "haste rating", "haste" },
    { "haste", "haste" },
    { "expertise rating", "exp" },
    { "expertise", "exp" },
    { "armor penetration rating", "arp" },
    { "armor penetration", "arp" },
    { "defense rating", "def" },
    { "defense skill", "def" },
    { "defense", "def" },
    { "dodge rating", "dodge" },
    { "dodge", "dodge" },
    { "parry rating", "parry" },
    { "parry", "parry" },
    { "block rating", "block" },
    { "block value", "block" },
    { "chance to block", "block" },
    { "resilience rating", "resil" },
    { "resilience", "resil" },
    { "all resistances", "resall" },
    { "all magical resistances", "resall" },
    { "resistance to all schools of magic", "resall" },
    { "fire resistance", "fire" },
    { "frost resistance", "frost" },
    { "shadow resistance", "shadow" },
    { "nature resistance", "nature" },
    { "arcane resistance", "arcane" },
    { "all stats", "all" },
    { "all attributes", "all" },
    { "maximum health", "maxhp" },
    { "max health", "maxhp" },
    { "maximum mana", "maxmp" },
    { "max mana", "maxmp" },
    { "movement speed", "speed" },
    { "running speed", "speed" },
    { "run speed", "speed" },
    { "swim speed", "swim" },
    { "swimming speed", "swim" },
    { "fishing skill", "fishing" },
    { "fishing", "fishing" },
    { "herbalism skill", "herbalism" },
    { "herbalism", "herbalism" },
    { "mining skill", "mining" },
    { "skinning skill", "skinning" },
    { "cooking skill", "cooking" },
    { "first aid skill", "firstaid" },
    { "lockpicking skill", "lockpicking" },
    { "armor", "armor" },
    { "stamina", "sta" },
    { "strength", "str" },
    { "agility", "agi" },
    { "intellect", "int" },
    { "spirit", "spi" },
}

do
    local schools = { "fire", "frost", "shadow", "holy", "nature", "arcane" }
    local extra = {}
    for _, school in ipairs(schools) do
        local key = school .. "sp"
        extra[#extra + 1] = { "spell " .. school .. " damage", key }
        extra[#extra + 1] = { school .. " spell damage", key }
        extra[#extra + 1] = { "damage done by " .. school .. " spells", key }
        extra[#extra + 1] = { "damage done with " .. school .. " spells", key }
    end
    for i, phrase in ipairs(PHRASES) do
        if phrase[1] == "spell damage and healing" then
            for j = #extra, 1, -1 do
                table.insert(PHRASES, i, extra[j])
            end
            break
        end
    end
end

-- Words just before a stat that mean it goes down, or that it is the target's.
local NEGATIVE = { "decrease", "reduc", "lower" }
local POSITIVE = { "increas", "gain", "restor", "grant" }

-- Where the last copy of word starts in text, or 0.
local function LastPos(text, word)
    local last, from = 0, 1
    while true do
        local a = text:find(word, from, true)
        if not a then
            return last
        end
        last, from = a, a + 1
    end
end

-- Numbers that are durations or distances, not stat amounts.
local NOISE = {
    "at least %d+ seconds?",
    "%d+ seconds?",
    "%d+ secs?%.?",
    "%d+ minutes?",
    "%d+ mins?%.?",
    "%d+ hours?",
    "%d+ hrs?%.?",
    "%d+ yards?",
    "%d+ yds?",
}
local NUMBER = "()(%d+%.?%d*)()"

local PRIMARY = { sta = true, str = true, agi = true, int = true, spi = true }
local RESISTS = { fire = true, frost = true, shadow = true, nature = true, arcane = true }

---------------------------------------------------------------------------
-- Categories
---------------------------------------------------------------------------
Effects.CATEGORIES = {
    { key = "food", label = "Food" },
    { key = "drink", label = "Drink" },
    { key = "fooddrink", label = "Food & drink" },
    { key = "potion", label = "Potions" },
    { key = "elixir", label = "Elixirs" },
    { key = "flask", label = "Flasks" },
    { key = "scroll", label = "Scrolls" },
    { key = "bandage", label = "Bandages" },
    { key = "camp", label = "Camp gear" },
    { key = "explosive", label = "Explosives" },
    { key = "weapon", label = "Weapon enhancements" },
    { key = "enhance", label = "Item enhancements" },
    { key = "lure", label = "Fishing lures" },
    { key = "alcohol", label = "Alcohol" },
    { key = "other", label = "Other" },
}

local CATEGORY_LABEL = {}
for _, cat in ipairs(Effects.CATEGORIES) do
    CATEGORY_LABEL[cat.key] = cat.label
end

local SUBCLASS_CATEGORY = {
    [1] = "potion",
    [2] = "elixir",
    [3] = "flask",
    [4] = "scroll",
    [5] = "food",
    [6] = "enhance",
    [7] = "bandage",
}

-- Tooltip words that mark an item as something you put on a weapon (or shield), or on
-- other gear. This client files many of them under "Other".
-- Weapon enhancements are temporary (stones, oils); item enhancements are permanent
-- attachments (armor kits, scopes, counterweights, chains, shield spikes, spurs).
local WEAPON_HINTS = {
    "sharp weapon",
    "blunt weapon",
    "applied to target weapon",
    "applied to a melee weapon",
    "applied to a weapon",
}
local ENHANCE_HINTS = { "permanently", "permanent scope", "attaches", "armor kit", "of an item worn" }
local LURE_HINTS = { "your fishing pole" }

-- Items that are not consumables to shop for: crafting orders and Waylaid supply crates.
local function IsJunk(e)
    local name = e.name:lower()
    local use = e.use:lower()
    return name:find("writ", 1, true) ~= nil
        or name:find("^waylaid")
        or use:find("fill the crate", 1, true) ~= nil
        or use:find("reveal the writ", 1, true) ~= nil
end

local function HasHint(text, hints)
    for _, hint in ipairs(hints) do
        if text:find(hint, 1, true) then
            return true
        end
    end
    return false
end

-- Camp features: "Requires a Campfire nearby", "All camping features ...", campfire kits.
local CAMP_HINTS = { "campfire", "camping feature", "cooking fire nearby" }

-- Bombs, dynamite, grenades, rockets, sapper charges, land mines, the explosive sheep.
local EXPLOSIVE_NAMES = { "bomb", "dynamite", "grenade", "rocket", "sapper", "land mine", "explosive" }

local function IsExplosive(e)
    local name = e.name:lower()
    if name:find("firework", 1, true) then
        return false
    end
    for _, word in ipairs(EXPLOSIVE_NAMES) do
        if name:find(word, 1, true) then
            return true
        end
    end
    local use = e.use:lower():gsub(",", "")
    return use:find("^inflicts %d+ to %d+ fire damage") ~= nil
end

-- "Must remain seated while eating." / "... while drinking."
local SEATED_HINTS = { "seated while eating", "seated while drinking" }

-- Types that have a section of their own and count towards no stat.
local OWN_SECTION = { camp = true, explosive = true, enhance = true }
Effects.OWN_SECTION = OWN_SECTION

local function Category(e, classID, subClassID)
    local use = e.use:lower()
    if HasHint(use, CAMP_HINTS) then
        return "camp"
    elseif IsExplosive(e) then
        return "explosive"
    elseif HasHint(use, ENHANCE_HINTS) then
        return "enhance"
    elseif HasHint(use, WEAPON_HINTS) then
        return "weapon"
    elseif HasHint(use, LURE_HINTS) then
        return "lure"
    end
    local cat
    if classID == CONSUMABLE_CLASS then
        cat = SUBCLASS_CATEGORY[subClassID] or "other"
    elseif HasHint(use, SEATED_HINTS) then
        cat = "food" -- food and drink this client files outside Consumables
    elseif use:find("^heals %d+ damage over") then
        cat = "bandage"
    else
        return "other"
    end
    -- "A strong alcoholic beverage." and nothing else.
    if e.alcohol and not e.hp and not e.mp and next(e.stats) == nil then
        return "alcohol"
    end
    if cat == "food" then
        if e.hp and e.mp then
            return "fooddrink"
        elseif e.mp then
            return "drink"
        end
    end
    return cat
end

---------------------------------------------------------------------------
-- Reading the "Use:" text
---------------------------------------------------------------------------
local function Hashes(match)
    return string.rep("#", #match)
end

-- limit: "in Westfall" or "vs Demons" when only this sentence's stats are limited.
local function AddStat(e, key, value, isPercent, limit)
    if not value or value <= 0 then
        return
    end
    if limit then
        e.limited = e.limited or {}
        e.limited[key] = limit
    end
    if (e.stats[key] or 0) < value then
        e.stats[key] = value
    end
    if isPercent then
        e.pct = e.pct or {}
        e.pct[key] = true
    end
end

-- Find stat phrases in one lower-case sentence and pair each with its number.
-- "gain 12 stamina and spirit"     -> the number before the stats
-- "increases your agility by 25"   -> the number after "by"
local function ReadStats(s, e, limit)
    local hits = {}
    for _, phrase in ipairs(PHRASES) do
        local text = phrase[1]
        local from = 1
        while true do
            local a, b = s:find(text, from, true)
            if not a then
                break
            end
            if a == 1 or not s:sub(a - 1, a - 1):find("%a") then
                -- A stat goes down when a "reduce" word comes after the last "increase"
                -- word before it. "reducing your targets' Fire resistance" is aimed at the
                -- enemy, so it is no stat of yours either way.
                local before = s:sub(1, a - 1)
                local lastDown = 0
                for _, word in ipairs(NEGATIVE) do
                    lastDown = math.max(lastDown, LastPos(before, word))
                end
                local lastUp = 0
                for _, word in ipairs(POSITIVE) do
                    lastUp = math.max(lastUp, LastPos(before, word))
                end
                local negative = false
                if lastDown > lastUp then
                    local aimed = before:find("target", 1, true) or before:find(" its ", lastDown, true)
                    negative = aimed and "target" or "drawback"
                end
                hits[#hits + 1] = { a = a, b = b, phrase = phrase, negative = negative }
                s = s:sub(1, a - 1) .. string.rep("#", b - a + 1) .. s:sub(b + 1)
            end
            from = b + 1
        end
    end
    if #hits == 0 then
        return false
    end
    for _, pattern in ipairs(NOISE) do
        s = s:gsub(pattern, Hashes)
    end
    local numbers = {}
    for p, digits, q in s:gmatch(NUMBER) do
        numbers[#numbers + 1] = {
            a = p,
            b = q - 1,
            value = tonumber((digits:gsub("%.$", ""))),
            pct = s:sub(q, q) == "%",
        }
    end
    local found = false
    for _, hit in ipairs(hits) do
        local pick
        for _, n in ipairs(hit.phrase.before and {} or numbers) do
            if n.a > hit.b then
                if s:sub(hit.b + 1, n.a - 1):find("by", 1, true) then
                    pick = n
                end
                break
            end
        end
        if not pick then
            for i = #numbers, 1, -1 do
                if numbers[i].b < hit.a then
                    pick = numbers[i]
                    break
                end
            end
        end
        if not pick then
            for _, n in ipairs(numbers) do
                if n.a > hit.b then
                    pick = n
                    break
                end
            end
        end
        if pick and hit.negative then
            if hit.negative == "drawback" then
                e.drawback = true
            end
        elseif pick then
            for k = 2, #hit.phrase do
                AddStat(e, hit.phrase[k], pick.value, pick.pct, limit)
            end
            found = true
        end
    end
    return found
end

local function ReadRestore(s, e)
    -- Rage potions: "Increases Rage by 20 to 40."
    local rlo, rhi = s:match("rage by (%d+) to (%d+)")
    if rhi then
        e.rage, e.rageLo = tonumber(rhi), tonumber(rlo)
    end
    -- Protection potions: "Absorbs 975 to 1625 fire damage."
    local alo, ahi, school = s:match("absorbs (%d+) to (%d+) (%a+) damage")
    if not ahi then
        ahi, school = s:match("absorbs (%d+) (%a+) damage")
    end
    if ahi and not e.absorb then
        e.absorb, e.absorbLo = tonumber(ahi), tonumber(alo)
        e.school = school:sub(1, 1):upper() .. school:sub(2)
    end
    if s:find("every %d+ sec") then
        return
    end
    local lo, hi = s:match("(%d+) to (%d+) health")
    if hi then
        e.hp, e.hpLo = tonumber(hi), tonumber(lo)
    end
    local n = s:match("restores (%d+) health") or s:match("heals (%d+) damage") or s:match("(%d+) health over")
    if n and not e.hp then
        e.hp = tonumber(n)
    end
    local mlo, mhi = s:match("(%d+) to (%d+) mana")
    if mhi then
        e.mp, e.mpLo = tonumber(mhi), tonumber(mlo)
    end
    local m = s:match("restores (%d+) mana") or s:match("(%d+) mana over") or s:match("and (%d+) mana")
    if m and not e.mp then
        e.mp = tonumber(m)
    end
    -- "Restores 1440 to 1760 mana and health", "heals 1200 health and 1200 mana"
    local blo, bhi = s:match("(%d+) to (%d+) mana and health")
    if bhi then
        e.hp, e.hpLo = tonumber(bhi), tonumber(blo)
    end
    local h = s:match("heals (%d+) health")
    if h and not e.hp then
        e.hp = tonumber(h)
    end
end

local function ReadUseText(e)
    local text = e.use:lower()
    -- "1 |4hour:hrs;" is the game's singular/plural code.
    text = text:gsub("(%d+%.?%d*) |4([^:;]*):([^;]*);", function(n, one, many)
        return n .. " " .. (tonumber(n) == 1 and one or many)
    end)
    text = text:gsub("%([^%)]*cooldown%)", "")
    text = text:gsub("(%d),(%d%d%d)", "%1%2")
    text = text:gsub("[\r\n]+", " ")
    text = text:gsub("%.%s+", "\n")
    local lastsFor
    for sentence in text:gmatch("[^\n]+") do
        if sentence:find("however", 1, true) or sentence:find("you also suffer", 1, true) then
            e.drawback = true
        end
        -- "against Demons" and "while in Westfall" limit only this sentence's stats.
        local limit
        local target = sentence:match(" against (%a+)")
        if target then
            limit = "vs " .. target:sub(1, 1):upper() .. target:sub(2)
        end
        local zone = sentence:match(" while in ([%a' ]-) for ") or sentence:match(" while in ([%a']+)")
        if zone then
            zone = zone:gsub("(%a)([%w']*)", function(first, rest)
                return first:upper() .. rest
            end)
            limit = "in " .. zone
        end
        if sentence:find("alcoholic", 1, true) then
            e.alcohol = true
        end
        if sentence:find("immune to stun", 1, true) or sentence:find("movement impairing", 1, true) then
            e.freeAction = true
        end
        -- "belch flame at enemies struck in melee", "at the opponent when it hits". Not
        -- "when you are struck by a melee attack", which is about being hit.
        if sentence:find("struck in melee", 1, true) or sentence:find("opponent when it hits", 1, true) then
            e.meleeProc = true
        end
        if sentence:find("well fed", 1, true) then
            e.wellFed = true
        end
        if sentence:find("your pet", 1, true) or sentence:find("feed your", 1, true) then
            e.pet = true
        end
        local duration = sentence:match("for (%d+%.?%d* %a+)") or sentence:match("lasts (%d+%.?%d* %a+)")
            or sentence:match("lasts for (%d+%.?%d* %a+)")
        ReadRestore(sentence, e)
        local found = ReadStats(sentence, e, limit)
        if found and duration and not e.dur then
            e.dur = duration
        end
        -- "Increases Agility by 25 ... Lasts for 30 min." gives the duration separately.
        if not found and not e.dur and sentence:find("^%s*lasts") then
            lastsFor = lastsFor or duration
        end
    end
    if not e.dur and lastsFor and next(e.stats) then
        e.dur = lastsFor
    end
end

---------------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------------
local scanTip

local function TooltipLines(itemID)
    local lines = {}
    local data
    if C_TooltipInfo then
        if C_TooltipInfo.GetItemByID then
            data = C_TooltipInfo.GetItemByID(itemID)
        elseif C_TooltipInfo.GetHyperlink then
            data = C_TooltipInfo.GetHyperlink("item:" .. itemID)
        end
    end
    if data and data.lines then
        for _, line in ipairs(data.lines) do
            if line.leftText == nil and line.args and TooltipUtil and TooltipUtil.SurfaceArgs then
                TooltipUtil.SurfaceArgs(line)
            end
            local c = line.leftColor
            lines[#lines + 1] = { text = line.leftText, r = c and c.r, g = c and c.g, b = c and c.b }
        end
        return lines
    end
    -- Older clients: read a hidden tooltip instead.
    if not scanTip then
        scanTip = CreateFrame("GameTooltip", "ProvisionerScanTooltip", nil, "GameTooltipTemplate")
    end
    scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
    scanTip:ClearLines()
    scanTip:SetHyperlink("item:" .. itemID)
    for i = 1, scanTip:NumLines() do
        local fs = _G["ProvisionerScanTooltipTextLeft" .. i]
        if fs then
            local r, g, b = fs:GetTextColor()
            lines[#lines + 1] = { text = fs:GetText(), r = r, g = g, b = b }
        end
    end
    scanTip:Hide()
    return lines
end

local function IsRed(line)
    return line.r and line.r > 0.9 and line.g < 0.2 and line.b < 0.2
end

-- The first red line on the tooltip ("Requires Level 45", "Requires First Aid (150)"),
-- or false when this character can use the item.
local function RedLine(lines)
    for _, line in ipairs(lines) do
        if line.text and line.text ~= "" and IsRed(line) then
            return line.text
        end
    end
    return false
end

local function Build(itemID)
    local name, _, quality, _, reqLevel, _, _, _, _, icon, _, classID, subClassID = ns.ItemInfo(itemID)
    if not name then
        return nil
    end
    local lines = TooltipLines(itemID)
    local prefix = ITEM_SPELL_TRIGGER_ONUSE or "Use:"
    local parts = {}
    for _, line in ipairs(lines) do
        local text = line.text
        if text and text:sub(1, #prefix) == prefix then
            parts[#parts + 1] = text:sub(#prefix + 1):match("^%s*(.-)%s*$")
        end
    end
    local e = {
        v = Effects.VERSION,
        name = name,
        icon = icon,
        quality = quality or 1,
        req = reqLevel or 0,
        stats = {},
        use = table.concat(parts, " "),
    }
    -- The spell the item casts; for most buffs it is also the buff's own spell ID.
    if C_Item and C_Item.GetItemSpell then
        e.spell, e.spellID = C_Item.GetItemSpell(itemID)
    end
    if #parts == 0 then
        e.partial = true
    end
    ReadUseText(e)
    e.cat = Category(e, classID, subClassID)
    e.junk = IsJunk(e) or nil
    return e, RedLine(lines)
end

---------------------------------------------------------------------------
-- Lookups
---------------------------------------------------------------------------
local session = {} -- itemID -> effect, read or loaded this session
local blocked = {} -- itemID -> red tooltip line, or false
local loading = {}
local loadingCount = 0

local function Load(itemID)
    if loading[itemID] then
        return
    end
    local item = Item:CreateFromItemID(itemID)
    if item:IsItemEmpty() then
        return
    end
    loading[itemID] = true
    loadingCount = loadingCount + 1
    local function Read()
        loading[itemID] = nil
        loadingCount = loadingCount - 1
        local e, red = Build(itemID)
        if e then
            if not session[itemID] or not e.partial then
                session[itemID] = e
            end
            blocked[itemID] = red
            if not e.partial then
                ns.db.effects[itemID] = e
            end
        end
        ns.FireSoon("ITEMS_CHANGED")
    end
    item:ContinueOnItemLoad(function()
        -- The "Use:" text comes from the item's spell, which loads separately. Reading
        -- the tooltip before it arrives finds no effect at all.
        local spellID = C_Item.GetItemSpell and select(2, C_Item.GetItemSpell(itemID))
        if spellID and Spell and Spell.CreateFromSpellID then
            local spell = Spell:CreateFromSpellID(spellID)
            if not spell:IsSpellEmpty() then
                spell:ContinueOnSpellLoad(Read)
                return
            end
        end
        Read()
    end)
end

-- What the item does, or nil while its details are still loading.
function Effects.Get(itemID)
    local e = session[itemID]
    if e then
        -- Read with no "Use:" text: try again a few times, a few seconds apart.
        if e.partial and (e.tries or 0) < 3 and GetTime() >= (e.nextTry or 0) then
            e.tries = (e.tries or 0) + 1
            e.nextTry = GetTime() + 5
            Load(itemID)
        end
        return e
    end
    local saved = ns.db and ns.db.effects[itemID]
    if saved and saved.v == Effects.VERSION then
        session[itemID] = saved
        return saved
    end
    Load(itemID)
    return nil
end

-- The reason this character can't use the item, or false.
function Effects.Blocked(itemID)
    local reason = blocked[itemID]
    if reason ~= nil then
        return reason
    end
    if C_Item.IsItemDataCachedByID and C_Item.IsItemDataCachedByID(itemID) then
        reason = RedLine(TooltipLines(itemID))
        blocked[itemID] = reason
        return reason
    end
    Load(itemID)
    return false
end

function Effects.Loading()
    return loadingCount
end

function Effects.ResetBlocked()
    wipe(blocked)
end

function Effects.ResetSession()
    wipe(session)
    wipe(blocked)
end

function Effects.StatInfo(key)
    return STAT_INFO[key]
end

function Effects.CategoryLabel(key)
    return CATEGORY_LABEL[key] or key
end

function Effects.Color(group)
    return GROUP_COLORS[group] or GROUP_COLORS.primary
end

-- How much of a stat the item gives. "All stats" counts towards each primary stat,
-- and "all resistances" towards each resistance. Pet food counts for nothing.
function Effects.StatValue(e, key)
    -- Pet food and camp gear have their own place and count towards no stat.
    if e.pet or OWN_SECTION[e.cat] then
        return 0
    end
    if key == "hp" then
        return e.hp or 0
    elseif key == "mp" then
        return e.mp or 0
    elseif key == "rage" then
        return e.rage or 0
    elseif key == "absorb" then
        return e.absorb or 0
    elseif key == "freeaction" then
        return e.freeAction and 1 or 0
    elseif key == "meleeproc" then
        return e.meleeProc and 1 or 0
    end
    local stats = e.stats
    local value = stats[key] or 0
    if PRIMARY[key] and stats.all and stats.all > value then
        value = stats.all
    end
    if RESISTS[key] and stats.resall and stats.resall > value then
        value = stats.resall
    end
    return value
end

function Effects.HasAnyStat(e)
    return not e.pet and not OWN_SECTION[e.cat] and next(e.stats) ~= nil
end

-- True when the item has no stat bonus and restores nothing: it goes in "Other effects".
function Effects.IsOther(e)
    return not OWN_SECTION[e.cat] and not Effects.HasAnyStat(e) and not e.hp and not e.mp and not e.rage
        and not e.absorb and not e.freeAction and not e.meleeProc
end

function Effects.SectionInfo(key)
    return SECTION_INFO[key]
end

-- How much of a section the item gives: its biggest stat among the section's stats.
function Effects.SectionValue(e, key)
    local section = SECTION_INFO[key]
    if not section then
        return Effects.StatValue(e, key)
    end
    local best = 0
    for _, member in ipairs(section.members) do
        local value = Effects.StatValue(e, member)
        if value > best then
            best = value
        end
    end
    return best
end

-- One number to sort by when no stat is picked: the biggest stat, else the restore amount.
function Effects.MainValue(e)
    local best = 0
    if not e.pet and not OWN_SECTION[e.cat] then
        for _, value in pairs(e.stats) do
            if value > best then
                best = value
            end
        end
    end
    if best > 0 then
        return best
    end
    return (e.hp or 0) + (e.mp or 0) + (e.rage or 0) + (e.absorb or 0)
end

local function Paint(group, text)
    return "|c" .. Effects.Color(group) .. text .. "|r"
end

local function Amount(e, key, value)
    return "+" .. value .. ((e.pct and e.pct[key]) and "%" or "")
end

-- Short text for the list, such as "+12 Sta/Spi" or "2148 hp".
function Effects.Summary(e, focus)
    local section = focus and SECTION_INFO[focus]
    if section and #section.members == 1 then
        focus = section.members[1]
    end
    if focus and STAT_INFO[focus] then
        local value = Effects.StatValue(e, focus)
        if value > 0 then
            local stat = STAT_INFO[focus]
            if stat.flag then
                return Paint(stat.group, stat.short) .. Effects.Marks(e, { focus })
            end
            local amount = stat.restore and tostring(value) or Amount(e, focus, value)
            local name = stat.short
            if focus == "absorb" and e.school then
                name = e.school .. " absorb"
            end
            return Paint(stat.group, amount .. " " .. name) .. Effects.Marks(e, { focus })
        end
    end
    -- A merged section shows only its own stats; otherwise show every stat.
    local allowed
    if section and #section.members > 1 then
        allowed = {}
        for _, member in ipairs(section.members) do
            allowed[member] = true
        end
    end
    local parts = {}
    if not e.pet then
        local last
        for _, stat in ipairs(STATS) do
            local value = e.stats[stat.key]
            if value and (not allowed or allowed[stat.key]) then
                local amount = Amount(e, stat.key, value)
                if last and last.amount == amount and last.group == stat.group then
                    last.names = last.names .. "/" .. stat.short
                else
                    last = { amount = amount, group = stat.group, names = stat.short }
                    parts[#parts + 1] = last
                end
            end
        end
    end
    local out = {}
    for i, part in ipairs(parts) do
        out[i] = Paint(part.group, part.amount .. " " .. part.names)
    end
    if e.freeAction and (not allowed or allowed.freeaction) then
        out[#out + 1] = Paint("utility", "Free action")
    end
    if e.meleeProc and (not allowed or allowed.meleeproc) then
        out[#out + 1] = Paint("physical", "Melee proc")
    end
    if #out == 0 and not allowed then
        if e.hp then
            out[#out + 1] = Paint("restore", e.hp .. " hp")
        end
        if e.mp then
            out[#out + 1] = Paint("caster", e.mp .. " mana")
        end
        if e.rage then
            out[#out + 1] = Paint("physical", e.rage .. " rage")
        end
        if e.absorb then
            out[#out + 1] = Paint("resist", e.absorb .. " " .. (e.school or "") .. " absorb")
        end
    end
    if e.pet then
        table.insert(out, 1, "|cff999999Pet|r")
    end
    return table.concat(out, " ") .. Effects.Marks(e, allowed and section.members or nil)
end

-- Short notes after the effect: where or against what a stat works, and a red mark
-- for a drawback. keys: the stat keys being shown, or nil for all of them.
-- Buffs that last only a few minutes (Elixir of Giant Growth, 2 min) are for one
-- fight, not for the hour; they count apart from the lasting ones of the same type.
local SHORT_TYPES = { elixir = true, scroll = true, flask = true, food = true, drink = true, fooddrink = true }

function Effects.IsShortBuff(e)
    if not SHORT_TYPES[e.cat] then
        return false
    end
    local minutes = Effects.DurationMinutes(e)
    return minutes ~= nil and minutes < 10
end

function Effects.Marks(e, keys)
    local text = ""
    if Effects.IsShortBuff(e) then
        text = text .. " |cffbbbbbb(" .. e.dur .. ")|r"
    end
    if e.limited then
        local shown = {}
        for key, limit in pairs(e.limited) do
            local wanted = not keys
            if keys then
                for _, k in ipairs(keys) do
                    if k == key then
                        wanted = true
                    end
                end
            end
            if wanted and not shown[limit] then
                shown[limit] = true
                text = text .. " |cffbbbbbb" .. limit .. "|r"
            end
        end
    end
    if e.drawback then
        text = text .. " |cffff5050(drawback)|r"
    end
    return text
end

-- Longer text for the details panel, one effect per line.
function Effects.Describe(e)
    local lines = {}
    if e.pet then
        lines[#lines + 1] = "|cff999999Pet food|r"
    end
    for _, stat in ipairs(STATS) do
        local value = e.stats[stat.key]
        if value then
            local limit = e.limited and e.limited[stat.key]
            lines[#lines + 1] = Paint(stat.group, Amount(e, stat.key, value) .. " " .. stat.label)
                .. (limit and (" |cffbbbbbb(" .. limit .. ")|r") or "")
        end
    end
    if e.cat == "alcohol" then
        lines[#lines + 1] = "|cffbbbbbbAlcohol only: gets you drunk, nothing else.|r"
    end
    if e.drawback then
        lines[#lines + 1] = "|cffff5050Has a drawback; see the tooltip.|r"
    end
    if e.freeAction then
        lines[#lines + 1] = Paint("utility", "Free action: immune to stuns and slows")
    end
    if e.meleeProc then
        lines[#lines + 1] = Paint("physical", "Melee proc: extra damage on some melee hits")
    end
    if e.wellFed then
        lines[#lines + 1] = "|cffffd100Well Fed|r" .. (e.dur and (" for " .. e.dur) or "")
    elseif e.dur then
        lines[#lines + 1] = "|cffbbbbbbLasts " .. e.dur .. "|r"
    end
    if e.hp then
        local amount = e.hpLo and (e.hpLo .. " to " .. e.hp) or tostring(e.hp)
        lines[#lines + 1] = Paint("restore", "Restores " .. amount .. " health")
    end
    if e.rage then
        local amount = e.rageLo and (e.rageLo .. " to " .. e.rage) or tostring(e.rage)
        lines[#lines + 1] = Paint("physical", "Restores " .. amount .. " rage")
    end
    if e.absorb then
        local amount = e.absorbLo and (e.absorbLo .. " to " .. e.absorb) or tostring(e.absorb)
        lines[#lines + 1] = Paint("resist", "Absorbs " .. amount .. " " .. (e.school or "") .. " damage")
    end
    if e.mp then
        local amount = e.mpLo and (e.mpLo .. " to " .. e.mp) or tostring(e.mp)
        lines[#lines + 1] = Paint("caster", "Restores " .. amount .. " mana")
    end
    if #lines == 0 and e.use ~= "" then
        lines[#lines + 1] = "|cffbbbbbb" .. e.use .. "|r"
    end
    return table.concat(lines, "\n")
end

ns.On("PLAYER_LEVEL_UP", function()
    wipe(blocked)
    ns.FireSoon("ITEMS_CHANGED")
end)

ns.On("SKILL_LINES_CHANGED", function()
    wipe(blocked)
    ns.FireSoon("ITEMS_CHANGED")
end)

---------------------------------------------------------------------------
-- Buff slots, for the missing-buffs bar
---------------------------------------------------------------------------
-- How long the buff lasts in minutes, or nil when the tooltip does not say.
function Effects.DurationMinutes(e)
    local text = e.dur
    if not text then
        return nil
    end
    local n, unit = text:match("^(%d+%.?%d*) (%a+)")
    n = tonumber(n)
    if not n then
        return nil
    end
    if unit:find("^hour") or unit:find("^hr") then
        return n * 60
    elseif unit:find("^sec") then
        return n / 60
    end
    return n
end

-- The item's first stat that is not limited to a zone or enemy type, or nil.
function Effects.MainStat(e)
    for _, stat in ipairs(STATS) do
        if e.stats[stat.key] and not (e.limited and e.limited[stat.key]) then
            return stat.key
        end
    end
    return nil
end

local SLOT_ORDER = { flask = 1, wellfed = 2, foodbuff = 3, stat = 4, weapon = 5 }
Effects.SLOT_ORDER = SLOT_ORDER

-- Which buff "slot" the item fills: items in the same slot do not stack, so only one
-- of them is worth using. Returns key, label, order, or nil for items that are no
-- lasting buff (restores, combat potions, camp gear, bombs and so on).
-- The slot a short elixir or scroll takes over while it lasts. It is not offered on
-- the bar, but it overwrites the lasting buff of the same stat (Elixir of Giant
-- Growth replaces a Strength elixir, tested in game 2026-11-27).
function Effects.ShortBuffSlot(e)
    if (e.cat == "elixir" or e.cat == "scroll") and Effects.IsShortBuff(e) then
        local main = Effects.MainStat(e)
        if main then
            return "stat:" .. main
        end
    end
    return nil
end

function Effects.BuffSlot(e)
    local cat = e.cat
    if e.pet or OWN_SECTION[cat] or cat == "alcohol" or cat == "other" or cat == "lure" or cat == "bandage" then
        return nil
    end
    local main = Effects.MainStat(e)
    if cat == "weapon" then
        if main then
            return "weapon", "Weapon", SLOT_ORDER.weapon
        end
        return nil
    end
    if not main then
        return nil
    end
    local minutes = Effects.DurationMinutes(e)
    if minutes and minutes < 10 then
        return nil -- combat potions and other short effects
    end
    if e.wellFed then
        return "wellfed", "Well Fed", SLOT_ORDER.wellfed
    end
    local label = STAT_INFO[main].label
    if cat == "flask" then
        return "flask", "Flask", SLOT_ORDER.flask
    elseif cat == "food" or cat == "drink" or cat == "fooddrink" then
        return "foodbuff:" .. main, "Food buff: " .. label, SLOT_ORDER.foodbuff
    elseif cat == "elixir" or cat == "scroll" or (cat == "potion" and minutes) then
        -- An elixir and a scroll of the same stat overwrite each other: one slot per stat.
        return "stat:" .. main, label .. " (elixir or scroll)", SLOT_ORDER.stat
    end
    return nil
end
