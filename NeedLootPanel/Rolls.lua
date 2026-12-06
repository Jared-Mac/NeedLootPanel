-- Need: a small box just above the game's Need / Greed window. For each item it lists who
-- picked Need or Greed, the rolls they got, and who got it.
--
-- It only reads. It never rolls, passes or loots anything for you.
--
-- Where the numbers come from: Forever keeps a loot history (C_LootHistory) with every
-- player's choice, roll and the winner. If an item never shows up there, the box falls back
-- to the loot lines in chat ("Need Roll - 54 for [item] by Name").
local _, N = ...
local L = N.L -- the player's language (Locale.lua)

N.LINGER = 2     -- seconds a finished item stays once the winner is known (to start; an option)
N.MAX_ITEMS = 4  -- items shown at once
N.drops = {}     -- items in the box, oldest first
N.recent = {}    -- the last few finished items, for /needui

N.NEED, N.TRANSMOG, N.GREED, N.PASS, N.WAITING = "need", "transmog", "greed", "pass", "waiting"
local ORDER = { need = 1, transmog = 2, greed = 3, pass = 4, waiting = 5 }

-- Forever can hide some values from addons. Hidden ones count as unknown.
local function readable(value)
  if issecretvalue and issecretvalue(value) then return nil end
  return value
end
N.readable = readable

-- Calls a game function if this client has it. Nil if it fails or the answer is hidden.
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b = pcall(fn, ...)
  if not ok then return nil end
  return readable(a), readable(b)
end
N.call = call

-- The game's facts about an item (name, link, quality, ..., bind type 14th), as a table by
-- position, or nil until the item has loaded. Forever has only C_Item.GetItemInfo; the old
-- GetItemInfo is gone (unless another addon puts it back).
local function pack(ok, ...)
  if not ok then return nil end
  return { n = select("#", ...), ... }
end
function N.ItemInfo(item)
  if item == nil then return nil end
  local fn = (type(C_Item) == "table" and type(C_Item.GetItemInfo) == "function" and C_Item.GetItemInfo)
    or (type(GetItemInfo) == "function" and GetItemInfo) or nil
  if not fn then return nil end
  local info = pack(pcall(fn, item))
  if not info or info[1] == nil then return nil end
  return info
end

function N.Now()
  local now = call(GetTime)
  return type(now) == "number" and now or 0
end

local function number(value)
  value = readable(value)
  if type(value) == "number" then return value end
  if type(value) == "string" then return tonumber((value:gsub("[^%d]", ""))) end
end

function N.ItemID(link)
  if type(link) ~= "string" then return nil end
  return tonumber(link:match("item:(%-?%d+)"))
end

-- A name with links, colors and the realm taken off.
function N.PlainName(name)
  if type(name) ~= "string" then return nil end
  name = name:gsub("|Hplayer:[^|]*|h%[?([^%]|]*)%]?|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  name = name:match("^%s*(.-)%s*$")
  name = name:match("^[^-]+") or name
  if name == "" then return nil end
  return name
end

-- Your name. In dungeons and raids Forever can hide names from addons, so the last name the
-- game showed (or the loot history said was you) is kept.
local myName
function N.MyName()
  local name = N.PlainName(call(UnitName, "player"))
  if name then myName = name end
  return myName
end

-- Whether a listed player is you: the loot history marks you, chat lines that say "You" are
-- you, and otherwise it's by name.
function N.IsMe(p)
  if type(p) ~= "table" then return false end
  if p.isSelf then return true end
  local me = N.MyName()
  return me ~= nil and p.name == me
end

-- The class of someone in your group, for their name color.
local function classOf(name)
  local units = { "player" }
  local count = call(GetNumGroupMembers) or 0
  local kind = call(IsInRaid) and "raid" or "party"
  for i = 1, count do units[#units + 1] = kind .. i end
  for _, unit in ipairs(units) do
    if N.PlainName(call(UnitName, unit)) == name then
      local _, class = call(UnitClass, unit)
      return class
    end
  end
end

-- A new preview replaces the last one.
local function clearPreview()
  for i = #N.drops, 1, -1 do
    if N.drops[i].demo then table.remove(N.drops, i) end
  end
end

-- Items -------------------------------------------------------------------------------

local nextID = 0
local function newDrop(link)
  nextID = nextID + 1
  local drop = { id = nextID, link = link, itemID = N.ItemID(link), players = {}, born = N.Now() }
  drop.expireAt = drop.born + 300 -- a roll that never finishes is dropped after 5 minutes
  table.insert(N.drops, drop)
  return drop
end
N.NewDrop = newDrop

-- The oldest unfinished item with this item number that passes the test.
local function findOpen(itemID, test)
  if not itemID then return nil end
  for _, drop in ipairs(N.drops) do
    if not drop.done and not drop.demo and drop.itemID == itemID and test(drop) then return drop end
  end
end

local function boundTo(token)
  for _, drop in ipairs(N.drops) do
    if drop.historyToken == token then return drop end
  end
end

-- Wins this run ------------------------------------------------------------------------------
-- Who has won what since you went into this dungeon or raid, so the group can see who has
-- already had loot. Kept in NeedLootPanelState.run (a /reload keeps it); a different dungeon or raid
-- starts a new run. Going outside and back in (a corpse run) doesn't.

local function run()
  if type(NeedLootPanelState) ~= "table" then return nil end
  if type(NeedLootPanelState.run) ~= "table" or type(NeedLootPanelState.run.wins) ~= "table" then NeedLootPanelState.run = { wins = {} } end
  return NeedLootPanelState.run
end

-- On entering the world: a new dungeon or raid starts a new run.
function N:CheckRun()
  if type(GetInstanceInfo) ~= "function" then return end
  local ok, name, kind, _, _, _, _, _, id = pcall(GetInstanceInfo)
  name, kind, id = ok and readable(name) or nil, ok and readable(kind) or nil, ok and readable(id) or nil
  if kind == nil or kind == "none" or id == nil then return end
  name = type(name) == "string" and name ~= "" and name or nil
  local r = run()
  if r and r.instance ~= id then
    NeedLootPanelState.run = { instance = id, name = name, wins = {}, log = {} }
    if self.History then self.History:Changed() end
  elseif r and name then
    r.name = name
  end
end

local function recordWin(drop)
  if drop.demo or drop.counted or not drop.winner or type(drop.winner.name) ~= "string" then return end
  local r = run()
  if not r then return end
  drop.counted = true
  local list = r.wins[drop.winner.name]
  if type(list) ~= "table" then
    list = {}
    r.wins[drop.winner.name] = list
  end
  list[#list + 1] = type(drop.link) == "string" and drop.link or "?"
end

-- How many items someone has won this run, not counting this one.
function N.WinsBefore(drop, name)
  local r = type(NeedLootPanelState) == "table" and NeedLootPanelState.run
  local list = type(r) == "table" and type(r.wins) == "table" and r.wins[name]
  local n = type(list) == "table" and #list or 0
  if drop and drop.counted and drop.winner and drop.winner.name == name then n = n - 1 end
  return math.max(0, n)
end

-- Roll history -------------------------------------------------------------------------------
-- Every finished roll this run, oldest first, in NeedLootPanelState.run.log (a /reload keeps it), for the
-- history window. Each one: when it finished, the item, the boss it came from, who won and
-- everyone's pick. Those who never picked are left out.

N.LOG_MAX = 400 -- the oldest go after this many (a long raid has far fewer)

-- The wall clock, for the times in the history.
function N.Clock()
  local t = call(time)
  return type(t) == "number" and t or nil
end

-- The name of the boss fight a loot history item came from.
local bossNames = {}
local function bossName(enc)
  if enc == nil then return nil end
  if bossNames[enc] then return bossNames[enc] end
  local H = C_LootHistory
  local info = H and call(H.GetInfoForEncounter, enc)
  local name = type(info) == "table" and readable(info.encounterName)
  if type(name) == "string" and name ~= "" then
    bossNames[enc] = name
    return name
  end
end

-- Fills a history entry from an item: its rolls can still fill in after the winner is known.
local function fillEntry(e, drop)
  e.link = type(drop.link) == "string" and drop.link or e.link
  e.id = drop.itemID or e.id
  if drop.icon ~= nil then e.icon = drop.icon end
  if type(drop.quality) == "number" then e.q = drop.quality end
  e.boss = e.boss or bossName(drop.enc)
  e.passed = drop.allPassed or nil
  local w = drop.winner
  e.wn, e.wc, e.wme = w and w.name or nil, w and w.class or nil, w and (w.isSelf or N.IsMe(w)) or nil
  local players = {}
  for _, p in ipairs(drop.players) do
    if p.kind ~= N.WAITING or p.winner then
      players[#players + 1] = { n = p.name, c = p.class, k = p.kind, s = p.spec, r = p.roll,
        w = p.winner or nil, me = N.IsMe(p) or nil, st = p.state }
    end
  end
  e.players = players
end

local function recordLog(drop)
  if drop.demo or not drop.done or not (drop.winner or drop.allPassed) then return end
  local r = run()
  if not r then return end
  if type(r.log) ~= "table" then r.log = {} end
  local e = drop.logEntry
  if not e then
    e = { t = N.Clock() }
    drop.logEntry = e
    r.log[#r.log + 1] = e
    while #r.log > N.LOG_MAX do table.remove(r.log, 1) end
  end
  fillEntry(e, drop)
  N.ArchiveRoll(e)
  if N.History then N.History:Changed() end
end

-- This run's history, oldest first.
function N.Log()
  local r = type(NeedLootPanelState) == "table" and NeedLootPanelState.run
  return type(r) == "table" and type(r.log) == "table" and r.log or {}
end

-- The name of the dungeon or raid this run is in, if known.
function N.RunName()
  local r = type(NeedLootPanelState) == "table" and NeedLootPanelState.run
  return type(r) == "table" and type(r.name) == "string" and r.name or nil
end

function N:CheckDone(drop)
  if not drop.done and (drop.winner or drop.allPassed) then
    drop.done = true
    drop.doneAt = N.Now()
  end
  if drop.winner then recordWin(drop) end
  recordLog(drop)
end

function N:Changed()
  if self.Panel then self.Panel:Refresh() end
end

-- Who picked what, best first: Need, then Greed, each by roll. Also who's still choosing
-- and how many passed.
function N.Rows(drop)
  local rolled, waiting, passed = {}, {}, 0
  for _, p in ipairs(drop.players) do
    if p.kind == N.WAITING then
      waiting[#waiting + 1] = p.name
    elseif p.kind == N.PASS then
      passed = passed + 1
    else
      rolled[#rolled + 1] = p
    end
  end
  table.sort(rolled, function(a, b)
    local aw, bw = a.winner == true, b.winner == true
    if aw ~= bw then return aw end
    if ORDER[a.kind] ~= ORDER[b.kind] then return ORDER[a.kind] < ORDER[b.kind] end
    local ra, rb = a.roll or -1, b.roll or -1
    if ra ~= rb then return ra > rb end
    return a.name < b.name
  end)
  return rolled, waiting, passed
end

-- The game's loot history --------------------------------------------------------------

local function kindOf(state)
  state = readable(state)
  local S = (Enum and Enum.EncounterLootDropRollState) or {}
  local needMain, needOff = S.NeedMainSpec or 0, S.NeedOffSpec or 1
  if state == needMain or state == needOff then return N.NEED end
  if state == (S.Transmog or 2) then return N.TRANSMOG end
  if state == (S.Greed or 3) then return N.GREED end
  if state == (S.Pass or 5) then return N.PASS end
  return N.WAITING
end

-- Need rolls come as main spec or off spec (main spec beats off spec). Nil for other picks.
local function specOf(state)
  state = readable(state)
  local S = (Enum and Enum.EncounterLootDropRollState) or {}
  if state == (S.NeedMainSpec or 0) then return "main" end
  if state == (S.NeedOffSpec or 1) then return "off" end
end

local function finished(info)
  return type(readable(info.winner)) == "table" or readable(info.allPassed) == true
end

function N:ApplyHistory(drop, info)
  drop.fromHistory = true
  local link = readable(info.itemHyperlink)
  if type(link) == "string" then
    drop.link = link
    drop.itemID = N.ItemID(link) or drop.itemID
  end
  local players = {}
  local list = readable(info.rollInfos)
  if type(list) == "table" then
    for _, r in ipairs(list) do
      local name = type(r) == "table" and N.PlainName(readable(r.playerName))
      if name then
        local class = readable(r.playerClass)
        local state = readable(r.state)
        players[#players + 1] = {
          name = name,
          class = type(class) == "string" and class or nil,
          kind = kindOf(r.state),
          spec = specOf(r.state),
          -- The game's own number (0 main spec Need, 1 off spec Need, 3 Greed, 5 Pass), kept
          -- in the roll history so real rolls can be checked against what Need showed.
          state = type(state) == "number" and state or nil,
          roll = number(r.roll),
          winner = readable(r.isWinner) == true,
          isSelf = readable(r.isSelf) == true or nil,
        }
        if readable(r.isSelf) == true then myName = name end
      end
    end
  end
  -- An empty or hidden list keeps what the loot lines in chat said instead.
  drop.historyRows = #players > 0
  if drop.historyRows then
    drop.players = players
  else
    players = drop.players
  end
  drop.winner = nil
  local w = readable(info.winner)
  local winnerName = type(w) == "table" and N.PlainName(readable(w.playerName))
  for _, p in ipairs(players) do
    if p.winner or p.name == winnerName then
      p.winner = true
      drop.winner = { name = p.name, class = p.class, isSelf = p.isSelf }
    end
  end
  if winnerName and not drop.winner then
    local class = readable(w.playerClass)
    drop.winner = { name = winnerName, class = type(class) == "string" and class or nil,
      isSelf = readable(w.isSelf) == true or nil }
  end
  drop.allPassed = readable(info.allPassed) == true
  self:CheckDone(drop)
end

-- Forever can reuse a list key. Keep the item, start time and occurrence
-- together, and assign unclaimed copies in the order their roll windows opened.
local function encounterRows(enc, eventKey)
  local api = C_LootHistory
  local drops = call(api.GetSortedDropsForEncounter, enc)
  local rows, seen, matching = {}, {}, 0
  local function add(info, fallback)
    if type(readable(info)) ~= "table" then return end
    local link = readable(info.itemHyperlink)
    local id = N.ItemID(link)
    local key = readable(info.lootListKey) or readable(info.lootListID) or fallback
    if type(key) ~= "number" or not id then return end
    local stamp = readable(info.startTime)
    local token = table.concat({enc, key, id, type(stamp)=="number" and stamp or ""}, "/")
    seen[token] = (seen[token] or 0)+1
    rows[#rows+1] = {info=info, enc=enc, key=key, id=id, order=#rows+1, token=token.."/"..seen[token]}
    if key == eventKey then matching = matching+1 end
  end
  for _, info in ipairs(type(drops)=="table" and drops or {}) do add(info) end
  if eventKey and matching == 0 then add(call(api.GetSortedInfoForDrop, enc, eventKey), eventKey) end
  if eventKey and matching == 1 then
    local detail = call(api.GetSortedInfoForDrop, enc, eventKey)
    if type(detail) == "table" then
      for _, row in ipairs(rows) do
        if row.key == eventKey and row.id == N.ItemID(readable(detail.itemHyperlink))
          and (finished(detail) or not finished(row.info)) then row.info = detail end
      end
    end
  end
  table.sort(rows, function(a,b)
    if a.key ~= b.key then return a.key < b.key end
    return a.order < b.order
  end)
  return rows
end

local function attach(drop, row)
  drop.enc, drop.key, drop.historyToken = row.enc, row.key, row.token
  N:ApplyHistory(drop, row.info)
end

function N:BindFromHistory(drop)
  local api = C_LootHistory
  local encounters = api and call(api.GetAllEncounterInfos)
  if type(encounters) ~= "table" then return end
  for _, e in ipairs(encounters) do
    local enc = type(e)=="table" and readable(e.encounterID)
    if type(enc)=="number" then
      for _, row in ipairs(encounterRows(enc)) do
        if row.id == drop.itemID and not finished(row.info) and not boundTo(row.token) then
          attach(drop, row)
          return true
        end
      end
    end
  end
end

function N:OnHistoryDrop(enc, key)
  enc, key = readable(enc), readable(key)
  if type(enc)~="number" or type(key)~="number" or not C_LootHistory then return end
  for _, row in ipairs(encounterRows(enc, key)) do
    local drop = boundTo(row.token)
    if not drop and (row.key == key or not finished(row.info)) then
      drop = findOpen(row.id, function(d) return not d.historyToken end)
      if not drop and row.key == key and not finished(row.info) then
        drop = newDrop(readable(row.info.itemHyperlink))
      end
    end
    if drop and not (drop.done and not finished(row.info)) then attach(drop, row) end
  end
  self:Changed()
end

-- A roll window opened ------------------------------------------------------------------

-- Reads a roll window's item: icon, quality and whether it binds on pickup.
local function rollItemInfo(rollID)
  if type(GetLootRollItemInfo) ~= "function" then return nil end
  local ok, icon, _, _, quality, bindOnPickUp = pcall(GetLootRollItemInfo, rollID)
  if not ok then return nil end
  return readable(icon), readable(quality), readable(bindOnPickUp)
end

-- rollTime is in milliseconds, as START_LOOT_ROLL gives it.
function N:OnStartRoll(rollID, rollTime)
  rollID = readable(rollID)
  if not rollID then return end
  clearPreview()
  for _, drop in ipairs(self.drops) do
    if drop.rollID == rollID then return end
  end
  local link = call(GetLootRollItemLink, rollID)
  link = type(link) == "string" and link or nil
  local drop = findOpen(N.ItemID(link), function(d) return d.rollID == nil end)
  if not drop then
    drop = newDrop(link)
    self:BindFromHistory(drop)
  end
  drop.rollID = rollID
  -- The game's Need / Greed window is up for it until CANCEL_LOOT_ROLL.
  drop.open = true
  local ms = readable(rollTime)
  if type(ms) ~= "number" or ms <= 0 then
    local left = call(GetLootRollTimeLeft, rollID)
    ms = (type(left) == "number" and left > 0) and left or 60000
  end
  drop.rollTime = ms / 1000
  drop.rollEnds = N.Now() + drop.rollTime
  local icon, quality, bop = rollItemInfo(rollID)
  if icon then drop.icon = icon end
  if type(quality) == "number" then drop.quality = quality end
  if bop ~= nil then drop.bop = bop and true or false end
  self:Changed()
end

-- The game closed the window for a roll: you picked, or the time ran out.
-- all: every window closed at once (CANCEL_ALL_LOOT_ROLLS).
function N:OnRollClosed(rollID, all)
  rollID = readable(rollID)
  if rollID == nil and not all then return end
  local changed = false
  for _, drop in ipairs(self.drops) do
    if drop.open and (all or drop.rollID == rollID) then
      drop.open = false
      changed = true
    end
  end
  if changed then self:Changed() end
end

-- Loot lines in chat (only used when the loot history doesn't have the item) ------------

-- The [Loot] link the game puts in front of its loot lines (and a "[View Loot Rolls]" one at
-- the end, on some). Forever's formats have them built in: "|HlootHistory:%d|h[Loot]|h: %s won: %s".
-- French puts a space before the colon ("[Butin]|h : ").
local LOOT_LINK = "|HlootHistory:[^|]*|h.-|h%s*:?%s*"

-- A Blizzard chat format ("%s won: %s", or "%2$s" in some languages) as a Lua pattern. The
-- [Loot] links come off first (lines lose them too), and what's left is counted from 1.
function N.ChatPattern(format)
  if type(format) ~= "string" then return nil end
  format = format:gsub(LOOT_LINK, ""):gsub("%s+$", "")
  if format == "" then return nil end
  local out, order, i = {}, {}, 1
  while i <= #format do
    local c = format:sub(i, i)
    if c == "%" then
      local position, kind = format:match("^%%(%d)%$([sd])", i)
      local skip = 4
      if not kind then
        kind, skip = format:match("^%%([sd])", i), 2
      end
      if kind then
        order[#order + 1] = tonumber(position) or (#order + 1)
        out[#out + 1] = kind == "d" and "([%d%.,]+)" or "(.-)"
        i = i + skip
      else
        out[#out + 1] = "%%"
        i = i + (format:sub(i + 1, i + 1) == "%" and 2 or 1)
      end
    elseif c:find("[%(%)%.%+%-%*%?%[%]%^%$]") then
      out[#out + 1] = "%" .. c
      i = i + 1
    else
      out[#out + 1] = c
      i = i + 1
    end
  end
  -- With the [Loot] link's number gone, "%2$s ... %3$s" is the first and second of what's left.
  local sorted = {}
  for k, v in ipairs(order) do sorted[k] = v end
  table.sort(sorted)
  local rank = {}
  for k, v in ipairs(sorted) do rank[v] = rank[v] or k end
  for k, v in ipairs(order) do order[k] = rank[v] end
  return { pattern = table.concat(out) .. "$", order = order }
end

-- The arguments of a chat line, or nil. The game can put a tag like "[Loot]: " in front.
function N.ChatMatch(compiled, line)
  if not compiled or type(line) ~= "string" then return nil end
  line = line:gsub(LOOT_LINK, ""):gsub("^%[[^%]]+%]:%s*", ""):gsub("%s+$", "")
  local captures = { line:match("^" .. compiled.pattern) }
  if #captures == 0 then captures = { line:match(compiled.pattern) } end
  if #captures == 0 then return nil end
  local args = {}
  for k, index in ipairs(compiled.order) do args[index] = captures[k] end
  return args
end

-- Each rule: { format, what it means, name argument ("self" for you), item argument, roll
-- argument }. More specific lines come first ("You won" before "%s won"). get: a format by its
-- name (the game's own, in the player's language, unless a test hands others).
function N.ChatRules(get)
  local function f(name, english)
    local format = get(name)
    if type(format) ~= "string" then format = english end
    return N.ChatPattern(format)
  end
  return {
    { f("LOOT_ROLL_YOU_WON", "You won: %s"), "won", "self", 1 },
    { f("LOOT_ROLL_WON", "%s won: %s"), "won", 1, 2 },
    { f("LOOT_ROLL_ALL_PASSED", "Everyone passed on: %s"), "allpassed", nil, 1 },
    { f("LOOT_ROLL_ROLLED_NEED_ROLE_BONUS"), N.NEED, 3, 2, 1 },
    { f("LOOT_ROLL_ROLLED_NEED", "Need Roll - %d for %s by %s"), N.NEED, 3, 2, 1 },
    { f("LOOT_ROLL_ROLLED_TRANSMOG"), N.TRANSMOG, 3, 2, 1 },
    { f("LOOT_ROLL_ROLLED_GREED", "Greed Roll - %d for %s by %s"), N.GREED, 3, 2, 1 },
    { f("LOOT_ROLL_ROLLED_DE", "Disenchant Roll - %d for %s by %s"), N.GREED, 3, 2, 1 },
    { f("LOOT_ROLL_NEED_SELF", "You have selected Need for: %s"), N.NEED, "self", 1 },
    { f("LOOT_ROLL_TRANSMOG_SELF"), N.TRANSMOG, "self", 1 },
    { f("LOOT_ROLL_GREED_SELF", "You have selected Greed for: %s"), N.GREED, "self", 1 },
    { f("LOOT_ROLL_DISENCHANT_SELF"), N.GREED, "self", 1 },
    { f("LOOT_ROLL_PASSED_SELF_AUTO", "You automatically passed on: %s because you cannot loot that item."), N.PASS, "self", 1 },
    { f("LOOT_ROLL_PASSED_SELF", "You passed on: %s"), N.PASS, "self", 1 },
    { f("LOOT_ROLL_NEED", "%s has selected Need for: %s"), N.NEED, 1, 2 },
    { f("LOOT_ROLL_TRANSMOG"), N.TRANSMOG, 1, 2 },
    { f("LOOT_ROLL_GREED", "%s has selected Greed for: %s"), N.GREED, 1, 2 },
    { f("LOOT_ROLL_DISENCHANT"), N.GREED, 1, 2 },
    { f("LOOT_ROLL_PASSED_AUTO", "%s automatically passed on: %s because he cannot loot that item."), N.PASS, 1, 2 },
    { f("LOOT_ROLL_PASSED_AUTO_FEMALE", "%s automatically passed on: %s because she cannot loot that item."), N.PASS, 1, 2 },
    { f("LOOT_ROLL_PASSED", "%s passed on: %s"), N.PASS, 1, 2 },
    -- "You have rolled Greed - 45 for: [item]": only hidden, the loot history has your roll.
    { f("LOOT_ROLL_LOST_ROLL"), "rolled", "self", 3, 2 },
  }
end

local rules
local function chatRules()
  if not rules then rules = N.ChatRules(function(name) return readable(_G[name]) end) end
  return rules
end

-- What a loot line says: { kind, who, item, roll, mine }, or nil for a line that isn't about a
-- roll. Some languages put the item before the player without numbering them ("Разыгрывается:
-- [item]. Mira: ..."), so whichever of the two holds the item link is the item.
function N.ReadChat(line, list)
  line = readable(line)
  if type(line) ~= "string" or not line:find("item:", 1, true) then return nil end
  for _, rule in ipairs(list or chatRules()) do
    local args = rule[1] and N.ChatMatch(rule[1], line)
    if args then
      local mine = rule[3] == "self"
      local who = (not mine and rule[3]) and args[rule[3]] or nil
      local item = args[rule[4]]
      if type(who) == "string" and type(item) == "string"
          and not item:find("item:", 1, true) and who:find("item:", 1, true) then
        who, item = item, who
      end
      return { kind = rule[2], who = who, item = item, roll = rule[5] and number(args[rule[5]]) or nil, mine = mine }
    end
  end
end

-- A loot line about a roll (a pick, a roll or a winner), not "You receive loot".
function N.IsRollLine(line)
  line = readable(line)
  if type(line) ~= "string" then return false end
  if line:find("|HlootHistory:", 1, true) then return true end
  for _, rule in ipairs(chatRules()) do
    if rule[1] and N.ChatMatch(rule[1], line) then return true end
  end
  return false
end

-- A pick or a roll line ("Brakka has selected Need", "Need Roll - 54 for ... by Brakka"),
-- the ones the "Hide roll messages in chat" option hides. Who won (or that everyone
-- passed) isn't one, so the result still shows in chat.
function N.IsRollSpam(line, list)
  local said = N.ReadChat(line, list)
  return said ~= nil and said.kind ~= "won" and said.kind ~= "allpassed"
end

function N:OnLootChat(line)
  local said = N.ReadChat(line)
  if not said or said.kind == "rolled" then return end
  -- "You ..." lines are you, even when the game hides your name.
  local name = said.mine and (N.MyName() or "You") or (said.who and N.PlainName(said.who))
  self:ApplyChat(said.kind, name, said.item, said.roll, said.mine)
end

-- Chat fills in items the loot history doesn't have, or has no readable rolls for.
local function chatCanFill(d)
  return not d.demo and (not d.fromHistory or not d.historyRows)
end

-- The item a loot line is about: one still rolling, or else one that just finished (its
-- roll lines can arrive after the loot history has already named the winner).
local function chatDrop(itemID)
  if not itemID then return end
  local open
  for _, d in ipairs(N.drops) do
    if d.itemID == itemID and not d.demo then
      if open then return end -- chat does not identify which copy was rolled on
      open = d
    end
  end
  if open then return chatCanFill(open) and open or nil end

end

function N:ApplyChat(kind, name, item, roll, mine)
  local drop = chatDrop(N.ItemID(item))
  if not drop then return end
  local function player()
    for _, p in ipairs(drop.players) do
      if p.name == name or (mine and p.isSelf) then return p end
    end
    local p = { name = name, kind = N.WAITING, class = classOf(name), isSelf = mine or nil }
    table.insert(drop.players, p)
    return p
  end
  if kind == "allpassed" then
    drop.allPassed = true
  elseif name then
    local p = player()
    if kind == "won" then
      p.winner = true
      drop.winner = { name = name, class = p.class, isSelf = p.isSelf }
    elseif drop.winner and drop.winner.name == name then
      p.kind = kind
      p.winner = true
      if roll then p.roll = roll end
    else
      p.kind = kind
      if roll then p.roll = roll end
    end
  end
  self:CheckDone(drop)
  self:Changed()
end

-- Housekeeping -------------------------------------------------------------------------

local function remember(drop)
  if drop.demo or not drop.done then return end
  for _, d in ipairs(N.recent) do
    if d == drop then return end
  end
  table.insert(N.recent, drop)
  while #N.recent > N.MAX_ITEMS do table.remove(N.recent, 1) end
end

-- Takes out items that finished a while ago. True if anything went.
function N:Prune()
  local now, keep, changed = N.Now(), {}, false
  -- How long a finished item stays: the player's choice in the options.
  local linger = (N.Get and N.Get("linger")) or N.LINGER
  for _, drop in ipairs(self.drops) do
    -- A window the game never said it closed is shut once its time is up.
    if drop.open and drop.rollEnds and now > drop.rollEnds + 2 then
      drop.open = false
      changed = true
    end
    local old = (drop.done and now - drop.doneAt > linger) or (not drop.done and now > drop.expireAt)
    if old then
      remember(drop)
      changed = true
    else
      keep[#keep + 1] = drop
    end
  end
  self.drops = keep
  return changed
end

-- While your mouse is on the box, what it's on doesn't go away (keep: just those items, as a
-- set; nil: all of them), and moving off starts the finished items' countdown again.
function N:Hold(keep)
  local now = N.Now()
  for _, drop in ipairs(self.drops) do
    if drop.done and (keep == nil or keep[drop]) then drop.doneAt = math.max(drop.doneAt, now) end
  end
end

-- What the box shows: the newest few items you haven't closed.
function N:Visible()
  self:Prune()
  local list = {}
  for _, drop in ipairs(self.drops) do
    if not drop.hidden then list[#list + 1] = drop end
  end
  while #list > N.MAX_ITEMS do table.remove(list, 1) end
  return list
end

-- Closes one card, or all of them.
function N:Dismiss(only)
  for _, drop in ipairs(self.drops) do
    if only == nil or drop == only then drop.hidden = true end
  end
  self:Changed()
end

-- /needui: the last results again. False if there's nothing to show. With After I pick: Hide,
-- the items it hid come back too (as lines).
function N:Reopen()
  local any, now = false, N.Now()
  local hiding = N.Get("picked") == "hide"
  for _, drop in ipairs(self.drops) do
    if drop.hidden or (hiding and not drop.open and not drop.reopened) then
      drop.hidden = false
      drop.reopened = true
      any = true
    end
  end
  for _, drop in ipairs(self.recent) do
    local inBox = false
    for _, d in ipairs(self.drops) do
      if d == drop then inBox = true end
    end
    if not inBox then
      drop.hidden, drop.doneAt, drop.reopened = false, now, true
      table.insert(self.drops, drop)
      any = true
    end
  end
  table.sort(self.drops, function(a, b) return a.id < b.id end)
  if any then self:Changed() end
  return any
end

-- /needui test: a made-up roll in a full 40-player raid, to see how it looks and try the
-- scrolling. /needui test 5 plays it in a five-player group instead.
local RAIDERS = {
  { "Aldric", "PALADIN" }, { "Bryn", "DRUID" }, { "Caelum", "MAGE" }, { "Dorna", "SHAMAN" },
  { "Eldrin", "WARLOCK" }, { "Fenwick", "ROGUE" }, { "Gorrim", "WARRIOR" }, { "Halla", "PRIEST" },
  { "Isolde", "HUNTER" }, { "Jorrik", "PALADIN" }, { "Kaelen", "DRUID" }, { "Lyra", "MAGE" },
  { "Morgath", "WARLOCK" }, { "Nessa", "SHAMAN" }, { "Orrin", "WARRIOR" }, { "Pell", "ROGUE" },
  { "Quill", "HUNTER" }, { "Rhea", "PRIEST" }, { "Soren", "MAGE" }, { "Thane", "WARRIOR" },
  { "Ulla", "DRUID" }, { "Varek", "WARLOCK" }, { "Wren", "HUNTER" }, { "Xander", "PALADIN" },
  { "Yara", "PRIEST" }, { "Zoltan", "SHAMAN" }, { "Ashka", "ROGUE" }, { "Borin", "WARRIOR" },
  { "Celes", "MAGE" }, { "Drask", "WARLOCK" }, { "Elva", "DRUID" }, { "Faren", "HUNTER" },
  { "Gilda", "PRIEST" }, { "Hask", "SHAMAN" }, { "Ivra", "PALADIN" },
}

-- Classes that can't use a sword at all.
local NO_SWORDS = { DRUID = true, SHAMAN = true, PRIEST = true }

-- Plays a preview's steps over time (all at once when there's no timer, as in the tests).
local function play(steps)
  N:Changed()
  local after = C_Timer and C_Timer.After
  for _, step in ipairs(steps) do
    if after then
      after(step[1], function() step[2]() N:Changed() end)
    else
      step[2]()
    end
  end
  if not after then N:Changed() end
end



local function previewCast()
  local me = N.MyName() or "You"
  local _, myClass = call(UnitClass, "player")
  return { { "Brakka", "WARRIOR" }, { me, myClass }, { "Elowen", "PRIEST" }, { "Grimtusk", "HUNTER" }, { "Mira", "MAGE" } }
end

-- Previews you can play. The test window's Need / Greed / Pass buttons work on these made-up
-- items only, never on real loot. Everyone else picks on a script. Once you pick (or the
-- timer runs out, when you get the pick the script had for you), the rolls come in and the
-- winner is worked out the way the game does it: main spec Need, then off spec Need, then
-- Greed, highest roll first.
N.PREVIEW_TIME = 10 -- seconds on a test window's timer

local RANK = { [N.NEED] = 1, [N.TRANSMOG] = 2, [N.GREED] = 3 }

local function finishPreview(drop)
  local plan = drop.plan
  if drop.done or not plan then return end
  for i, pick in pairs(plan.picks) do
    local p = drop.players[i]
    if p and p.kind == N.WAITING then p.kind, p.spec = pick[1], pick[2] end
  end
  for i, roll in pairs(plan.rolls) do
    local p = drop.players[i]
    if p and p.kind ~= N.PASS and p.kind ~= N.WAITING then p.roll = roll end
  end
  local best, bestRank
  for _, p in ipairs(drop.players) do
    local rank = RANK[p.kind]
    if rank and p.roll then
      if p.kind == N.NEED and p.spec == "off" then rank = rank + 0.5 end
      if not best or rank < bestRank or (rank == bestRank and p.roll > best.roll) then best, bestRank = p, rank end
    end
  end
  if best then
    best.winner = true
    drop.winner = { name = best.name, class = best.class, isSelf = best.isSelf }
  else
    drop.allPassed = true
  end
  N:CheckDone(drop)
end
N.FinishPreview = finishPreview

-- The steps for one test item: everyone else's picks at their times, and the result when the
-- timer runs out. picks and rolls are by player number; times leave you out (you click).
local function previewSteps(drop, picks, rolls, times, steps)
  drop.plan = { picks = picks, rolls = rolls }
  local mine = {}
  for i, at in pairs(times) do
    local p, pick = drop.players[i], picks[i]
    mine[#mine + 1] = { at, function()
      if p.kind == N.WAITING and not drop.done then p.kind, p.spec = pick[1], pick[2] end
    end }
  end
  table.sort(mine, function(a, b) return a[1] < b[1] end)
  for _, step in ipairs(mine) do steps[#steps + 1] = step end
  steps[#steps + 1] = { drop.rollTime, function() finishPreview(drop) end }
  return steps
end

-- You click Need, Greed or Pass on a test window. Only ever on a made-up item.
function N:DemoPick(drop, kind)
  if not (drop and drop.demo and drop.plan) or drop.done then return false end
  if kind ~= N.NEED and kind ~= N.GREED and kind ~= N.PASS then return false end
  local picked = false
  for i, p in ipairs(drop.players) do
    if p.isSelf and p.kind == N.WAITING then
      p.kind, p.spec = kind, kind == N.NEED and "main" or nil
      drop.plan.rolls[i] = kind ~= N.PASS and math.random(1, 100) or nil
      picked = true
    end
  end
  if not picked then return false end
  self:Changed()
  -- The rest of the table picks quickly, and the result comes in a moment later.
  local after = C_Timer and C_Timer.After
  if after then
    after(1.2, function()
      finishPreview(drop)
      N:Changed()
    end)
  else
    finishPreview(drop)
    self:Changed()
  end
  return true
end

function N:Demo(size)
  size = size == 5 and 5 or 40
  clearPreview()
  local drop = newDrop("|cff0070dd|Hitem:5191|h[Cruel Barb]|h|r")
  drop.demo = true
  drop.bop = true
  drop.quality = 3
  drop.rollTime, drop.rollEnds = N.PREVIEW_TIME, N.Now() + N.PREVIEW_TIME
  local cast = previewCast()
  for i = 1, size - 5 do cast[#cast + 1] = RAIDERS[i] end
  for _, c in ipairs(cast) do
    table.insert(drop.players, { name = c[1], class = c[2], kind = N.WAITING })
  end
  drop.players[2].isSelf = true
  -- Brakka the warrior Needs for main spec, Grimtusk the hunter for off spec, Mira greeds,
  -- Elowen passes. If you don't pick in time, you greed.
  local picks = { [1] = { N.NEED, "main" }, [2] = { N.GREED }, [3] = { N.PASS }, [4] = { N.NEED, "off" }, [5] = { N.GREED } }
  local rolls = { [1] = 87, [2] = 18, [4] = 42, [5] = 63 }
  local times = { [1] = 0.8, [5] = 1.4, [3] = 2.0, [4] = 3.2 }
  -- The rest of the raid picks the way people would for Cruel Barb (a one-hand sword with
  -- attack power): Fenwick the rogue Needs it for main spec, Isolde the hunter for off spec
  -- (a higher roll that still loses to main spec). Classes that can't use swords pass,
  -- everyone else greeds, and five never pick in time.
  for j = 1, size - 5 do
    local i, who = 5 + j, drop.players[5 + j]
    if who.name == "Fenwick" then
      picks[i], rolls[i] = { N.NEED, "main" }, 55
    elseif who.name == "Isolde" then
      picks[i], rolls[i] = { N.NEED, "off" }, 90
    elseif j > 30 then
      picks[i] = nil
    elseif NO_SWORDS[who.class] then
      picks[i] = { N.PASS }
    else
      picks[i], rolls[i] = { N.GREED }, (j * 37) % 98 + 1
    end
    if picks[i] then times[i] = 0.3 + j * 0.1 end
  end
  play(previewSteps(drop, picks, rolls, times, {}))
end

-- Multi Loot Drop: four items at once in a five-player group (a big pull), so you can see
-- how several rolls stack, shrink and clear. Pick on each one yourself.
-- Each: item, name, the picks of Brakka, you (if you don't pick in time), Elowen, Grimtusk
-- and Mira, with their rolls. The staff is a world drop that binds when equipped (so its line
-- shows BOE, and its price from your auction addon); the rest bind on pickup. Grimtusk rolls a
-- 1 on the hammer and Mira a 100 on the staff, to show the effects for those.
local MULTI = {
  { 5191, "Cruel Barb", { { N.NEED, "main", 87 }, { N.GREED, nil, 18 }, { N.PASS }, { N.NEED, "off", 42 }, { N.GREED, nil, 63 } } },
  { 5193, "Cape of the Brotherhood", { { N.NEED, "off", 30 }, { N.GREED, nil, 12 }, { N.PASS }, { N.NEED, "main", 71 }, { N.GREED, nil, 55 } } },
  { 7230, "Smite's Mighty Hammer", { { N.NEED, "main", 64 }, { N.GREED, nil, 91 }, { N.PASS }, { N.GREED, nil, 1 }, { N.PASS } } },
  { 2271, "Staff of the Blessed Seer", { { N.PASS }, { N.GREED, nil, 58 }, { N.NEED, "main", 40 }, { N.PASS }, { N.NEED, "main", 100 } }, boe = true },
}

function N:DemoMulti()
  clearPreview()
  local cast, steps, now = previewCast(), {}, N.Now()
  for k, item in ipairs(MULTI) do
    local drop = newDrop(("|cff0070dd|Hitem:%d|h[%s]|h|r"):format(item[1], item[2]))
    drop.demo, drop.bop, drop.quality = true, not item.boe, 3
    -- Each item's timer runs out a little after the one before.
    drop.rollTime = N.PREVIEW_TIME + 2 + (k - 1) * 0.6
    drop.rollEnds = now + drop.rollTime
    for _, c in ipairs(cast) do
      table.insert(drop.players, { name = c[1], class = c[2], kind = N.WAITING })
    end
    drop.players[2].isSelf = true
    local picks, rolls, times = {}, {}, {}
    for j, pick in ipairs(item[3]) do
      picks[j] = { pick[1], pick[2] }
      rolls[j] = pick[3]
      if j ~= 2 then times[j] = 0.4 + (k - 1) * 0.3 + j * 0.25 end
    end
    previewSteps(drop, picks, rolls, times, steps)
  end
  table.sort(steps, function(a, b) return a[1] < b[1] end)
  play(steps)
end

-- The history's example, for the preview's book button: a made-up four-hour raid with the
-- preview's 40 players. Never saved.
-- Each item: { id, quality, name, classes that Need it for main spec, for off spec }, from
-- the items' classic stats (Wowhead). Everyone else greeds or passes.
local SAMPLE = {
  { "Rhahk'Zor", { { 872, 2, "Rockslicer", "WARRIOR", "PALADIN SHAMAN" } } },               -- two-hand axe, strength
  { "Sneed's Shredder", { { 1937, 2, "Buzz Saw", "ROGUE", "WARRIOR HUNTER" } } },            -- one-hand sword, strength, agility
  { nil, { { 5443, 3, "Gold-plated Buckler", "", "" } } },                                   -- shield: nobody wanted it
  { "Gilnid", { { 1156, 3, "Lavishly Jeweled Ring", "MAGE WARLOCK", "HUNTER" },              -- ring, intellect, agility
                { 5199, 2, "Smelting Pants", "DRUID", "SHAMAN" } } },                        -- leather, stamina, spirit
  { "Mr. Smite", { { 5196, 2, "Smite's Reaver", "SHAMAN", "WARRIOR PALADIN" },               -- one-hand axe, strength
                   { 7230, 3, "Smite's Mighty Hammer", "WARRIOR PALADIN", "SHAMAN DRUID" } } }, -- two-hand mace, strength
  { "Captain Greenskin", { { 5200, 2, "Impaling Harpoon", "HUNTER", "WARRIOR" },             -- polearm, agility
                           { 5201, 3, "Emberstone Staff", "PRIEST MAGE WARLOCK", "DRUID" } } }, -- staff, intellect, spirit
  { "Edwin VanCleef", { { 5193, 3, "Cape of the Brotherhood", "ROGUE HUNTER", "DRUID" },     -- cloak, agility
                        { 5191, 3, "Cruel Barb", "WARRIOR ROGUE", "PALADIN HUNTER" } } },    -- one-hand sword, attack power
}
local function listed(classes, class)
  return type(class) == "string" and (" " .. classes .. " "):find(" " .. class .. " ", 1, true) ~= nil
end
local QUALITY_HEX = { [2] = "ff1eff00", [3] = "ff0070dd" }
local PICK_ORDER = { need = 1, transmog = 2, greed = 3 }

function N:SampleLog()
  local me = N.MyName() or "You"
  local _, myClass = call(UnitClass, "player")
  local cast = { { "Brakka", "WARRIOR" }, { me, myClass }, { "Elowen", "PRIEST" }, { "Grimtusk", "HUNTER" }, { "Mira", "MAGE" } }
  for i = 1, 35 do cast[#cast + 1] = RAIDERS[i] end
  local start = (N.Clock() or 0) - 4 * 3600 + 300
  local out, i = {}, 0
  for b, boss in ipairs(SAMPLE) do
    for k, item in ipairs(boss[2]) do
      i = i + 1
      local e = { t = start + (b - 1) * 2400 + k * 60, id = item[1], q = item[2], boss = boss[1], players = {},
        link = ("|c%s|Hitem:%d::::::::60:::::|h[%s]|h|r"):format(QUALITY_HEX[item[2]], item[1], item[3]) }
      local best
      for j, c in ipairs(cast) do
        -- Not everyone who could use it Needs it (some already have better).
        local v, kind, spec = (i * 7 + j * 13) % 20, N.PASS, nil
        if listed(item[4], c[2]) and v < 12 then kind, spec = N.NEED, "main"
        elseif listed(item[5], c[2]) and v < 8 then kind, spec = N.NEED, "off"
        elseif v <= 9 then kind = N.GREED end
        if item[1] == 5443 then kind, spec = N.PASS, nil end
        local p = { n = c[1], c = c[2], k = kind, s = spec, me = j == 2 or nil }
        if kind ~= N.PASS then
          p.r = (i * 31 + j * 17) % 100 + 1
          local rank = PICK_ORDER[kind] + (spec == "off" and 0.5 or 0)
          if not best or rank < best.rank or (rank == best.rank and p.r > best.p.r) then best = { p = p, rank = rank } end
        end
        e.players[#e.players + 1] = p
      end
      if best then
        best.p.w = true
        e.wn, e.wc, e.wme = best.p.n, best.p.c, best.p.me
      else
        e.passed = true
      end
      out[#out + 1] = e
    end
  end
  return out
end

-- Sharing a result ------------------------------------------------------------------------------
-- One click on a list's share button posts the result to your group's chat. Never by itself.

local function how(p)
  if not p then return nil end
  local text
  if p.kind == N.NEED then
    text = p.spec == "off" and N.ShowSpec() and L["Need, off spec"] or L["Need"]
  elseif p.kind == N.GREED then
    text = L["Greed"]
  elseif p.kind == N.TRANSMOG then
    text = L["Transmog"]
  end
  if p.roll then text = (text and (text .. " ") or "") .. p.roll end
  return text
end

-- "Brakka won [Cruel Barb] (Need 87)", or "Everyone passed on [Cruel Barb]".
function N.ShareText(drop)
  local item = type(drop.link) == "string" and drop.link or L["the item"]
  if drop.allPassed then return L["Everyone passed on %s"]:format(item) end
  if not drop.winner then return nil end
  local winner
  for _, p in ipairs(drop.players) do
    if p.winner then winner = p end
  end
  local who = drop.winner.name
  if N.IsMe(drop.winner) or who == "You" then who = N.MyName() or L["I"] end
  local detail = how(winner)
  return L["%s won %s"]:format(who, item) .. (detail and (" (" .. detail .. ")") or "")
end

-- The chat for your group: the dungeon finder group, a raid, or a party.
local function groupChat()
  if LE_PARTY_CATEGORY_INSTANCE and call(IsInGroup, LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
  if call(IsInRaid) then return "RAID" end
  if call(IsInGroup) then return "PARTY" end
end

function N:Share(drop)
  local text = drop and N.ShareText(drop)
  if not text then return end
  local channel = groupChat()
  if not channel then
    print("|cffffd100Need:|r " .. text)
    return
  end
  -- The game blocks addon chat at times (during boss fights, for one). Say so, don't try.
  if C_ChatInfo and call(C_ChatInfo.InChatMessagingLockdown) then
    print("|cffffd100Need:|r " .. L["the game isn't letting addons post in chat right now. Try again in a moment."])
    return
  end
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if type(send) == "function" and pcall(send, text, channel) then drop.shared = true end
end

-- A short record of the last loot events ------------------------------------------------
-- Saved with the settings (NeedLootPanelState.trace) so a problem in a real roll can be looked at after
-- a /reload. Hidden values are written as "?".

N.TRACE_MAX = 80

local function shown(v)
  if issecretvalue and issecretvalue(v) then return "?" end
  return tostring(v)
end

local function describeHistory(info)
  if issecretvalue and issecretvalue(info) then return "?" end
  if type(info) ~= "table" then return tostring(info) end
  local w = readable(info.winner)
  local out = {
    "link=" .. shown(info.itemHyperlink),
    "winner=" .. (type(w) == "table" and shown(w.playerName) or shown(info.winner)),
    "allPassed=" .. shown(info.allPassed),
    "mine=" .. shown(info.playerRollState),
  }
  local list = readable(info.rollInfos)
  if type(list) ~= "table" then
    out[#out + 1] = "rolls=" .. shown(info.rollInfos)
  else
    out[#out + 1] = "rolls=" .. #list
    for _, r in ipairs(list) do
      if issecretvalue and issecretvalue(r) then
        out[#out + 1] = "?"
      elseif type(r) == "table" then
        out[#out + 1] = shown(r.playerName) .. ":" .. shown(r.state) .. ":" .. shown(r.roll) .. ":" .. shown(r.isWinner)
      end
    end
  end
  return table.concat(out, " ")
end

function N.Trace(...)
  if type(NeedLootPanelState) ~= "table" then return end
  if type(NeedLootPanelState.trace) ~= "table" then NeedLootPanelState.trace = {} end
  local parts = { ("%.1f"):format(N.Now()) }
  for i = 1, select("#", ...) do parts[#parts + 1] = shown((select(i, ...))) end
  table.insert(NeedLootPanelState.trace, table.concat(parts, " "))
  while #NeedLootPanelState.trace > N.TRACE_MAX do table.remove(NeedLootPanelState.trace, 1) end
end

local function trace(event, a, b)
  if event == "START_LOOT_ROLL" then
    N.Trace(event, a, b, call(GetLootRollItemLink, a))
  elseif event == "LOOT_HISTORY_UPDATE_DROP" then
    local H = C_LootHistory
    local info = H and call(H.GetSortedInfoForDrop, readable(a), readable(b))
    N.Trace(event, a, b, describeHistory(info))
  elseif event == "CHAT_MSG_LOOT" then
    -- Only roll lines: "You receive loot" lines from farming used to push the rolls out.
    if N.IsRollLine(a) then N.Trace(event, a) end
  elseif event == "CANCEL_LOOT_ROLL" or event == "CANCEL_ALL_LOOT_ROLLS" then
    N.Trace(event, a)
  end
end

-- Hiding roll messages in chat (an option, off by default) --------------------------------
-- A chat filter only gets lines the game lets addons read; anything hidden from addons
-- still shows. Returning true drops the line from that chat window.

function N.ChatFilter(_, _, line)
  if not N.Get or N.Get("chat") ~= "hide" then return false end
  return N.IsRollSpam(line)
end
do
  local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
  if type(add) == "function" then pcall(add, "CHAT_MSG_LOOT", N.ChatFilter) end
end

-- Events -------------------------------------------------------------------------------

local events = CreateFrame("Frame")
for _, event in ipairs({ "START_LOOT_ROLL", "CANCEL_LOOT_ROLL", "CANCEL_ALL_LOOT_ROLLS", "LOOT_HISTORY_UPDATE_DROP", "CHAT_MSG_LOOT", "PLAYER_ENTERING_WORLD" }) do
  pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, a, b)
  pcall(trace, event, a, b)
  if event == "START_LOOT_ROLL" then
    N:OnStartRoll(a, b)
  elseif event == "CANCEL_LOOT_ROLL" then
    N:OnRollClosed(a)
  elseif event == "CANCEL_ALL_LOOT_ROLLS" then
    N:OnRollClosed(nil, true)
  elseif event == "LOOT_HISTORY_UPDATE_DROP" then
    N:OnHistoryDrop(a, b)
  elseif event == "CHAT_MSG_LOOT" then
    N:OnLootChat(a)
  elseif event == "PLAYER_ENTERING_WORLD" then
    N:CheckRun()
    -- After a reload: rolls that were already open.
    local open = call(GetActiveLootRollIDs)
    if type(open) == "table" then
      for _, rollID in ipairs(open) do N:OnStartRoll(rollID) end
    end
  end
end)
N.events = events
