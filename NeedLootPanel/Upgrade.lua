-- Upgrade % (BETA, off until turned on): how much better or worse a dropped item is for each
-- player in your group, next to their roll. Green +12% is an upgrade, red -22% a downgrade.
--
-- All Need's own work; it reads no other addon. For each player:
--   1. Their gear: yours from your character; everyone else's by inspecting them (like the
--      game's Inspect: out of combat, in range, one at a time).
--   2. Their spec: from their group role (tank, healer or damage), since Forever doesn't tell
--      addons anyone's talents. For a damage shaman or druid, their gear says caster or melee.
--   3. A score for an item: each of its stats times how much that spec values it (Need's own
--      weights, below), plus its weapon damage per second. The new item's score against the
--      score of what it would replace gives the %.
-- Theirs is shown with a ~ (inspected gear, guessed spec). Where Forever hides group roles from
-- addons, the numbers for others are off for that instance. /needui score [item] shows the working.
local _, N = ...
local L = N.L -- the player's language (Locale.lua)
local Up = {}
N.Upgrade = Up

local call, readable = N.call, N.readable

local INSPECT_GAP = 1.5  -- seconds between inspects
local INSPECT_WAIT = 4   -- seconds to wait for the game's answer before moving on
local GEAR_KEEP = 600    -- seconds an inspected player's gear is trusted
local KEEP = 5           -- seconds a worked-out number is kept
local GEAR_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }

function Up.On() return N.Get("upgrades") == "on" end

local function pack(ok, ...)
  if not ok then return nil end
  return { n = select("#", ...), ... }
end

-- Need's stat weights --------------------------------------------------------------------------
-- How much each spec values one point of each stat, with its main stat at 1. Rough leveling
-- values, made for Need: good enough to tell an upgrade from a downgrade, not a full sim.
--   str agi sta int spi: the five stats      ap rap fap: attack power, ranged, feral (druid forms)
--   sp: spell damage and healing   spdmg: spell damage only   heal: healing only
--   armor def block mp5: armor, defense, block value, mana per 5 seconds
--   dps: melee weapon damage per second (off hand counts half)   rdps: ranged weapon's (wands too)
-- Percent stats (hit, crit) aren't counted yet.
local MELEE = { str = 1, agi = 0.6, sta = 0.3, ap = 0.5, armor = 0.005, dps = 4 }
local TANK = { sta = 1, armor = 0.03, def = 1, str = 0.4, agi = 0.5, block = 0.3, ap = 0.1, dps = 1 }
local CASTER = { sp = 1, spdmg = 1, int = 0.7, spi = 0.3, sta = 0.4, mp5 = 0.5, armor = 0.002, rdps = 1 }
local HEALER = { int = 1, spi = 0.5, heal = 0.6, sp = 0.6, mp5 = 1.5, sta = 0.2, armor = 0.002, rdps = 0.5 }
local function with(base, changes)
  local out = {}
  for k, v in pairs(base) do out[k] = v end
  for k, v in pairs(changes) do out[k] = v or nil end
  return out
end
Up.WEIGHTS = {
  WARRIOR = { arms = MELEE, fury = MELEE, protection = TANK },
  PALADIN = {
    holy = with(HEALER, { spi = 0.2 }),
    protection = with(TANK, { int = 0.3, sp = 0.3, spdmg = 0.3 }),
    retribution = with(MELEE, { int = 0.2, sp = 0.2, spdmg = 0.2 }),
  },
  HUNTER = { hunter = { agi = 1, rap = 0.45, ap = 0.1, int = 0.2, sta = 0.3, str = 0.05, armor = 0.005, rdps = 3, dps = 0.3 } },
  ROGUE = { rogue = { agi = 1, str = 0.5, ap = 0.5, sta = 0.3, armor = 0.005, dps = 4 } },
  PRIEST = { holy = with(HEALER, { spi = 0.8 }), shadow = with(CASTER, { spi = 0.6 }) },
  SHAMAN = {
    elemental = CASTER,
    enhancement = with(MELEE, { int = 0.2 }),
    restoration = HEALER,
  },
  MAGE = { mage = CASTER },
  WARLOCK = { warlock = with(CASTER, { sta = 0.6, int = 0.5 }) },
  DRUID = {
    balance = with(CASTER, { spi = 0.4 }),
    feral = { agi = 1, str = 1, ap = 0.5, fap = 0.5, sta = 0.3, armor = 0.01 },
    bear = { sta = 1, armor = 0.03, agi = 0.6, str = 0.4, def = 0.8, fap = 0.3 },
    restoration = with(HEALER, { spi = 0.8 }),
  },
}

-- The game's names for the stats an item has, and Need's.
local STAT_KEYS = {
  ITEM_MOD_STRENGTH_SHORT = "str", ITEM_MOD_AGILITY_SHORT = "agi", ITEM_MOD_STAMINA_SHORT = "sta",
  ITEM_MOD_INTELLECT_SHORT = "int", ITEM_MOD_SPIRIT_SHORT = "spi",
  ITEM_MOD_ATTACK_POWER_SHORT = "ap", ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rap",
  ITEM_MOD_FERAL_ATTACK_POWER_SHORT = "fap",
  ITEM_MOD_SPELL_POWER_SHORT = "sp", ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "spdmg",
  ITEM_MOD_SPELL_HEALING_DONE_SHORT = "heal",
  ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "def", ITEM_MOD_BLOCK_VALUE_SHORT = "block",
  ITEM_MOD_MANA_REGENERATION_SHORT = "mp5", ITEM_MOD_POWER_REGEN0_SHORT = "mp5",
  RESISTANCE0_NAME = "armor",
}
local DPS_STAT = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT"
local STAT_NAMES = {
  str = "Strength", agi = "Agility", sta = "Stamina", int = "Intellect", spi = "Spirit",
  ap = "Attack Power", rap = "Ranged Attack Power", fap = "Feral Attack Power",
  sp = "Spell Power", spdmg = "Spell Damage", heal = "Healing", def = "Defense", block = "Block",
  mp5 = "Mana per 5", armor = "Armor", dps = "Weapon DPS", rdps = "Ranged DPS",
}
local SPEC_NAMES = {
  arms = "Arms", fury = "Fury", protection = "Protection", holy = "Holy", retribution = "Retribution",
  hunter = "Hunter", rogue = "Rogue", shadow = "Shadow", elemental = "Elemental",
  enhancement = "Enhancement", restoration = "Restoration", mage = "Mage", warlock = "Warlock",
  balance = "Balance", feral = "Feral", bear = "Bear",
}

-- The group ------------------------------------------------------------------------------------

local function groupUnits()
  local out = {}
  local count = call(GetNumGroupMembers) or 0
  if call(IsInRaid) then
    for i = 1, count do out[#out + 1] = "raid" .. i end
  else
    for i = 1, math.max(0, count - 1) do out[#out + 1] = "party" .. i end
  end
  return out
end

local function isPlayer(unit) return unit == "player" or call(UnitIsUnit, unit, "player") == true end

-- (Names to units, worked out at most once a second: a 40-player raid has a lot of rows.)
local byName, byNameAt = {}, -math.huge
local function unitNamed(name)
  if type(name) ~= "string" then return nil end
  local now = N.Now()
  if now - byNameAt >= 1 then
    byName, byNameAt = {}, now
    for _, unit in ipairs(groupUnits()) do
      local plain = not isPlayer(unit) and N.PlainName(call(UnitName, unit))
      if plain and not byName[plain] then byName[plain] = unit end
    end
  end
  return byName[name]
end

-- A unit's group role: TANK, HEALER, DAMAGER or NONE. Second result true when the game hides it.
local function roleOf(unit)
  if type(UnitGroupRolesAssigned) ~= "function" then return nil, false end
  local ok, role = pcall(UnitGroupRolesAssigned, unit)
  if not ok then return nil, false end
  if issecretvalue and issecretvalue(role) then return nil, true end
  return type(role) == "string" and role or nil, false
end

-- Where the game hides roles, the numbers for others are off until you leave that instance.
local blockedIn, warnedIn

local function instanceKey()
  if not call(IsInInstance) then return nil end
  local info = pack(pcall(GetInstanceInfo))
  local id = info and readable(info[8])
  local name = info and readable(info[1])
  return tostring(id or name or "instance")
end

-- (A clear answer is kept a second: it's asked for every row.)
local clearIn, clearAt
local function checkRoles()
  local here = instanceKey()
  if not here then
    blockedIn = nil
    return true
  end
  if blockedIn == here then return false end
  local now = N.Now()
  if clearIn == here and clearAt and now - clearAt < 1 then return true end
  clearIn, clearAt = here, now
  for _, unit in ipairs(groupUnits()) do
    local _, hidden = roleOf(unit)
    if hidden then
      blockedIn, clearIn = here, nil
      N.Trace("upgrade", "off here: roles hidden", here)
      if warnedIn ~= here and Up.On() then
        warnedIn = here
        print("|cffffd100Need:|r " .. L["upgrade % for others is off in this instance: the game hides group roles here."])
      end
      return false
    end
  end
  return true
end

-- Inspecting ----------------------------------------------------------------------------------
-- One player at a time, out of combat, in range, never while the game's Inspect window is
-- open (so it's never changed under you).

local gear = {}   -- player GUID -> { at, level, class, slots = { [slot] = link }, stale }
local cache = {}  -- worked-out numbers: "name|link" -> { at, value }
local pending     -- { unit, guid, at }
local lastInspect = -math.huge
Up.gear = gear

local function inspectWindowOpen()
  return type(InspectFrame) == "table" and type(InspectFrame.IsShown) == "function" and InspectFrame:IsShown() and true or false
end

local function canInspect(unit)
  if call(UnitExists, unit) ~= true or isPlayer(unit) then return false end
  if call(UnitIsConnected, unit) == false then return false end
  if type(CanInspect) == "function" and call(CanInspect, unit) ~= true then return false end
  if type(CheckInteractDistance) == "function" and call(CheckInteractDistance, unit, 1) ~= true then return false end
  return true
end

-- What a unit wears: { [slot] = link }, and how many slots could be read.
local function wornBy(unit)
  local slots, found = {}, 0
  for _, slot in ipairs(GEAR_SLOTS) do
    local link = readable(call(GetInventoryItemLink, unit, slot))
    if type(link) == "string" then
      slots[slot] = link
      found = found + 1
    end
  end
  return slots, found
end

local function readGear(unit, guid)
  local slots, found = wornBy(unit)
  local _, class = call(UnitClass, unit)
  local level = readable(call(UnitLevel, unit))
  gear[guid] = { at = N.Now(), slots = slots, class = class, level = type(level) == "number" and level or nil,
    hidden = found == 0 or nil }
  if found == 0 then N.Trace("upgrade", "no gear read", unit) end
end

-- Called often (from the box's timer). Starts the next inspect when it's time.
function Up.Step()
  if not Up.On() then return end
  local now = N.Now()
  if pending then
    if now - pending.at < INSPECT_WAIT then return end
    pending = nil
  end
  if now - lastInspect < INSPECT_GAP or call(InCombatLockdown) or inspectWindowOpen() then return end
  if type(NotifyInspect) ~= "function" or not checkRoles() then return end
  for _, unit in ipairs(groupUnits()) do
    local guid = readable(call(UnitGUID, unit))
    if type(guid) == "string" and canInspect(unit) then
      local g = gear[guid]
      if not g or g.stale or now - g.at > GEAR_KEEP then
        pending = { unit = unit, guid = guid, at = now }
        lastInspect = now
        pcall(NotifyInspect, unit)
        return
      end
    end
  end
end

local function inspected(guid)
  guid = readable(guid)
  if type(guid) ~= "string" then return end
  local unit = pending and pending.guid == guid and pending.unit
  if not unit then
    -- Someone else's inspect (yours, or another addon's): take their gear too, if they're
    -- in the group.
    for _, u in ipairs(groupUnits()) do
      if readable(call(UnitGUID, u)) == guid then unit = u break end
    end
  end
  if not unit or isPlayer(unit) then return end
  readGear(unit, guid)
  cache = {}
  if pending and pending.guid == guid then
    pending = nil
    if not inspectWindowOpen() and type(ClearInspectPlayer) == "function" then pcall(ClearInspectPlayer) end
  end
  N:Changed()
end

-- Scoring ----------------------------------------------------------------------------------------

local function itemStats(link)
  local fn = (type(C_Item) == "table" and type(C_Item.GetItemStats) == "function" and C_Item.GetItemStats)
    or (type(GetItemStats) == "function" and GetItemStats) or nil
  if not fn then return nil end
  local ok, stats = pcall(fn, link)
  if not ok or type(stats) ~= "table" then return nil end
  return stats
end

local function instant(link)
  if type(C_Item) ~= "table" or type(C_Item.GetItemInfoInstant) ~= "function" then return nil end
  local info = pack(pcall(C_Item.GetItemInfoInstant, link))
  if not info then return nil end
  return { equipLoc = readable(info[4]), classID = readable(info[6]), subclassID = readable(info[7]) }
end

-- An item's score for a spec, and its parts ({ key, amount, weight }) for /needui score.
-- hand: "main", "off" or "ranged" (whose weapon damage counts).
local function score(link, weights, hand)
  local stats = itemStats(link)
  if not stats then return nil end
  local total, parts = 0, {}
  local function add(key, amount, weight)
    if type(amount) == "number" and type(weight) == "number" and weight ~= 0 and amount ~= 0 then
      total = total + amount * weight
      parts[#parts + 1] = { key, amount, weight }
    end
  end
  local keys = {}
  for stat in pairs(stats) do keys[#keys + 1] = stat end
  table.sort(keys)
  for _, stat in ipairs(keys) do
    local key = STAT_KEYS[stat]
    if key then add(key, readable(stats[stat]), weights[key]) end
  end
  local dps = readable(stats[DPS_STAT])
  if hand == "ranged" then
    add("rdps", dps, weights.rdps)
  else
    add("dps", dps, weights.dps and (hand == "off" and weights.dps / 2 or weights.dps))
  end
  return total, parts
end

-- Which of their slots an item goes in.
local SLOTS_FOR = {
  INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 },
  INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
  INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 },
  INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_2HWEAPON = { 16 },
  INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
  INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}
local SLOT_NAMES = {
  [1] = "head", [2] = "neck", [3] = "shoulders", [5] = "chest", [6] = "waist", [7] = "legs", [8] = "feet",
  [9] = "wrists", [10] = "hands", [11] = "ring", [12] = "ring", [13] = "trinket", [14] = "trinket",
  [15] = "back", [16] = "main hand", [17] = "off hand", [18] = "ranged",
}

-- What each class can use (Forever's classic rules). Armor: 1 cloth, 2 leather, 3 mail, 4 plate,
-- 6 shield, 7 libram, 8 idol, 9 totem; mail and plate from level 40 for those who learn them then.
local ARMOR = {
  WARRIOR = { [1] = true, [2] = true, [3] = true, [4] = 40, [6] = true },
  PALADIN = { [1] = true, [2] = true, [3] = true, [4] = 40, [6] = true, [7] = true },
  HUNTER = { [1] = true, [2] = true, [3] = 40 },
  SHAMAN = { [1] = true, [2] = true, [3] = 40, [6] = true, [9] = true },
  ROGUE = { [1] = true, [2] = true },
  DRUID = { [1] = true, [2] = true, [8] = true },
  PRIEST = { [1] = true }, MAGE = { [1] = true }, WARLOCK = { [1] = true },
}
-- Weapons: 0 one-hand axe, 1 two-hand axe, 2 bow, 3 gun, 4 one-hand mace, 5 two-hand mace,
-- 6 polearm, 7 one-hand sword, 8 two-hand sword, 10 staff, 13 fist, 15 dagger, 16 thrown,
-- 18 crossbow, 19 wand.
local WEAPONS = {
  WARRIOR = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 },
  PALADIN = { 0, 1, 4, 5, 6, 7, 8 },
  HUNTER = { 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 },
  ROGUE = { 2, 3, 4, 7, 13, 15, 16, 18 },
  SHAMAN = { 0, 1, 4, 5, 10, 13, 15 },
  DRUID = { 4, 5, 10, 13, 15 },
  PRIEST = { 4, 10, 15, 19 },
  MAGE = { 7, 10, 15, 19 },
  WARLOCK = { 7, 10, 15, 19 },
}
local weaponSets = {}
for class, list in pairs(WEAPONS) do
  weaponSets[class] = {}
  for _, id in ipairs(list) do weaponSets[class][id] = true end
end

local function canUse(class, level, info)
  if info.classID == 4 then
    local sub = info.subclassID
    if sub == 0 then return true end -- rings, necks, trinkets, held in the off hand
    local rule = ARMOR[class] and ARMOR[class][sub]
    if rule == true then return true end
    if type(rule) == "number" then return (level or 0) >= rule end
    return false
  elseif info.classID == 2 then
    return weaponSets[class] and weaponSets[class][info.subclassID] == true or false
  end
  return false
end

-- Their spec from their class, role and gear. Nil when it can't be told (a class with more
-- than one kind of spec and no role).
local function gearLeans(slots)
  local int, phys = 0, 0
  for _, link in pairs(slots) do
    local stats = itemStats(link)
    if stats then
      int = int + (readable(stats.ITEM_MOD_INTELLECT_SHORT) or 0)
      phys = phys + (readable(stats.ITEM_MOD_AGILITY_SHORT) or 0) + (readable(stats.ITEM_MOD_STRENGTH_SHORT) or 0)
    end
  end
  return int > phys and "caster" or "physical"
end

local function dualWields(slots)
  local off = slots[17] and instant(slots[17])
  return off ~= nil and (off.equipLoc == "INVTYPE_WEAPON" or off.equipLoc == "INVTYPE_WEAPONOFFHAND")
end

local ONE_SPEC = { ROGUE = "rogue", MAGE = "mage", WARLOCK = "warlock", HUNTER = "hunter" }
local function specOf(class, role, slots)
  if ONE_SPEC[class] then return ONE_SPEC[class] end
  if role == "TANK" then
    return ({ WARRIOR = "protection", PALADIN = "protection", DRUID = "bear", SHAMAN = "enhancement" })[class]
  elseif role == "HEALER" then
    return ({ PALADIN = "holy", PRIEST = "holy", SHAMAN = "restoration", DRUID = "restoration" })[class]
  elseif role == "DAMAGER" then
    if class == "WARRIOR" then return dualWields(slots) and "fury" or "arms" end
    if class == "PALADIN" then return "retribution" end
    if class == "PRIEST" then return "shadow" end
    if class == "SHAMAN" then return gearLeans(slots) == "caster" and "elemental" or "enhancement" end
    if class == "DRUID" then return gearLeans(slots) == "caster" and "balance" or "feral" end
  end
  return nil
end
Up.SpecOf = specOf

-- The working for an item against what someone wears: { pct | new, spec, new = score and
-- parts, old = { { slot, link, score, parts } } }, or nil (can't use it, can't tell, or still
-- loading).
local function work(link, class, level, role, slots)
  local info = instant(link)
  local where = info and SLOTS_FOR[info.equipLoc]
  if not where or not canUse(class, level, info) then return nil end
  local spec = specOf(class, role, slots)
  local weights = spec and Up.WEIGHTS[class] and Up.WEIGHTS[class][spec]
  if not weights then return nil end
  local hand = (info.equipLoc == "INVTYPE_WEAPONOFFHAND") and "off" or ((where[1] == 18) and "ranged") or "main"
  local newScore, newParts = score(link, weights, hand)
  if not newScore then return nil end
  local out = { spec = spec, newScore = newScore, newParts = newParts, old = {} }
  -- What it would replace: both hands for a two-hander; the weaker ring or trinket.
  local old, empty
  local function against(slot, h)
    local s, parts = score(slots[slot], weights, h)
    if not s then return false end
    out.old[#out.old + 1] = { slot = slot, link = slots[slot], score = s, parts = parts }
    return s
  end
  if info.equipLoc == "INVTYPE_2HWEAPON" then
    if not slots[16] and not slots[17] then
      empty = true
    else
      local main = slots[16] and against(16, "main")
      local off = slots[17] and against(17, "off")
      if main == false or off == false then return nil end -- still loading
      old = (main or 0) + (off or 0)
    end
  else
    local best
    for _, slot in ipairs(where) do
      if not slots[slot] then
        empty = true -- an empty slot: anything fills it
        break
      end
      local s = against(slot, slot == 17 and "off" or slot == 18 and "ranged" or "main")
      if s == false then return nil end -- their item hasn't loaded yet
      if not old or s < old then old, best = s, #out.old end
    end
    -- Two rings or trinkets: it replaces the weaker one.
    if best and #out.old > 1 then out.old = { out.old[best] } end
  end
  if empty then
    out.old = {}
    if newScore <= 0 then return nil end
    out.new = true
    return out
  end
  if old <= 0 then
    if newScore <= 0 then return nil end
    out.new = true
    return out
  end
  out.pct = (newScore - old) / old * 100
  out.oldScore = old
  return out
end

-- Your own: your gear, class, level and role.
local function workMine(link)
  local _, class = call(UnitClass, "player")
  local level = readable(call(UnitLevel, "player"))
  local role = roleOf("player")
  local slots = wornBy("player")
  return work(link, class, type(level) == "number" and level or nil, role, slots)
end

-- Someone else's: their inspected gear. Nil when Need hasn't seen it (or can't).
local function workTheirs(link, name)
  if not checkRoles() then return nil end
  local unit = unitNamed(name)
  local guid = unit and readable(call(UnitGUID, unit))
  local g = guid and gear[guid]
  if not (g and not g.hidden and g.class) then return nil end
  return work(link, g.class, g.level or readable(call(UnitLevel, unit)), (roleOf(unit)), g.slots)
end

-- The made-up numbers for the made-up players on the test windows. Yours there is real: the
-- test items are real items, scored against what you wear.
local DEMO = {
  [5191] = { Brakka = 18, Grimtusk = -6, Fenwick = 9, Isolde = -14 },   -- Cruel Barb
  [5193] = { Brakka = 11, Grimtusk = 22 },                             -- Cape of the Brotherhood
  [7230] = { Brakka = 15, Grimtusk = -9 },                             -- Smite's Mighty Hammer
  [2271] = { Elowen = 26, Mira = 12, Grimtusk = -40 },                 -- Staff of the Blessed Seer
}

-- What a player in the list gains from the drop: { pct = number, new = bool, exact = bool }, or
-- nil (turned off, can't be told, or they can't use it). exact: yours (your own gear).
function Up.For(drop, p)
  if not Up.On() or type(drop) ~= "table" or type(p) ~= "table" then return nil end
  local link = readable(drop.link)
  if type(link) ~= "string" then return nil end
  local me = N.IsMe(p)
  if drop.demo and not me then
    local id = tonumber(link:match("item:(%d+)"))
    local value = id and DEMO[id] and DEMO[id][p.name]
    return value and { pct = value } or nil
  end
  local key = (me and "me" or tostring(p.name)) .. "|" .. link
  local now = N.Now()
  local hit = cache[key]
  if hit and now - hit.at < KEEP then return hit.value end
  local w = me and workMine(link) or (not me and workTheirs(link, p.name)) or nil
  local value = w and { pct = w.pct, new = w.new, exact = me } or nil
  cache[key] = { at = now, value = value }
  return value
end

-- "+12%" (green), "-22%" (red), "0%" (grey), "new" (green, fills an empty slot); a ~ in front
-- of someone else's (their gear is inspected and their spec guessed).
function Up.Text(value)
  if type(value) ~= "table" then return "" end
  local mark = value.exact and "" or "~"
  if value.new then return "|cff40ff40" .. mark .. L["new"] .. "|r" end
  local pct = value.pct >= 0 and math.floor(value.pct + 0.5) or -math.floor(-value.pct + 0.5)
  if pct >= 1 then return "|cff40ff40" .. mark .. "+" .. pct .. "%|r" end
  if pct <= -1 then return "|cffff4040" .. mark .. pct .. "%|r" end
  return "|cff9d9d9d" .. mark .. "0%|r"
end

-- /needui score [item] (and a name): the working, in chat.
local function partsText(parts)
  local out = {}
  for _, part in ipairs(parts) do
    out[#out + 1] = ("%s %s x %s"):format(STAT_NAMES[part[1]] and L[STAT_NAMES[part[1]]] or part[1], (("%.2f"):format(part[2]):gsub("%.?0+$", "")),
      (("%.3f"):format(part[3]):gsub("%.?0+$", "")))
  end
  return #out > 0 and table.concat(out, ", ") or L["nothing it values"]
end

local function itemName(link)
  return (tostring(link):match("|h%[(.-)%]|h")) or L["the item"]
end

function Up.Explain(link, name)
  if type(link) ~= "string" then return { L["Shift-click an item after /needui score to see how Need scores it."] } end
  local me = not name or name == "" or name:lower() == "me" or name:lower() == "you"
  local w
  if me then
    w = workMine(link)
  else
    w = workTheirs(link, N.PlainName(name) or name)
  end
  local who = me and L["you"] or name
  if not w then
    return { L["%s: no score for %s (can't use it, no role to tell their spec from, or Need hasn't inspected them yet)."]:format(itemName(link), who) }
  end
  local lines = {}
  lines[1] = L["%s for %s (%s):"]:format(itemName(link), who, SPEC_NAMES[w.spec] and L[SPEC_NAMES[w.spec]] or w.spec)
  lines[#lines + 1] = ("  %s = %.1f"):format(partsText(w.newParts), w.newScore)
  if w.new then
    lines[#lines + 1] = "  " .. L["Nothing worn there: new."]
  else
    for _, o in ipairs(w.old) do
      lines[#lines + 1] = "  " .. L["vs %s (%s): %s = %.1f"]:format(itemName(o.link), SLOT_NAMES[o.slot] and L[SLOT_NAMES[o.slot]] or o.slot, partsText(o.parts), o.score)
    end
    lines[#lines + 1] = "  " .. L["%.1f vs %.1f: %s"]:format(w.newScore, w.oldScore, Up.Text({ pct = w.pct, exact = true }))
  end
  return lines
end

function Up.Forget()
  cache, clearIn, byNameAt = {}, nil, -math.huge
end

local events = CreateFrame("Frame")
events:RegisterEvent("INSPECT_READY")
events:RegisterEvent("UNIT_INVENTORY_CHANGED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(_, event, a)
  if event == "INSPECT_READY" then
    if Up.On() then inspected(a) end
  elseif event == "UNIT_INVENTORY_CHANGED" then
    -- Someone changed gear: look again (and your own number changes too).
    local guid = readable(call(UnitGUID, a))
    if type(guid) == "string" and gear[guid] then gear[guid].stale = true end
    cache = {}
  elseif event == "PLAYER_ENTERING_WORLD" then
    blockedIn, pending = nil, nil
    Up.Forget()
  end
end)
Up.events = events
