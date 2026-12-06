-- Need's part of the game's Need / Greed windows. Under each window it adds a list of who
-- picked what. When you pick, the game closes its window; Need puts a copy of that window in
-- the same spot, so the window seems to stay, and the list keeps filling in: the rolls, then
-- who won. Each item keeps its place in the stack from the moment it drops until it fades.
local _, N = ...
local L = N.L -- the player's language (Locale.lua)

local WIN_W, WIN_H = 277, 67           -- the game's roll window
local CLASSIC_W, CLASSIC_H = 243, 84   -- the classic one
local LIST_W, ROW, PAD, GAP = 263, 15, 7, 12
local COMPACT = PAD * 2 + ROW     -- the one-line list
local QUESTION_MARK = 134400

-- Settings ------------------------------------------------------------------------------
-- Kept in NeedLootPanelState (saved by the game). Anything missing or odd falls back to these.

N.DEFAULTS = { look = "modern", spot = "loot", size = 1, details = "hover", chat = "show", picked = "shrink", spec = "show", ah = "hide", boe = "hide", upgrades = "off", linger = N.LINGER, fun = "on", listSize = 1, opens = "below", rightMin = "off", combat = "show" }
N.SIZE_MIN, N.SIZE_MAX, N.SIZE_STEP = 0.6, 1.6, 0.1
-- How long a finished item stays once the winner is known: whole seconds, 1 to 60.
N.LINGER_MIN, N.LINGER_MAX = 1, 60

-- A time in range, in whole seconds, or nil for anything that isn't a number.
local function lingerOf(v)
  if type(v) ~= "number" or v ~= v then return nil end
  return math.max(N.LINGER_MIN, math.min(N.LINGER_MAX, math.floor(v + 0.5)))
end

local VALID = {
  look = { modern = true, classic = true },
  spot = { loot = true, free = true, addons = true },
  details = { hover = true, always = true },
  chat = { show = true, hide = true },
  picked = { keep = true, shrink = true, hide = true },
  spec = { show = true, hide = true },
  ah = { show = true, hide = true },
  boe = { show = true, hide = true },
  upgrades = { off = true, on = true },
  fun = { on = true, off = true },
  opens = { below = true, above = true, left = true, right = true },
  rightMin = { off = true, on = true },
  combat = { show = true, wait = true },
}

-- Whether Need rolls get their "Main spec" / "Off spec" label.
function N.ShowSpec() return N.Get("spec") ~= "hide" end

function N.Get(key)
  local v
  if type(NeedLootPanelState) == "table" then v = NeedLootPanelState[key] end
  if VALID[key] and not VALID[key][v] then v = nil end
  if key == "size" or key == "listSize" then
    v = type(v) == "number" and math.max(N.SIZE_MIN, math.min(N.SIZE_MAX, v)) or nil
  elseif key == "linger" then
    v = lingerOf(v)
  end
  if v == nil then v = N.DEFAULTS[key] end
  return v
end

-- A second longer or shorter (step 1 or -1), stopping at either end.
function N.NextLinger(step)
  return lingerOf(N.Get("linger") + step)
end

function N.Set(key, value)
  if type(NeedLootPanelState) ~= "table" then NeedLootPanelState = {} end
  if (key == "size" or key == "listSize") and type(value) == "number" then
    value = math.floor(math.max(N.SIZE_MIN, math.min(N.SIZE_MAX, value)) * 10 + 0.5) / 10
  elseif key == "linger" then
    value = lingerOf(value)
  end
  NeedLootPanelState[key] = value
  N.Panel:Apply()
  if N.Options then N.Options:Refresh() end
end

local function isClassic() return N.Get("look") == "classic" end

-- Art -----------------------------------------------------------------------------------

local FILE = {
  dice = "Interface\\Buttons\\UI-GroupLoot-Dice-Up",
  coin = "Interface\\Buttons\\UI-GroupLoot-Coin-Up",
  pass = "Interface\\Buttons\\UI-GroupLoot-Pass-Up",
  check = "Interface\\RaidFrame\\ReadyCheck-Ready",
  toast = "Interface\\LootFrame\\LootToast",
  slot = "Interface\\Buttons\\UI-EmptySlot",
  label = "Interface\\MerchantFrame\\UI-Merchant-LabelSlots",
  bar = "Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar",
  barBorder = "Interface\\PaperDollInfoFrame\\UI-Character-Skills-BarBorder",
  dragon = "Interface\\DialogFrame\\UI-DialogBox-Gold-Dragon",
  corner = "Interface\\DialogFrame\\UI-DialogBox-Corner",
  goldCorner = "Interface\\DialogFrame\\UI-DialogBox-Gold-Corner",
  bg = "Interface\\DialogFrame\\UI-DialogBox-Background",
  goldBg = "Interface\\DialogFrame\\UI-DialogBox-Gold-Background",
  border = "Interface\\DialogFrame\\UI-DialogBox-Border",
  goldBorder = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
  tipBg = "Interface\\Tooltips\\UI-Tooltip-Background",
  tipBorder = "Interface\\Tooltips\\UI-Tooltip-Border",
  book = "Interface\\Icons\\INV_Misc_Book_09",
}

-- Whether this client has a file. Some classic art may not ship with Forever; those parts
-- fall back to plainer art (or are left out) instead of showing as green squares.
local present = {}
local function has(path)
  if present[path] == nil then
    local found = true
    if type(GetFileIDFromPath) == "function" then
      local ok, id = pcall(GetFileIDFromPath, path)
      if ok and not (issecretvalue and issecretvalue(id)) then found = type(id) == "number" and id > 0 end
    end
    present[path] = found
  end
  return present[path]
end

local function hasAtlas(name)
  return C_Texture and N.call(C_Texture.GetAtlasInfo, name) and true or false
end

-- Small icons for the list; the big ones are the window's own Need / Greed / Pass buttons.
local KIND = {
  need = { atlas = "lootroll-icon-need", file = FILE.dice },
  greed = { atlas = "lootroll-icon-greed", file = FILE.coin },
  transmog = { atlas = "lootroll-icon-transmog", file = FILE.coin },
  pass = { atlas = "lootroll-icon-pass", file = FILE.pass },
  check = { atlas = "lootroll-icon-checkmark", file = FILE.check },
}
local BIG = {
  need = { atlas = "lootroll-toast-icon-need-up", file = FILE.dice },
  greed = { atlas = "lootroll-toast-icon-greed-up", file = FILE.coin },
  transmog = { atlas = "lootroll-toast-icon-transmog-up", file = FILE.coin },
  pass = { atlas = "lootroll-toast-icon-pass-up", file = FILE.pass },
}

-- modern: today's atlas when the client has it. Otherwise (or for the classic look) the
-- classic file.
local function setArt(texture, art, modern)
  if not art then
    texture:Hide()
    return
  end
  if modern == nil then modern = not isClassic() end
  texture:SetTexCoord(0, 1, 0, 1)
  if modern and art.atlas and hasAtlas(art.atlas) then
    texture:SetAtlas(art.atlas)
  else
    texture:SetTexture(art.file)
  end
  texture:Show()
end

-- An icon inside a line of text.
local function inline(kind)
  local art = KIND[kind]
  if not isClassic() and hasAtlas(art.atlas) then return "|A:" .. art.atlas .. ":14:14|a" end
  return "|T" .. art.file .. ":14:14|t"
end

local function dim(texture, off)
  texture:SetDesaturated(off)
  texture:SetAlpha(off and 0.35 or 1)
end

-- Item details ----------------------------------------------------------------------------

local function colored(name, class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if type(c) == "table" and type(c.r) == "number" then
    return ("|cff%02x%02x%02x%s|r"):format(math.floor(c.r * 255), math.floor(c.g * 255), math.floor(c.b * 255), name)
  end
  return name
end

-- A class's small icon: today's atlas, or the classic class picture cut to that class.
-- The cut is undone first: in Forever, setting today's icon (a whole picture) keeps the
-- old cut, so after a switch from Classic it showed only a corner of each icon.
local CLASSES = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"
local function setClassIcon(texture, class)
  if type(class) ~= "string" then
    texture:Hide()
    return false
  end
  local atlas = "classicon-" .. class:lower()
  local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
  texture:SetTexCoord(0, 1, 0, 1)
  if not isClassic() and hasAtlas(atlas) then
    texture:SetAtlas(atlas)
  elseif type(coords) == "table" then
    texture:SetTexture(CLASSES)
    texture:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
  elseif hasAtlas(atlas) then
    texture:SetAtlas(atlas)
  else
    texture:Hide()
    return false
  end
  texture:Show()
  return true
end

local function itemName(link)
  return type(link) == "string" and link:match("%[(.-)%]") or L["Item"]
end

local function itemIcon(drop)
  if drop.icon then return drop.icon end
  local id = drop.itemID
  if not id then return QUESTION_MARK end
  return (C_Item and N.call(C_Item.GetItemIconByID, id)) or N.call(GetItemIcon, id) or QUESTION_MARK
end

local function itemInfo(link, n)
  if type(link) ~= "string" then return nil end
  local info = N.ItemInfo(link)
  return info and N.readable(info[n]) or nil
end

local function qualityOf(drop)
  if type(drop.quality) == "number" then return drop.quality end
  local q = itemInfo(drop.link, 3)
  return type(q) == "number" and q or 2
end

local function qualityColor(q)
  local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  if type(c) == "table" and type(c.r) == "number" then return c.r, c.g, c.b end
  return 0.12, 1, 0
end

-- Bind on pickup: from the roll window, else from the item, else assume it (boss loot).
local function bindsOnPickup(drop)
  if drop.bop ~= nil then return drop.bop end
  local bindType = itemInfo(drop.link, 14)
  if type(bindType) == "number" then return bindType == 1 end
  return true
end

local function myPick(drop)
  for _, p in ipairs(drop.players) do
    if N.IsMe(p) then return p.kind end
  end
end

local ORDER = { need = 1, transmog = 2, greed = 3, pass = 4 }

-- Everyone who picked, winner first, then Need, Greed and Pass, high rolls first. And the
-- names of those still choosing.
local function pickers(drop)
  local list, waiting = {}, {}
  for _, p in ipairs(drop.players) do
    -- A winner counts even when only the "won" line said anything about them.
    if p.kind == N.WAITING and not p.winner then waiting[#waiting + 1] = p else list[#list + 1] = p end
  end
  table.sort(list, function(a, b)
    local aw, bw = a.winner == true, b.winner == true
    if aw ~= bw then return aw end
    local ao, bo = ORDER[a.kind] or 9, ORDER[b.kind] or 9
    -- Main spec Need beats off spec Need, as the game rolls it.
    if a.spec == "off" then ao = ao + 0.5 end
    if b.spec == "off" then bo = bo + 0.5 end
    if ao ~= bo then return ao < bo end
    local ra, rb = a.roll or -1, b.roll or -1
    if ra ~= rb then return ra > rb end
    return a.name < b.name
  end)
  table.sort(waiting, function(a, b) return a.name < b.name end)
  return list, waiting
end

-- One line: who won, or the picks so far. True as a second value when it names a winner.
-- The winner's pick (the game's Need dice or Greed coin) sits before their roll, so the line
-- says how it was won without opening the list.
local function summary(drop, list, waiting)
  if drop.winner then
    local roll, kind
    for _, p in ipairs(list) do
      if p.winner then roll, kind = p.roll, p.kind end
    end
    local who = N.IsMe(drop.winner) and L["You win!"] or L["%s wins"]:format(colored(drop.winner.name, drop.winner.class))
    local how = KIND[kind] and kind ~= "check" and inline(kind) or nil
    local tail = ""
    if how and roll then
      tail = "  " .. how .. " |cffffffff" .. roll .. "|r"
    elseif how then
      tail = "  " .. how
    elseif roll then
      tail = "  |cffffffff" .. roll .. "|r"
    end
    return "|T" .. FILE.check .. ":14:14|t " .. who .. tail, true
  end
  if drop.allPassed then return L["Everyone passed"] end
  if drop.done then return L["Roll ended"] end
  local count = {}
  for _, p in ipairs(list) do count[p.kind] = (count[p.kind] or 0) + 1 end
  local parts = {}
  for _, kind in ipairs({ N.NEED, N.TRANSMOG, N.GREED, N.PASS }) do
    if (count[kind] or 0) > 0 then parts[#parts + 1] = inline(kind) .. " " .. count[kind] end
  end
  if #waiting > 0 then parts[#parts + 1] = L["%d choosing"]:format(#waiting) end
  if #parts == 0 then return L["No picks yet"] end
  return table.concat(parts, "   ")
end

local function number(value)
  value = N.readable(value)
  return type(value) == "number" and value or nil
end

-- Where it all sits ---------------------------------------------------------------------------
-- Everything hangs from one spot. "loot": the spot where the game puts its Need / Greed
-- windows. "free": a spot the player dragged it to. The game's own windows are moved into
-- the stack too, so each one has room for its list. "addons": another addon places the
-- game's windows; Need leaves them alone, hangs a line under each, and stacks the rolls
-- you've finished with right next to them.

-- The game's windows waiting off the screen during combat (see "Hide loot rolls in combat",
-- further down), with their alpha from before.
local stashed = {}

local function popupSize()
  local ws, ls = N.Get("size"), N.Get("listSize")
  local w, h = WIN_W, WIN_H
  if isClassic() then w, h = CLASSIC_W, CLASSIC_H end
  return math.max(w * ws, LIST_W * ls), (h + 2) * ws + COMPACT * ls
end

local Panel = {}
N.Panel = Panel
local anchor = CreateFrame("Frame", "NeedLootPanelAnchor", UIParent)
anchor:SetSize(popupSize())
anchor:SetFrameStrata("DIALOG")
anchor:SetClampedToScreen(true)
anchor:SetMovable(true)
pcall(anchor.SetDontSavePosition, anchor, true)

local spot -- the bottom of the game's own windows, in screen units

local function moved() return N.Get("spot") == "free" end
local function leftToOthers() return N.Get("spot") == "addons" end
-- "Right-click to minimize" (an option, off to start).
local function rightMinimizes() return N.Get("rightMin") == "on" end

-- With "addons": where Need's own stack goes (next to the game's windows), and where it is
-- now, gliding there.
local othersAt, othersNow

local function savedSpot()
  local pos = type(NeedLootPanelState) == "table" and NeedLootPanelState.pos
  if type(pos) == "table" and (pos.point == "CENTER" or pos.point == "TOPLEFT" or pos.point == "BOTTOMLEFT")
      and type(pos.x) == "number" and type(pos.y) == "number" then
    return pos
  end
end

-- Moved to the top half of the screen, the stack grows downward instead.
local function direction()
  if Panel.unlockMoving then
    local _, y = anchor:GetCenter()
    if y then return y >= UIParent:GetHeight() / 2 and -1 or 1 end
  end
  if leftToOthers() then return othersAt and othersAt.dir or 1 end
  local pos = moved() and savedSpot()
  if pos and pos.point == "CENTER" then return pos.y >= 0 and -1 or 1 end
  return (pos and pos.point == "TOPLEFT") and -1 or 1
end

local pinned
local function pinAnchor()
  if Panel.unlockMoving then return end
  local pos, base = moved() and savedSpot(), BottomManagedFrameContainer
  local others = leftToOthers() and othersNow
  local key
  if others then
    key = "others" .. direction() .. ":" .. others.x .. ":" .. math.floor(others.y + 0.5)
  elseif pos then
    key = pos.point .. pos.x .. ":" .. pos.y
  elseif spot then
    key = "spot" .. spot.x .. ":" .. spot.y
  else
    key = "base"
  end
  if key == pinned then return end
  pinned = key
  anchor:ClearAllPoints()
  if others then
    local down = direction() < 0
    anchor:SetPoint(down and "TOP" or "BOTTOM", UIParent, "BOTTOMLEFT", others.x, math.floor(others.y + 0.5) + (down and 1 or 0))
  elseif pos and pos.point == "CENTER" then
    anchor:SetPoint("CENTER", UIParent, "CENTER", pos.x, pos.y)
  elseif pos then
    -- Older builds stored the left side of a 277-wide, one-pixel-high anchor.
    local edge = pos.point == "TOPLEFT" and "TOP" or "BOTTOM"
    anchor:SetPoint(edge, UIParent, "BOTTOMLEFT", pos.x + WIN_W / 2, pos.y)
  elseif spot then
    anchor:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", spot.x, spot.y)
  elseif base and number(base:GetTop()) then
    anchor:SetPoint("BOTTOM", base, "TOP", 0, 4)
  else
    anchor:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 250)
  end
end

-- Notes where the game puts its windows (its holder, while it's up).
local function noteSpot()
  local holder = GroupLootContainer
  if not (holder and holder:IsShown()) then return end
  local hs = number(holder:GetScale()) or 1
  local x, y = number((holder:GetCenter())), number(holder:GetBottom())
  if x and y then
    x, y = math.floor(x * hs + 0.5), math.floor(y * hs + 0.5)
    if not spot or spot.x ~= x or spot.y ~= y then spot = { x = x, y = y } end
  end
end

local function gamepad()
  return InputUtil and N.call(InputUtil.IsGamepadUIEnabled) == true
end

-- The game's open windows, in the order of its stack.
local function windows()
  local holder = GroupLootContainer
  local list = holder and holder.rollFrames
  local out = {}
  if type(list) ~= "table" or gamepad() then return out end
  local order = {}
  for i, frame in pairs(list) do
    if type(i) == "number" and type(frame) == "table" and frame:IsShown() then order[#order + 1] = i end
  end
  table.sort(order)
  for _, i in ipairs(order) do out[#out + 1] = list[i] end
  return out
end

-- With "addons": just above the game's open windows (or just below them and their lines, when
-- they're in the top half of the screen). Nothing open: it stays where it was.
local function scaleOf(frame)
  local ui = number(UIParent:GetEffectiveScale()) or 1
  local own = number(frame:GetEffectiveScale()) or ui
  return own / ui
end
local function noteOthers()
  local top, bottom, x
  for _, w in ipairs(windows()) do
    if stashed[w] == nil then
    local k = scaleOf(w)
    local t, b, cx = number(w:GetTop()), number(w:GetBottom()), number((w:GetCenter()))
    if t and b and cx then
      t, b, cx = t * k, b * k, cx * k
      top, bottom = math.max(top or t, t), math.min(bottom or b, b)
      x = x or math.floor(cx + 0.5)
    end
    end
  end
  if not top then return end
  local height = number(UIParent:GetHeight()) or 768
  if (top + bottom) / 2 < height / 2 then
    othersAt = { x = x, y = top + GAP, dir = 1 }
  else
    othersAt = { x = x, y = bottom - (PAD * 2 + ROW) - GAP * 2, dir = -1 }
  end
  if not othersNow or othersNow.x ~= othersAt.x then othersNow = { x = othersAt.x, y = othersAt.y } end
end

function Panel:LoadUnlockPosition()
  local pos = moved() and savedSpot()
  if not pos then return nil end
  local x, y = pos.x, pos.y
  if pos.point ~= "CENTER" then
    local _, height = popupSize()
    x = x + WIN_W / 2 - UIParent:GetWidth() / 2
    y = y - UIParent:GetHeight() / 2 + (pos.point == "TOPLEFT" and -height or height) / 2
  end
  return { point = "CENTER", relPoint = "CENTER", x = x, y = y }
end

function Panel:SaveUnlockPosition(x, y)
  if type(x) ~= "number" or type(y) ~= "number" then return end
  local old = self:LoadUnlockPosition()
  -- Discard can write back its snapshot. Preserve the original placement record.
  if old and old.x == x and old.y == y then
    self:Apply()
    return
  end
  if type(NeedLootPanelState) ~= "table" then NeedLootPanelState = {} end
  NeedLootPanelState.pos = { point = "CENTER", x = x, y = y }
  N.Set("spot", "free")
end

local dragging = false
local droppedAt = -1 -- when a drag last ended, so letting go isn't also a click
local tippedAt -- when Need last said where moving is turned on
local function startDrag()
  if not moved() then
    -- Moving is off: say where it's turned on (at most every 20 seconds).
    if not tippedAt or N.Now() - tippedAt >= 20 then
      tippedAt = N.Now()
      print("|cffffd100Need:|r " .. L["to move the loot windows, type /needui and pick Somewhere I choose under Position. Then drag them where you like."])
    end
    return
  end
  dragging = true
  anchor:StartMoving()
end

-- After a drag: remember the spot in screen units. In the lower half of the screen the
-- stack grows upward from it, in the upper half downward.
local function stopDrag()
  if not dragging then return end
  dragging = false
  droppedAt = N.Now()
  anchor:StopMovingOrSizing()
  local x, y = anchor:GetCenter()
  if number(x) and number(y) then
    Panel:SaveUnlockPosition(x - UIParent:GetWidth() / 2, y - UIParent:GetHeight() / 2)
  else
    Panel:Apply()
  end
end

local function draggable(frame)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", startDrag)
  frame:SetScript("OnDragStop", stopDrag)
end

-- Buttons ------------------------------------------------------------------------------------

local function hoverButton(parent, size)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  b.normal = b:CreateTexture(nil, "ARTWORK")
  b.normal:SetAllPoints(b)
  b.highlight = b:CreateTexture(nil, "HIGHLIGHT")
  b.highlight:SetAllPoints(b)
  b.highlight:SetBlendMode("ADD")
  return b
end

local function setButtonArt(texture, atlas, file)
  texture:SetTexCoord(0, 1, 0, 1)
  if atlas and hasAtlas(atlas) then texture:SetAtlas(atlas) else texture:SetTexture(file) end
end

local function tip(button, text)
  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(type(text) == "function" and text() or text)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- The item icon: hover for its tooltip, shift-click to link it. A right-click does what it does on
-- the rest of what the icon is on (b.onRight): minimizes the window, or brings it back.
local function itemButton(parent, size)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints(b)
  b:SetScript("OnEnter", function(self)
    if not self.link then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    pcall(GameTooltip.SetHyperlink, GameTooltip, self.link)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnClick", function(self, button)
    if button == "RightButton" then
      if self.onRight then self.onRight() end
      return
    end
    if self.link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then
      HandleModifiedItemClick(self.link)
    end
  end)
  draggable(b)
  return b
end

-- Plus: always show everyone. Minus: back to details only when pointed at.
local function shrinkArt(b)
  local small = N.Get("details") ~= "always"
  setButtonArt(b.normal, small and "RedButton-Expand" or "RedButton-Condense",
    small and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
  setButtonArt(b.highlight, "RedButton-Highlight",
    small and "Interface\\Buttons\\UI-PlusButton-Hilight" or "Interface\\Buttons\\UI-MinusButton-Hilight")
end

-- EllesmereUI ------------------------------------------------------------------------------------
-- EllesmereUI (a UI addon) restyles the game's windows, the loot roll window included. With it
-- installed, Need's copy of the window and its lists take the same look, so the window that stays
-- after you pick looks like the one you picked on. EllesmereUI does the painting through its
-- skinning API for other addons (EllesmereUI.RegisterSkin, set up at the bottom of this file):
-- Need hands it its own frames and reads nothing of EllesmereUI's. Players can turn it off for
-- Need in EllesmereUI's options. The Classic look stays Need's own. If a paint fails, that piece
-- keeps Need's usual look.

local skin -- EllesmereUI's painter, once it hands it over (at login)

-- One of the painter's calls; true if it worked.
local function paint(name, ...)
  local fn = skin and skin[name]
  if type(fn) ~= "function" then return false end
  return (pcall(fn, ...))
end

-- A thin square edge around an icon, in the item's quality color (black for plain items), the
-- way EllesmereUI edges the icons on its own loot windows.
local function newEdge(parent, target)
  local f = CreateFrame("Frame", nil, parent)
  f:SetPoint("TOPLEFT", target, "TOPLEFT", -1, 1)
  f:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 1, -1)
  f:SetFrameLevel(parent:GetFrameLevel() + 2)
  f.lines = {}
  local sides = {
    { "TOPLEFT", "TOPRIGHT", "height" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "height" },
    { "TOPLEFT", "BOTTOMLEFT", "width" }, { "TOPRIGHT", "BOTTOMRIGHT", "width" },
  }
  for _, side in ipairs(sides) do
    local t = f:CreateTexture(nil, "OVERLAY", nil, 7)
    t:SetPoint(side[1], f, side[1], 0, 0)
    t:SetPoint(side[2], f, side[2], 0, 0)
    if side[3] == "height" then t:SetHeight(1) else t:SetWidth(1) end
    f.lines[#f.lines + 1] = t
  end
  return f
end

local function colorEdge(f, quality, r, g, b)
  if type(quality) ~= "number" or quality < 2 then r, g, b = 0, 0, 0 end
  f.color = { r, g, b }
  for _, t in ipairs(f.lines) do t:SetColorTexture(r, g, b, 1) end
end

-- The copy of the game's window ----------------------------------------------------------------

-- On a test window only: Need, Greed and Pass buttons you can click, to play the preview.
-- They never show on real loot.
local CHOICE_NAMES = { need = "Need", greed = "Greed", pass = "Pass" }
local function choiceButton(parent, size, kind)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  b:SetFrameLevel(parent:GetFrameLevel() + 5)
  b.kind = kind
  b.art = b:CreateTexture(nil, "ARTWORK")
  b.art:SetAllPoints(b)
  b.glow = b:CreateTexture(nil, "HIGHLIGHT")
  b.glow:SetAllPoints(b)
  b.glow:SetBlendMode("ADD")
  b.glow:SetAlpha(0.5)
  b:SetScript("OnClick", function(self)
    local c = self.copy
    if c and c.drop and c.drop.demo then N:DemoPick(c.drop, self.kind) end
  end)
  tip(b, function() return L[CHOICE_NAMES[kind]] .. "\n|cffbbbbbb" .. L["Test roll, not real loot"] .. "|r" end)
  b:Hide()
  return b
end

-- Shows the test window's buttons while you're still choosing, in place of the window's own
-- picture of the buttons.
local function choices(set, show, modern, c)
  for kind, b in pairs(set) do
    b.copy = c
    if show then
      setArt(b.art, BIG[kind], modern)
      setArt(b.glow, BIG[kind], modern)
    end
    b:SetShown(show)
  end
end

local function choosing(drop)
  if not (drop.demo and drop.plan) or drop.done then return false end
  local mine = myPick(drop)
  return mine == nil or mine == N.WAITING
end

-- The auction price and how old it is, in a row under an item's icon just above the timer,
-- in the game's small outlined numbers with its coins: from the icon's left edge rightward.
-- y: from the icon's bottom down to just above the timer (the game's window and Need's copy:
-- icon bottom 45 from the top, timer top 57, so 11; the classic window: 4).
local PRICE_Y, CLASSIC_PRICE_Y = -11, -4
local function iconPrice(parent, y)
  local fs = parent:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
  fs:SetDrawLayer("OVERLAY", 7)
  fs:SetJustifyH("LEFT")
  fs:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, y)
  return fs
end

local function setIconPrice(fs, text)
  fs:SetText(text or "")
  fs:SetShown(text ~= nil)
end

local function showIconPrice(fs, drop)
  local text = N.Price and N.Price.IconText(drop) or nil
  setIconPrice(fs, text)
  return text ~= nil
end

-- The same on the game's own window, under its item icon: Need's own label, hung from the
-- icon so it moves and sizes with it. Nothing of the game's is changed.
local windowPrices = setmetatable({}, { __mode = "k" })
local function windowPrice(window, drop)
  local icon = window and window.IconFrame
  if type(icon) ~= "table" or type(icon.IsShown) ~= "function" then return false end
  local fs = windowPrices[window]
  local text = drop and N.Price and N.Price.IconText(drop) or nil
  if not fs then
    if not text then return false end
    local ok, f = pcall(CreateFrame, "Frame", nil, icon)
    if not ok or not f then return false end
    f:SetAllPoints(icon)
    f:SetFrameLevel((number(icon:GetFrameLevel()) or 1) + 5)
    fs = iconPrice(f, PRICE_Y)
    windowPrices[window] = fs
  end
  setIconPrice(fs, text)
  return text ~= nil and icon:IsShown() and true or false
end

local function newCopy()
  local c = CreateFrame("Frame", nil, anchor)
  c:SetFrameStrata("DIALOG")
  c:SetFrameLevel(20)
  c:SetSize(WIN_W, WIN_H)

  -- Today's window, the way the game draws it: its background and a border in the item's
  -- quality color, the icon, the name, the Need / Pass / Greed buttons, and the timer.
  c.bg = c:CreateTexture(nil, "BACKGROUND")
  c.bg:SetTexture(FILE.toast)
  c.bg:SetTexCoord(0.28222656, 0.55273438, 0.30859375, 0.57031250)
  c.bg:SetAllPoints(c)
  c.border = c:CreateTexture(nil, "BORDER")
  c.border:SetTexture(FILE.toast)
  c.border:SetTexCoord(0.00097656, 0.28027344, 0.43750000, 0.73437500)
  c.border:SetSize(286, 76)
  c.border:SetPoint("CENTER", c, "CENTER", 0, 0)
  local m = CreateFrame("Frame", nil, c)
  m:SetAllPoints(c)
  c.modern = m
  m.item = itemButton(m, 34)
  m.item:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -11)
  m.item.border = m.item:CreateTexture(nil, "OVERLAY")
  m.item.border:SetSize(42, 42)
  m.item.border:SetPoint("CENTER", m.item, "CENTER", 0, -2)
  m.item.price = iconPrice(m.item, PRICE_Y)
  m.name = m:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  m.name:SetSize(125, 30)
  m.name:SetPoint("TOPLEFT", c, "TOPLEFT", 60, -15)
  m.name:SetJustifyH("LEFT")
  m.name:SetJustifyV("MIDDLE")
  m.need = m:CreateTexture(nil, "ARTWORK")
  m.need:SetSize(32, 32)
  m.need:SetPoint("TOPLEFT", c, "TOPLEFT", 202, -7)
  m.pass = m:CreateTexture(nil, "ARTWORK")
  m.pass:SetSize(32, 32)
  m.pass:SetPoint("TOPLEFT", c, "TOPLEFT", 240, -5)
  m.greed = m:CreateTexture(nil, "ARTWORK")
  m.greed:SetSize(32, 32)
  m.greed:SetPoint("TOPLEFT", c, "TOPLEFT", 202, -34)
  m.choices = { need = choiceButton(m, 32, "need"), greed = choiceButton(m, 32, "greed"), pass = choiceButton(m, 32, "pass") }
  m.choices.need:SetPoint("TOPLEFT", c, "TOPLEFT", 202, -7)
  m.choices.pass:SetPoint("TOPLEFT", c, "TOPLEFT", 240, -5)
  m.choices.greed:SetPoint("TOPLEFT", c, "TOPLEFT", 202, -34)
  -- The game tucks its timer under the window, showing through the background.
  m.bar = CreateFrame("StatusBar", nil, c)
  m.bar:SetSize(190, 8)
  m.bar:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 3, 2)
  m.bar:SetFrameLevel(19)
  m.bar:SetStatusBarTexture(FILE.bar)
  m.bar:SetStatusBarColor(1, 1, 0)
  m.bar:SetMinMaxValues(0, 1)
  m.bar.bg = m.bar:CreateTexture(nil, "BACKGROUND")
  m.bar.bg:SetAllPoints(m.bar)
  m.bar.bg:SetColorTexture(0, 0, 0)

  -- The classic window, at its own sizes.
  local k = CreateFrame("Frame", nil, c, BackdropTemplateMixin and "BackdropTemplate" or nil)
  k:SetAllPoints(c)
  c.classic = k
  k.shade = k:CreateTexture(nil, "BACKGROUND", nil, -8)
  k.shade:SetColorTexture(0, 0, 0, 0.55)
  k.shade:SetPoint("TOPLEFT", k, "TOPLEFT", 11, -12)
  k.shade:SetPoint("BOTTOMRIGHT", k, "BOTTOMRIGHT", -12, 11)
  k.slot = k:CreateTexture(nil, "ARTWORK")
  k.slot:SetTexture(FILE.slot)
  k.slot:SetSize(64, 64)
  k.slot:SetPoint("TOPLEFT", k, "TOPLEFT", 3, -3)
  k.label = k:CreateTexture(nil, "ARTWORK")
  k.label:SetTexture(FILE.label)
  k.label:SetSize(128, 64)
  k.label:SetPoint("LEFT", k.slot, "RIGHT", -9, -10)
  k.dragon = k:CreateTexture(nil, "OVERLAY")
  k.dragon:SetTexture(FILE.dragon)
  k.dragon:SetSize(120, 120)
  k.dragon:SetPoint("TOPLEFT", k, "TOPLEFT", -30, 15)
  k.corner = k:CreateTexture(nil, "OVERLAY")
  k.corner:SetSize(32, 32)
  k.corner:SetPoint("TOPRIGHT", k, "TOPRIGHT", -6, -7)
  k.item = itemButton(k, 34)
  k.item:SetPoint("TOPLEFT", k, "TOPLEFT", 18, -18)
  k.item.price = iconPrice(k.item, CLASSIC_PRICE_Y)
  k.name = k:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
  k.name:SetSize(90, 30)
  k.name:SetPoint("LEFT", k.slot, "RIGHT", -5, 5)
  k.name:SetJustifyH("LEFT")
  k.pickA = k:CreateTexture(nil, "ARTWORK")
  k.pickA:SetSize(32, 32)
  k.pickA:SetPoint("TOPRIGHT", k, "TOPRIGHT", -37, -14)
  k.pickB = k:CreateTexture(nil, "ARTWORK")
  k.pickB:SetSize(32, 32)
  k.pickB:SetPoint("TOP", k.pickA, "BOTTOM", -2, 2)
  k.choices = { need = choiceButton(k, 32, "need"), greed = choiceButton(k, 32, "greed"), pass = choiceButton(k, 26, "pass") }
  k.choices.need:SetPoint("TOPRIGHT", k, "TOPRIGHT", -37, -14)
  k.choices.greed:SetPoint("TOP", k.choices.need, "BOTTOM", -2, 2)
  k.choices.pass:SetPoint("TOPRIGHT", k, "TOPRIGHT", -8, -9)
  k.bar = CreateFrame("StatusBar", nil, k)
  k.bar:SetSize(152, 10)
  k.bar:SetPoint("TOPLEFT", k, "TOPLEFT", 16, -57)
  k.bar:SetStatusBarTexture(FILE.bar)
  k.bar:SetStatusBarColor(1, 1, 0)
  k.bar:SetMinMaxValues(0, 1)
  k.bar.bg = k.bar:CreateTexture(nil, "BACKGROUND")
  k.bar.bg:SetAllPoints(k.bar)
  k.bar.bg:SetColorTexture(0, 0, 0)
  k.bar.border = k.bar:CreateTexture(nil, "OVERLAY")
  k.bar.border:SetTexture(FILE.barBorder)
  k.bar.border:SetSize(156, 20)
  k.bar.border:SetPoint("TOP", k.bar, "TOP", 0, 5)
  k.status = k:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
  k.status:SetPoint("LEFT", k, "TOPLEFT", 17, -62)
  k.status:SetJustifyH("LEFT")

  -- With "Right-click to minimize", a right-click shrinks it into its line (the bar under it).
  -- (It only shows once the game's window has gone, so there's no roll left to make on it.)
  local function minimize()
    local d = c.drop
    if not rightMinimizes() or not d or dragging then return end
    -- A test window you haven't picked on yet keeps its window: there's a roll to make.
    if d.demo and not d.done then
      local mine = myPick(d)
      if mine == nil or mine == N.WAITING then return end
    end
    d.small = true
    Panel:Refresh()
  end
  c:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then minimize() end end)
  m.item.onRight, k.item.onRight = minimize, minimize
  draggable(c)
  return c
end

local GOLD, SILVER
local function dialog(gold)
  return {
    bgFile = (gold and has(FILE.goldBg)) and FILE.goldBg or FILE.bg,
    edgeFile = (gold and has(FILE.goldBorder)) and FILE.goldBorder or FILE.border,
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
  }
end

-- With EllesmereUI's painter: the copy in its look (painted once per copy, kept after). A shell
-- behind everything (its window backdrop and border), the icon squared with a thin quality edge,
-- its font on the name and its fill on the timer, which comes up above the shell (the game's own
-- timer sits under the window's art). True if the copy has that look.
local function dressCopy(c)
  if not skin then return false end
  local m = c.modern
  if c.dressed == nil then
    local s = CreateFrame("Frame", nil, c)
    s:SetAllPoints(c)
    s:SetFrameLevel(math.max(1, c:GetFrameLevel() - 1))
    c.skin = s
    c.dressed = paint("Shell", s, { noTopBar = true })
    if c.dressed then
      paint("SquareIcon", m.item.icon)
      paint("Font", m.name)
      paint("ApplyBarFill", m.bar)
      m.bar:SetFrameLevel(c:GetFrameLevel() + 1)
      c.edge = newEdge(m.item, m.item.icon)
    end
  end
  return c.dressed == true
end

local function fillModern(c, drop, now)
  local m = c.modern
  c:SetSize(WIN_W, WIN_H)
  local dressed = dressCopy(c)
  if c.skin then c.skin:SetShown(dressed) end
  c.bg:SetShown(not dressed)
  c.border:SetShown(not dressed)
  m:Show()
  m.bar:Show()
  c.classic:Hide()
  local q = qualityOf(drop)
  local r, g, b = qualityColor(q)
  c.border:SetVertexColor(r, g, b)
  m.item.link = drop.link
  m.item.icon:SetTexture(itemIcon(drop))
  showIconPrice(m.item.price, drop)
  local atlas = (LOOT_BORDER_BY_QUALITY and LOOT_BORDER_BY_QUALITY[q]) or "loottoast-itemborder-green"
  if c.edge then c.edge:SetShown(dressed) end
  if dressed then
    m.item.border:Hide()
    colorEdge(c.edge, q, r, g, b)
  elseif hasAtlas(atlas) then
    m.item.border:SetAtlas(atlas)
    m.item.border:Show()
  else
    m.item.border:Hide()
  end
  m.name:SetText(itemName(drop.link))
  m.name:SetTextColor(r, g, b)
  c.drop = drop
  -- A test window you haven't picked on yet: buttons you can click.
  local open = choosing(drop)
  choices(m.choices, open, true, c)
  -- Only your pick stays, where you clicked it; the other buttons go, so it's plain you've
  -- picked (and nothing looks like it still wants a click).
  local mine = myPick(drop)
  if open then
    m.need:Hide()
    m.pass:Hide()
    m.greed:Hide()
  else
    setArt(m.need, BIG.need, true)
    setArt(m.pass, BIG.pass, true)
    setArt(m.greed, mine == N.TRANSMOG and BIG.transmog or BIG.greed, true)
    dim(m.need, false)
    dim(m.pass, false)
    dim(m.greed, false)
    m.need:SetShown(mine == N.NEED)
    m.pass:SetShown(mine == N.PASS)
    m.greed:SetShown(mine == N.GREED or mine == N.TRANSMOG)
  end
  local left = (not drop.done and drop.rollEnds) and math.max(0, drop.rollEnds - now) or 0
  m.bar:SetMinMaxValues(0, math.max(drop.rollTime or 1, 0.001))
  m.bar:SetValue(left)
end

local function fillClassic(c, drop, now)
  local k = c.classic
  c:SetSize(CLASSIC_W, CLASSIC_H)
  if c.skin then c.skin:Hide() end
  c.bg:Hide()
  c.border:Hide()
  c.modern:Hide()
  c.modern.bar:Hide()
  k:Show()
  local gold = bindsOnPickup(drop)
  if k.SetBackdrop and k.gold ~= gold then
    if not GOLD then GOLD, SILVER = dialog(true), dialog(false) end
    k:SetBackdrop(gold and GOLD or SILVER)
    k.gold = gold
  end
  k.corner:SetTexture((gold and has(FILE.goldCorner)) and FILE.goldCorner or FILE.corner)
  k.dragon:SetShown(gold and has(FILE.dragon))
  k.item.link = drop.link
  k.item.icon:SetTexture(itemIcon(drop))
  showIconPrice(k.item.price, drop)
  k.name:SetText(type(drop.link) == "string" and (drop.link:gsub("|h%[(.-)%]|h", "|h%1|h")) or L["Item"])
  c.drop = drop
  local open = choosing(drop)
  choices(k.choices, open, false, c)
  local mine = myPick(drop)
  if open then
    k.pickA:Hide()
    k.pickB:Hide()
  elseif mine == N.PASS then
    setArt(k.pickA, BIG.pass, false)
    dim(k.pickA, false)
    k.pickB:Hide()
  elseif mine == N.NEED then
    -- Only your pick stays, where you clicked it.
    setArt(k.pickA, BIG.need, false)
    dim(k.pickA, false)
    k.pickB:Hide()
  elseif mine == N.GREED or mine == N.TRANSMOG then
    k.pickA:Hide()
    setArt(k.pickB, BIG.greed, false)
    dim(k.pickB, false)
  else
    k.pickA:Hide()
    k.pickB:Hide()
  end
  local left = drop.rollEnds and (drop.rollEnds - now)
  if not drop.done and left and left > 0 and (drop.rollTime or 0) > 0 then
    k.bar:SetMinMaxValues(0, drop.rollTime)
    k.bar:SetValue(left)
    k.bar:Show()
    k.status:Hide()
  else
    k.bar:Hide()
    local list, waiting = pickers(drop)
    k.status:SetText((summary(drop, list, waiting)))
    k.status:Show()
  end
end

-- The list under a window --------------------------------------------------------------------
-- One line at rest: the picks so far, or who won. Point at the window or the line and the
-- whole list unfolds below it, over whatever is there, and folds away again after.

local LIST_TOP = PAD + ROW + 4    -- where the rows start, under the line and a divider
local ROWS_SHOWN = 5              -- rows in view when it opens, like a five-player group
local MAX_PLAYERS = 40            -- a full raid

-- The wheel scrolls a list's rows; a click folds an open list back to its line, out of the way of
-- what's under it, and another click opens it again. Once the mouse moves off, pointing at it
-- opens it as usual (with the full list always showing, it stays folded until clicked).
local function onWheel(l, delta)
  local most = math.max(0, (l.count or 0) - ROWS_SHOWN) * ROW
  l.want = math.max(0, math.min(most, (l.want or 0) - delta * ROW))
end

-- With "Right-click to minimize", a right-click on the line shrinks the window into it, or, on a
-- line standing on its own, brings the window back. Only once the game's window has gone (while
-- you're still choosing on it, there's a roll to make, so it does nothing).
local function toggleSmall(l)
  if rightMinimizes() and l.drop and not l.inWindow and not dragging then
    l.drop.small = not l.alone
    Panel:Refresh()
  end
end

local function onClick(l, button)
  if button == "RightButton" then return toggleSmall(l) end
  if button ~= "LeftButton" or dragging or N.Now() - droppedAt < 0.2 then return end
  l.folded = not l.folded or nil
  Panel:Refresh()
end

-- The panel a list's rows open in when they open above the window or to its left or right:
-- in the list's look, over everything else, growing out of the window's side.
local function newPop(l)
  local p = CreateFrame("Frame", nil, anchor, BackdropTemplateMixin and "BackdropTemplate" or nil)
  p:SetFrameStrata("FULLSCREEN")
  p:SetFrameLevel(15)
  p:SetWidth(LIST_W)
  p:SetHeight(1)
  p:SetClampedToScreen(true)
  if p.SetClipsChildren then p:SetClipsChildren(true) end
  p:EnableMouse(true)
  if p.EnableMouseWheel then p:EnableMouseWheel(true) end
  p:SetScript("OnMouseWheel", function(_, delta) onWheel(l, delta) end)
  p:SetScript("OnMouseUp", function(_, button) onClick(l, button) end)
  p:Hide()
  p.list = l
  return p
end

-- Where the panel goes, by which way the list opens: its point, the window's point, x, y.
local POP_AT = {
  above = { "BOTTOM", "TOP", 0, 4 },
  left = { "TOPRIGHT", "TOPLEFT", -4, 0 },
  right = { "TOPLEFT", "TOPRIGHT", 4, 0 },
}

-- Puts a list's rows under its line (pop nil), or in its panel. In the panel they ride its outer
-- edge (the right edge when it opens to the right, the left edge to the left, the top edge
-- upward), so they come out of the window with it rather than dropping down.
local function placeBox(l, pop, way)
  local host = pop or l
  local how = pop and way or "below"
  if l.boxIn == host and l.boxHow == how then return end
  l.boxIn, l.boxHow = host, how
  local box = l.box
  box:SetParent(host)
  box:SetFrameLevel(host:GetFrameLevel() + 1)
  box:ClearAllPoints()
  if how == "right" then
    box:SetPoint("TOPRIGHT", host, "TOPRIGHT", 0, -PAD)
    box:SetWidth(LIST_W)
  elseif how == "left" then
    box:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -PAD)
    box:SetWidth(LIST_W)
  else
    local top = pop and PAD or LIST_TOP
    box:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -top)
    box:SetPoint("TOPRIGHT", host, "TOPRIGHT", 0, -top)
  end
end

-- Hangs a list's panel off the side of its window (or of the line, when it stands alone).
local function placePop(l, piece, way, s)
  local p = l.pop
  if p:GetScale() ~= s then p:SetScale(s) end
  if l.popAt == piece and l.popWay == way then return end
  l.popAt, l.popWay = piece, way
  local at = POP_AT[way]
  p:ClearAllPoints()
  p:SetPoint(at[1], piece, at[2], at[3], at[4])
end

local function newList()
  local l = CreateFrame("Frame", nil, anchor, BackdropTemplateMixin and "BackdropTemplate" or nil)
  l:SetFrameStrata("DIALOG")
  l:SetFrameLevel(15)
  l:SetWidth(LIST_W)
  l:SetHeight(COMPACT)
  l:SetClampedToScreen(true)
  -- Nothing shows outside the list while it unfolds.
  if l.SetClipsChildren then l:SetClipsChildren(true) end
  l.rows = {}
  l.header = l:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  l.header:SetJustifyH("LEFT")
  l.header:SetPoint("LEFT", l, "TOPLEFT", PAD + 3, -(PAD + ROW / 2))
  -- The item's icon, for a line standing on its own (shrunk after you picked).
  l.item = itemButton(l, 14)
  l.item:SetPoint("LEFT", l, "TOPLEFT", PAD + 2, -(PAD + ROW / 2))
  l.item.onRight = function() toggleSmall(l) end
  l.item:Hide()
  -- On the right: BOE, the auction price and how old it is. The hover buttons take its place.
  l.tags = l:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  l.tags:SetJustifyH("RIGHT")
  l.tags:SetPoint("RIGHT", l, "TOPRIGHT", -(PAD + 4), -(PAD + ROW / 2))
  l.divider = l:CreateTexture(nil, "ARTWORK")
  l.divider:SetHeight(1)
  l.divider:SetColorTexture(1, 1, 1, 0.12)
  l.divider:SetPoint("TOPLEFT", l, "TOPLEFT", PAD + 2, -(PAD + ROW + 1))
  l.divider:SetPoint("TOPRIGHT", l, "TOPRIGHT", -(PAD + 2), -(PAD + ROW + 1))

  -- The rows scroll inside a window of five; the wheel moves them. They sit in a box of their
  -- own: under the line, or in the panel beside the window when the list opens another way.
  local box = CreateFrame("Frame", nil, l)
  box:SetHeight(ROWS_SHOWN * ROW)
  l.box = box
  placeBox(l, nil)
  local scroll = CreateFrame("ScrollFrame", nil, box)
  scroll:SetAllPoints(box)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(LIST_W, ROW)
  scroll:SetScrollChild(content)
  scroll:Hide()
  l.scroll, l.content = scroll, content
  l.offset, l.want = 0, 0
  l.glow = content:CreateTexture(nil, "BACKGROUND", nil, 2)
  l.glow:SetColorTexture(1, 0.82, 0, 0.12)
  l.glow:SetPoint("TOPLEFT", content, "TOPLEFT", 4, 0)
  l.glow:SetPoint("TOPRIGHT", content, "TOPRIGHT", -4, 0)
  l.glow:SetHeight(ROW)
  -- A slim bar on the right shows where you are in a long list.
  l.track = box:CreateTexture(nil, "ARTWORK")
  l.track:SetColorTexture(1, 1, 1, 0.08)
  l.track:SetWidth(3)
  l.track:SetPoint("TOPRIGHT", box, "TOPRIGHT", -5, -1)
  l.track:SetHeight(ROWS_SHOWN * ROW - 2)
  l.thumb = box:CreateTexture(nil, "OVERLAY")
  l.thumb:SetColorTexture(1, 0.82, 0, 0.6)
  l.thumb:SetWidth(3)
  l.track:Hide()
  l.thumb:Hide()
  if l.EnableMouseWheel then l:EnableMouseWheel(true) end
  l:SetScript("OnMouseWheel", onWheel)
  l:SetScript("OnMouseUp", onClick)

  -- Hover buttons: options, details on hover or always, and close (once the game's window
  -- has gone).
  l.close = hoverButton(l, 18)
  setButtonArt(l.close.normal, "RedButton-Exit", "Interface\\Buttons\\UI-Panel-MinimizeButton-Up")
  setButtonArt(l.close.highlight, "RedButton-Highlight", "Interface\\Buttons\\UI-Panel-MinimizeButton-Highlight")
  l.close:SetPoint("TOPRIGHT", l, "TOPRIGHT", -3, -5)
  l.close:SetScript("OnClick", function() if l.drop then N:Dismiss(l.drop) end end)
  tip(l.close, function() return L["Close"] end)
  l.shrink = hoverButton(l, 18)
  l.shrink:SetPoint("RIGHT", l.close, "LEFT", -1, 0)
  l.shrink:SetScript("OnClick", function()
    N.Set("details", N.Get("details") == "always" and "hover" or "always")
  end)
  tip(l.shrink, function()
    return N.Get("details") == "always" and L["Show the list only when pointed at"] or L["Always show the full list"]
  end)
  shrinkArt(l.shrink)
  l.gear = hoverButton(l, 16)
  l.gear:SetPoint("RIGHT", l.shrink, "LEFT", -2, 0)
  setButtonArt(l.gear.normal, "questlog-icon-setting", "Interface\\WorldMap\\GEAR_64GREY")
  setButtonArt(l.gear.highlight, "questlog-icon-setting", "Interface\\WorldMap\\GEAR_64GREY")
  l.gear.highlight:SetAlpha(0.4)
  l.gear:SetScript("OnClick", function() if N.Options then N.Options:Toggle() end end)
  tip(l.gear, function() return L["Need options"] end)
  -- Share the result in your group's chat (only when clicked, once there is a result).
  l.share = hoverButton(l, 16)
  l.share:SetPoint("RIGHT", l.gear, "LEFT", -3, 0)
  setButtonArt(l.share.normal, nil, "Interface\\ChatFrame\\UI-ChatIcon-Chat-Up")
  setButtonArt(l.share.highlight, nil, "Interface\\ChatFrame\\UI-ChatIcon-Chat-Up")
  l.share.highlight:SetAlpha(0.4)
  l.share:SetScript("OnClick", function()
    if l.drop and not l.drop.shared then N:Share(l.drop) end
    l.share:SetAlpha(l.drop and l.drop.shared and 0.4 or 1)
  end)
  tip(l.share, function()
    if l.drop and l.drop.shared then return L["Shared in chat"] end
    return L["Share the result in group chat"]
  end)
  -- The roll history for this dungeon or raid. It sits next to the chat bubble (or in its
  -- place while there's no result yet). The preview's opens a made-up example.
  l.book = hoverButton(l, 15)
  for _, t in ipairs({ l.book.normal, l.book.highlight }) do
    t:SetTexture(FILE.book)
    t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  end
  l.book.highlight:SetAlpha(0.4)
  l.book:SetScript("OnClick", function()
    if N.History then N.History:Toggle(l.drop and l.drop.demo and true or false) end
  end)
  tip(l.book, function()
    if l.drop and l.drop.demo then return L["Roll history (an example)"] end
    return L["Roll history for this dungeon or raid"]
  end)
  for _, b in ipairs({ l.close, l.shrink, l.gear, l.share, l.book }) do
    b:SetFrameLevel(25)
    b:Hide()
  end
  draggable(l)
  return l
end

local function rowAt(l, i)
  if l.rows[i] then return l.rows[i] end
  local r = {}
  local mid = -((i - 1) * ROW + ROW / 2)
  local c = l.content
  r.icon = c:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(14, 14)
  r.icon:SetPoint("LEFT", c, "TOPLEFT", PAD + 3, mid)
  r.roll = c:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  r.roll:SetWidth(24)
  r.roll:SetJustifyH("RIGHT")
  r.roll:SetPoint("LEFT", r.icon, "RIGHT", 2, 0)
  r.class = c:CreateTexture(nil, "ARTWORK")
  r.class:SetSize(13, 13)
  r.class:SetPoint("LEFT", r.roll, "RIGHT", 6, 0)
  r.name = c:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  r.name:SetPoint("LEFT", r.class, "RIGHT", 4, 0)
  r.name:SetJustifyH("LEFT")
  -- How many items they've already won this run.
  r.wins = c:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  r.wins:SetPoint("LEFT", r.name, "RIGHT", 5, 0)
  r.check = c:CreateTexture(nil, "ARTWORK")
  r.check:SetSize(13, 13)
  r.check:SetPoint("LEFT", r.wins, "RIGHT", 3, 0)
  -- Upgrade % (BETA): how much better or worse the item is for them.
  r.gain = c:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  r.gain:SetPoint("LEFT", r.check, "RIGHT", 2, 0)
  -- On the right: Main / Off spec for Need rolls, or "choosing".
  r.spec = c:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  r.spec:SetPoint("RIGHT", c, "TOPRIGHT", -(PAD + 9), mid)
  r.spec:SetJustifyH("RIGHT")
  r.parts = { r.icon, r.roll, r.class, r.name, r.wins, r.check, r.gain, r.spec }
  l.rows[i] = r
  return r
end

local function showRow(r, on)
  for _, part in ipairs(r.parts) do part:SetShown(on) end
end

-- Modern: dark, edged in the item's quality color like the window above. Classic: the
-- dialog background, edged gold for bind-on-pickup items and silver otherwise.
-- With EllesmereUI's painter (and not the Classic look): the list on its flat panel instead of
-- Need's own backdrop. The panel sits on a frame of its own just under the list's words. True if
-- the list has that look.
local function dressList(l)
  local want = skin ~= nil and not isClassic()
  if want and l.dressed == nil then
    local s = CreateFrame("Frame", nil, l)
    s:SetAllPoints(l)
    s:SetFrameLevel(math.max(1, l:GetFrameLevel() - 1))
    l.skin = s
    l.dressed = paint("Panel", s)
  end
  local on = want and l.dressed == true
  if l.skin then l.skin:SetShown(on) end
  return on
end

local function styleList(l, drop)
  if dressList(l) then
    if l.look ~= "eui" and l.SetBackdrop then
      l:SetBackdrop(nil)
      l.look = "eui"
    end
    return
  end
  local key, r, g, b
  if isClassic() then
    local gold = bindsOnPickup(drop)
    key = gold and "gold" or "silver"
    if gold then r, g, b = 1, 0.82, 0 else r, g, b = 0.75, 0.75, 0.75 end
  else
    r, g, b = qualityColor(qualityOf(drop))
    key = "modern" .. r .. g .. b
  end
  if l.look == key or not l.SetBackdrop then return end
  l:SetBackdrop({ bgFile = isClassic() and FILE.bg or FILE.tipBg, edgeFile = FILE.tipBorder, tile = true, tileSize = 16,
    edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  if isClassic() then
    l:SetBackdropColor(1, 1, 1, 1)
  else
    l:SetBackdropColor(0.03, 0.03, 0.03, 0.94)
  end
  l:SetBackdropBorderColor(r, g, b)
  l.look = key
end

-- 100s and 1s -------------------------------------------------------------------------------------
-- With the fun effects on (an option, on to start): a roll of 100 pops out of the item's line in
-- gold with a spinning star and floats up as it fades; a roll of 1 shakes in red with a skull and
-- sinks away. Each roll plays once, one at a time per list. The ticker draws them every frame,
-- so they're smooth at any frame rate.

local STAR = "Interface\\Cooldown\\star4"
local SKULL = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_8:0|t"
local FX_LIFE = { [100] = 2.2, [1] = 1.9 } -- seconds each plays
local FX_Y = 8      -- where it starts: just above the line, over the bottom of the window
local FX_QUEUE = 3  -- at most this many waiting per list

local function funOn() return N.Get("fun") ~= "off" end

-- A big outlined font, if this client lets it be set.
local function bigFont(fs)
  if type(GameFontNormalLarge) == "table" and type(GameFontNormalLarge.GetFont) == "function" then
    local ok, file, size = pcall(GameFontNormalLarge.GetFont, GameFontNormalLarge)
    if ok and file then pcall(fs.SetFont, fs, file, (size or 16) + 2, "OUTLINE") end
  end
end

local function newFx()
  local f = CreateFrame("Frame", nil, anchor)
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f:SetSize(LIST_W, 40)
  f.star = f:CreateTexture(nil, "BACKGROUND")
  f.star:SetBlendMode("ADD")
  f.star:SetPoint("CENTER", f, "CENTER", 0, 0)
  f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  f.text:SetPoint("CENTER", f, "CENTER", 0, 0)
  bigFont(f.text)
  f:Hide()
  return f
end

-- "Mira rolled 100!" or "(skull) Grimtusk rolled a 1".
local function fxWords(p)
  local who = N.IsMe(p) and L["You"] or p.name
  if p.roll == 100 then return "|cffffd100" .. L["%s rolled 100!"]:format(who) .. "|r" end
  return SKULL .. " |cffff5555" .. L["%s rolled a 1"]:format(who) .. "|r"
end

-- Notes a 100 or a 1 the first time the list shows it (players are remembered by name on the
-- item, as the loot history gives a fresh list each time).
local function cheer(l, drop, p)
  if p.roll ~= 100 and p.roll ~= 1 then return end
  drop.cheered = drop.cheered or {}
  if drop.cheered[p.name] then return end
  drop.cheered[p.name] = true
  if not funOn() then return end
  l.fxQueue = l.fxQueue or {}
  if #l.fxQueue < FX_QUEUE then table.insert(l.fxQueue, { roll = p.roll, words = fxWords(p) }) end
end

local function easeOut(x)
  x = math.max(0, math.min(1, x))
  return 1 - (1 - x) * (1 - x)
end

-- One frame of a list's effect: s is the list's size, fade its own fade (as it leaves).
local function playFx(l, s, fade, elapsed)
  local fx = l.fx
  if not (fx and fx.on) then
    local nextOne = l.fxQueue and table.remove(l.fxQueue, 1)
    if not nextOne then return end
    fx = fx or newFx()
    l.fx = fx
    fx.on, fx.t, fx.roll = true, 0, nextOne.roll
    fx.text:SetText(nextOne.words)
    if fx.roll == 100 and has(STAR) then
      fx.star:SetTexture(STAR)
      fx.star:SetVertexColor(1, 0.85, 0.25)
      fx.star:Show()
    else
      fx.star:Hide()
    end
    fx:Show()
  end
  fx.t = fx.t + elapsed
  local t, life = fx.t, FX_LIFE[fx.roll]
  if t >= life then
    fx.on = false
    fx:Hide()
    return
  end
  local x, y, k = 0, 0, 1
  local alpha = math.max(0, math.min(1, t / 0.1, (life - t) / 0.6))
  if fx.roll == 100 then
    -- Pops in big, settles, and floats up; the star spins out behind it.
    if t < 0.15 then k = 0.5 + 0.8 * t / 0.15 elseif t < 0.3 then k = 1.3 - 0.3 * (t - 0.15) / 0.15 end
    y = 30 * easeOut(t / life)
    local grow = easeOut(t / 0.5)
    fx.star:SetSize(40 + 60 * grow, 40 + 60 * grow)
    fx.star:SetAlpha(math.max(0, 0.9 * (1 - t / 1.2)))
    if fx.star.SetRotation then fx.star:SetRotation(t * 2.5) end
  else
    -- Shakes, then sinks.
    if t < 0.6 then x = math.sin(t * 45) * 5 * (1 - t / 0.6) end
    if t > 0.6 then y = -12 * easeOut((t - 0.6) / (life - 0.6)) end
  end
  -- Sized with the list; the offsets are undone by the pop's size so it stays in place.
  fx:SetScale(s * k)
  fx:SetAlpha(alpha * fade)
  fx:ClearAllPoints()
  fx:SetPoint("CENTER", l, "TOP", x / k, (FX_Y + y) / k)
end

-- BOE on the right of the line (the price and its age are under the item's icon; a line on
-- its own has them here too): the longest that fits next to the words on the left.
local function fitTags(l, drop, onIcon)
  local choices = N.Price and N.Price.Tags(drop, onIcon) or {}
  local room = LIST_W - 2 * (PAD + 3) - (l.item:IsShown() and 18 or 0)
  local used = l.header:GetStringWidth()
  local text = ""
  for _, words in ipairs(choices) do
    l.tags:SetText(words)
    local width = l.tags:GetStringWidth()
    if type(used) ~= "number" or type(width) ~= "number" or used + width + 10 <= room then
      text = words
      break
    end
  end
  l.tags:SetText(text)
end

-- Fills the list for an item: the line on top, then everyone: Need (main spec, then off
-- spec), Greed, Pass, and last whoever is still choosing. Returns the height of the one-line
-- list and of the open list (five rows at most; the rest scroll).
local function fillList(l, drop, inWindow, onIcon)
  l.drop = drop
  l.inWindow = inWindow
  styleList(l, drop)
  local list, waiting = pickers(drop)
  local text, winnerLine = summary(drop, list, waiting)
  l.header:SetFontObject(winnerLine and GameFontNormal or GameFontHighlightSmall)
  l.header:SetText(text)
  fitTags(l, drop, onIcon)

  local n = 0
  local function add(p, choosing)
    if n == MAX_PLAYERS then return end
    n = n + 1
    local r = rowAt(l, n)
    showRow(r, true)
    r.choosing = choosing
    if choosing then
      r.icon:Hide()
    else
      setArt(r.icon, KIND[p.kind])
    end
    r.roll:SetText(p.roll and tostring(p.roll) or "")
    -- With the fun effects on, a 100 shows in gold and a 1 in red, and each plays its effect once.
    local fun = funOn()
    if fun and p.roll == 100 then
      r.roll:SetTextColor(1, 0.82, 0)
    elseif fun and p.roll == 1 then
      r.roll:SetTextColor(1, 0.35, 0.35)
    else
      r.roll:SetTextColor(1, 1, 1)
    end
    if not choosing then cheer(l, drop, p) end
    setClassIcon(r.class, p.class)
    r.name:SetText(colored(N.IsMe(p) and L["You"] or p.name, p.class))
    local won = N.WinsBefore(drop, p.name)
    r.wins:SetText(won > 0 and L["won %d"]:format(won) or "")
    if p.winner then setArt(r.check, KIND.check) else r.check:Hide() end
    r.gain:SetText(N.Upgrade and N.Upgrade.Text(N.Upgrade.For(drop, p)) or "")
    -- Right after the check mark for the winner; for everyone else, right after their name.
    local after = p.winner and r.check or r.wins
    if r.gainAfter ~= after then
      r.gainAfter = after
      r.gain:ClearAllPoints()
      r.gain:SetPoint("LEFT", after, "RIGHT", p.winner and 2 or 4, 0)
    end
    local showSpec = N.ShowSpec() and p.kind == N.NEED and (p.spec == "main" or p.spec == "off")
    if choosing then
      r.spec:SetText(L["choosing"])
    elseif showSpec and p.spec == "main" then
      r.spec:SetText("|cff9fd78f" .. L["Main spec"] .. "|r")
    elseif showSpec then
      r.spec:SetText(L["Off spec"])
    else
      r.spec:SetText("")
    end
    r.spec:SetShown(choosing or showSpec)
    -- Those still choosing are dimmed.
    for _, part in ipairs(r.parts) do part:SetAlpha(choosing and 0.5 or 1) end
  end
  for _, p in ipairs(list) do add(p, false) end
  if not drop.done then
    for _, p in ipairs(waiting) do add(p, true) end
  end
  for i = n + 1, #l.rows do showRow(l.rows[i], false) end
  l.count = n
  l.content:SetHeight(math.max(ROW, n * ROW))
  l.glow:SetShown(n > 0 and list[1] ~= nil and list[1].winner == true)

  -- Keep the scroll in range as people come and go.
  local most = math.max(0, n - ROWS_SHOWN) * ROW
  l.want = math.min(l.want or 0, most)
  l.offset = math.min(l.offset or 0, most)

  -- A slim bar when there are more rows than fit.
  local scrolls = n > ROWS_SHOWN
  l.scrolls = scrolls
  if scrolls then
    local track = ROWS_SHOWN * ROW - 2
    l.thumb:SetHeight(math.max(8, track * ROWS_SHOWN / n))
  end

  if n == 0 then return COMPACT, COMPACT end
  return COMPACT, LIST_TOP + math.min(n, ROWS_SHOWN) * ROW + PAD
end

-- Moves the rows to the scroll offset, and the bar's thumb with them.
local function scrollTo(l, offset)
  l.offset = offset
  l.scroll:SetVerticalScroll(offset)
  if l.scrolls then
    local track = ROWS_SHOWN * ROW - 2
    local most = math.max(1, (l.count - ROWS_SHOWN) * ROW)
    local thumbH = math.max(8, track * ROWS_SHOWN / l.count)
    l.thumb:ClearAllPoints()
    l.thumb:SetPoint("TOPRIGHT", l.box, "TOPRIGHT", -5, -(1 + (track - thumbH) * offset / most))
  end
end

local function showRows(l, open, alpha)
  l.scroll:SetShown(open)
  local shown = open and l.scrolls or false
  l.track:SetShown(shown)
  l.thumb:SetShown(shown)
  l.content:SetAlpha(alpha)
end

-- Shows the rows as the list unfolds: they slide into view from under the line, fading in.
-- When the list opens another way, the line stays a line (its panel shows the rows).
local function reveal(l, height)
  if l.popMode then
    l.divider:Hide()
    if l.strata ~= "DIALOG" then
      l:SetFrameStrata("DIALOG")
      l.strata = "DIALOG"
    end
    return
  end
  local open = height > COMPACT + 0.5
  l.divider:SetShown(open)
  local full = LIST_TOP + math.min(l.count or 0, ROWS_SHOWN) * ROW + PAD
  showRows(l, open, open and math.max(0, math.min(1, (height - COMPACT) / math.max(1, full - COMPACT))) or 0)
  -- Unfolded, it sits above the windows below it.
  local strata = open and "FULLSCREEN" or "DIALOG"
  if l.strata ~= strata then
    l:SetFrameStrata(strata)
    l.strata = strata
  end
end

-- The panel coming out of the window: to the right it grows wider to the right, to the left
-- wider to the left, above taller upward. out: how far it's out so far; span: how far it goes
-- (its width, or its height above); tall: its full height. The rows fade in as it comes out.
local function revealPop(l, out, way, span, tall)
  local open = out > 0.5
  l.pop:SetShown(open)
  if open then
    if way == "above" then
      l.pop:SetSize(LIST_W, out)
    else
      l.pop:SetSize(out, tall)
    end
  end
  showRows(l, open, open and math.max(0, math.min(1, out / math.max(1, span))) or 0)
end

-- Only items that were rolled for get a place: one you had a window for, or one somebody
-- picked Need, Greed or Pass on. Loot nobody rolled on (someone just picked it up) is skipped.
local function rolledFor(drop)
  if drop.demo or drop.rollID or drop.allPassed then return true end
  for _, p in ipairs(drop.players) do
    if p.kind ~= N.WAITING then return true end
  end
  return false
end

-- Places ------------------------------------------------------------------------------------------
-- Each item has a place in the stack from the moment it drops until it fades: the game's window
-- while it's open, then Need's copy, with the list under it. Places glide when others leave.

local states, order = {}, {}
local copyPool, listPool = {}, {}
-- Where each piece was last hung (top, size, direction), to skip moves that change nothing.
local placedAt = setmetatable({}, { __mode = "k" })
local placedS = setmetatable({}, { __mode = "k" })
local placedDir = setmetatable({}, { __mode = "k" })
local placedOn = setmetatable({}, { __mode = "k" })   -- lines hung under a game window

local function take(pool, make)
  local f = table.remove(pool) or make()
  placedAt[f] = nil
  f:SetAlpha(1)
  f:Show()
  return f
end

local function give(pool, f)
  f:Hide()
  f:ClearAllPoints()
  placedAt[f], placedOn[f] = nil, nil
  -- A list starts its next item open as usual, with no effect left over.
  f.folded, f.fxQueue = nil, nil
  if f.pop then f.pop:Hide() end
  if f.fx then
    f.fx.on = false
    f.fx:Hide()
  end
  pool[#pool + 1] = f
end

-- Hangs a piece from the spot: its top, a distance along the stack, at a size. Only moves it
-- when something changed.
local function hang(frame, top, s, dir)
  top = math.floor(top * 10 + 0.5) / 10
  if placedAt[frame] == top and placedS[frame] == s and placedDir[frame] == dir then return end
  placedAt[frame], placedS[frame], placedDir[frame], placedOn[frame] = top, s, dir, nil
  if frame:GetScale() ~= s then frame:SetScale(s) end
  frame:ClearAllPoints()
  frame:SetPoint("TOP", anchor, dir > 0 and "BOTTOM" or "TOP", 0, top / s)
end

-- Hangs a line right under one of the game's windows, wherever another addon put it.
local function hangUnder(frame, window, s)
  if placedOn[frame] == window and placedS[frame] == s then return end
  placedOn[frame], placedS[frame], placedAt[frame] = window, s, nil
  if frame:GetScale() ~= s then frame:SetScale(s) end
  frame:ClearAllPoints()
  frame:SetPoint("TOP", window, "BOTTOM", 0, -2)
end

-- Whether a game window still hangs from Need's spot.
local function relativeOf(frame) return select(2, frame:GetPoint(1)) end
local function stillOurs(frame)
  local ok, rel = pcall(relativeOf, frame)
  if not ok or (issecretvalue and issecretvalue(rel)) then return true end
  return rel == anchor
end

local function hangAll()
  local others = leftToOthers()
  for _, st in pairs(states) do
    if others and st.window then
      -- The game's window stays where the other addon put it; the line goes under it.
      if st.list then hangUnder(st.list, st.window, st.ls) end
    else
      local piece = st.window or st.copy
      if piece and st.y then hang(piece, st.y, st.ws, st.dir) end
      -- A line on its own (shrunk after you picked) takes the whole place.
      local below = piece and (st.h + 2) * st.ws or 0
      if st.list and st.y then hang(st.list, st.y - below, st.ls, st.dir) end
    end
  end
end

-- After I pick (setting picked): Keep (the window stays), One line (shrink), or Hide.
-- A test window you haven't picked on yet stays a window whatever the setting: there's a roll
-- to make on it.
local function stillToPick(drop)
  if not (drop.demo and not drop.done) then return false end
  local mine = myPick(drop)
  return mine == nil or mine == N.WAITING
end

-- One line: an item whose window has closed keeps only its line. A right-click (with
-- "Right-click to minimize") does the same for one item, or brings its window back (drop.small).
-- Items brought back with Hide on come back as lines.
local function shrinks(drop)
  if not drop then return false end
  if stillToPick(drop) then return false end
  if drop.small ~= nil then return drop.small end
  local picked = N.Get("picked")
  return picked == "shrink" or picked == "hide"
end

-- Hide: once the game's window has closed (you've picked), the item's window and line go at
-- once. Show last rolls brings them back (drop.reopened).
local function hides(drop)
  if not drop or drop.reopened or stillToPick(drop) then return false end
  return N.Get("picked") == "hide"
end

-- The line's item icon shows when the line stands on its own.
local function lineItem(l, drop, alone)
  alone = (alone and drop) and true or false
  if l.alone ~= alone then
    l.alone = alone
    l.header:ClearAllPoints()
    l.header:SetPoint("LEFT", l, "TOPLEFT", PAD + 3 + (alone and 18 or 0), -(PAD + ROW / 2))
  end
  l.item:SetShown(alone)
  if alone then
    l.item.link = drop.link
    l.item.icon:SetTexture(itemIcon(drop))
  end
end

-- Little scenes for the announcement about After I pick ------------------------------------------
-- Need's own window and line (in the look you use, EllesmereUI's too), small, playing a loop:
-- Mira greeds, you click Greed, then what the choice does (keep: the window stays, showing only
-- your pick; shrink: only the line stays; hide: both go), Brakka needs, Brakka wins, and it all
-- fades. The three play in step, so they can be compared. Nothing in them can be clicked, and
-- they're nothing to do with real rolls (their item is never in N.drops).
Panel.SCENE_LOOP = 6.4
local SCENE_AT = { mira = 0.7, click = 1.5, brakka = 2.5, win = 3.4, fade = 4.9 }
local POINTER = "Interface\\CURSOR\\Point"

local function sceneDrop()
  local _, myClass = N.call(UnitClass, "player")
  return { id = -1, link = "|cff0070dd|Hitem:5191|h[Cruel Barb]|h|r", itemID = 5191, quality = 3, bop = true,
    demo = true, scene = true, plan = { picks = {}, rolls = {} }, rollTime = 8, rollEnds = 8, players = {
      { name = "Brakka", class = "WARRIOR", kind = N.WAITING },
      { name = N.MyName() or "You", class = myClass, kind = N.WAITING, isSelf = true },
      { name = "Mira", class = "MAGE", kind = N.WAITING },
    } }
end

-- Where the loop is at: how many of Mira's pick, your click, Brakka's pick and the win have happened.
local function sceneStep(t)
  local n = 0
  for _, at in ipairs({ SCENE_AT.mira, SCENE_AT.click, SCENE_AT.brakka, SCENE_AT.win }) do
    if t >= at then n = n + 1 end
  end
  return n
end

-- Keeps the pieces in order, above the popup they sit in: the line, the timer, the window, its
-- contents, its buttons, and the pointer on top.
local function sceneLevels(sc)
  local base = sc:GetFrameLevel() or 1
  local c, l = sc.copy, sc.list
  -- Need's window and line set their own layer (under dialogs); in the popup they take its layer,
  -- or they'd be drawn behind it.
  local strata = sc:GetFrameStrata()
  if type(strata) == "string" then
    for _, piece in ipairs({ c, l, c.modern, c.classic, c.modern.bar, c.modern.item, c.classic.item, l.item, sc.top }) do
      if piece:GetFrameStrata() ~= strata then piece:SetFrameStrata(strata) end
    end
  end
  l:SetFrameLevel(base + 1)
  l.item:SetFrameLevel(base + 2)
  if l.skin then l.skin:SetFrameLevel(base) end
  c:SetFrameLevel(base + 3)
  if c.skin then c.skin:SetFrameLevel(base + 2) end
  c.modern:SetFrameLevel(base + 4)
  c.classic:SetFrameLevel(base + 4)
  c.modern.bar:SetFrameLevel(c.dressed and base + 5 or base + 2)
  c.modern.item:SetFrameLevel(base + 5)
  c.classic.item:SetFrameLevel(base + 5)
  for _, set in ipairs({ c.modern.choices, c.classic.choices }) do
    for _, b in pairs(set) do b:SetFrameLevel(base + 6) end
  end
  sc.top:SetFrameLevel(base + 8)
end

local function sceneFill(sc, step)
  local d, c, l = sc.drop, sc.copy, sc.list
  local brakka, me, mira = d.players[1], d.players[2], d.players[3]
  mira.kind = step >= 1 and N.GREED or N.WAITING
  me.kind = step >= 2 and N.GREED or N.WAITING
  brakka.kind, brakka.spec = step >= 3 and N.NEED or N.WAITING, step >= 3 and "main" or nil
  local won = step >= 4
  d.done = won or nil
  brakka.winner = won or nil
  d.winner = won and brakka or nil
  brakka.roll, me.roll, mira.roll = won and 87 or nil, won and 18 or nil, won and 63 or nil
  local t = sc.t or 0
  if isClassic() then fillClassic(c, d, t) else fillModern(c, d, t) end
  fillList(l, d, step < 2, false)
  lineItem(l, d, sc.mode == "shrink" and step >= 2)
  l:SetHeight(COMPACT)
  sceneLevels(sc)
end

function Panel:NewScene(parent, mode)
  local sc = CreateFrame("Frame", nil, parent)
  sc.mode = mode
  sc:SetSize(WIN_W, CLASSIC_H + 2 + COMPACT)
  local c = newCopy()
  c:SetParent(sc)
  c:ClearAllPoints()
  c:SetPoint("TOP", sc, "TOP", 0, 0)
  c:EnableMouse(false)
  local l = newList()
  l:SetParent(sc)
  l:SetClampedToScreen(false)
  l:ClearAllPoints()
  l:SetPoint("TOP", c, "BOTTOM", 0, -2)
  l:EnableMouse(false)
  if l.EnableMouseWheel then l:EnableMouseWheel(false) end
  for _, b in ipairs({ c.modern.item, c.classic.item, l.item }) do b:EnableMouse(false) end
  for _, set in ipairs({ c.modern.choices, c.classic.choices }) do
    for _, b in pairs(set) do b:EnableMouse(false) end
  end
  sc.copy, sc.list = c, l
  sc.top = CreateFrame("Frame", nil, sc)
  sc.top:SetAllPoints(sc)
  sc.cursor = sc.top:CreateTexture(nil, "OVERLAY")
  sc.cursor:SetTexture(POINTER)
  sc.cursor:SetSize(24, 24)
  sc.cursor:SetAlpha(0)
  sc.drop = sceneDrop()
  return sc
end

local function ramp(t, from, length)
  return math.max(0, math.min(1, (t - from) / length))
end

-- Shows a scene at a time in its loop (0 to SCENE_LOOP seconds).
function Panel.SceneAt(sc, t)
  sc.t = t
  local step = sceneStep(t)
  local look = isClassic() and "classic" or "modern"
  if sc.step ~= step or sc.look ~= look then
    sc.step, sc.look = step, look
    sceneFill(sc, step)
  end
  local c, l = sc.copy, sc.list
  -- In at the start, out at the end; right after your click, what the choice does.
  local shown = ramp(t, 0, 0.3) * (1 - ramp(t, SCENE_AT.fade, 0.35))
  local after = 1 - ramp(t, SCENE_AT.click + 0.05, 0.25)
  local window, line = shown, shown
  if sc.mode == "shrink" then
    window = window * after
  elseif sc.mode == "hide" then
    window, line = window * after, line * after
  end
  c:SetAlpha(window)
  c:SetShown(window > 0.01)
  l:SetAlpha(line)
  l:SetShown(line > 0.01)
  -- The timer runs down until the win.
  local left = sc.drop.done and 0 or math.max(0, sc.drop.rollEnds - t)
  c.modern.bar:SetValue(left)
  c.classic.bar:SetValue(left)
  -- The pointer glides to Greed, presses it, and goes.
  local target = look == "classic" and c.classic.choices.greed or c.modern.choices.greed
  local glide = ramp(t, SCENE_AT.mira + 0.1, 0.6)
  glide = 1 - (1 - glide) * (1 - glide)
  sc.cursor:ClearAllPoints()
  sc.cursor:SetPoint("TOPLEFT", target, "CENTER", 70 * (1 - glide) - 3, -40 * (1 - glide) + 3)
  local pressing = t >= SCENE_AT.click - 0.08 and t < SCENE_AT.click + 0.08
  sc.cursor:SetSize(pressing and 20 or 24, pressing and 20 or 24)
  sc.cursor:SetAlpha(window * ramp(t, SCENE_AT.mira, 0.2) * (1 - ramp(t, SCENE_AT.click + 0.25, 0.3)))
end

-- "Hide loot rolls in combat" (an option, off to start). While you're in combat the rolls wait
-- out of sight: the game's windows go see-through and off the screen (never hidden: the game
-- hands a hidden window to the next roll), and Need's own pieces wait too. They come back when
-- the fight ends, or once a roll still to pick is down to its last 15 seconds, so it isn't missed.
N.HOLD_LEFT = 15

local function inCombat()
  return N.call(InCombatLockdown) == true or N.call(UnitAffectingCombat, "player") == true
end

local function holding() return N.Get("combat") == "wait" and inCombat() end

-- Seconds left to pick, or nil if Need can't tell.
local function timeLeft(drop, frame)
  if drop and drop.rollEnds then return drop.rollEnds - N.Now() end
  local id = frame and N.readable(frame.rollID)
  local ms = id ~= nil and number(N.call(GetLootRollTimeLeft, id)) or nil
  return ms and ms / 1000 or nil
end

-- Whether a roll waits out of sight while holding: never a test roll; one still to pick only
-- while it has time to spare (and never when Need can't tell how much).
local function waits(drop, frame)
  if drop and drop.demo then return false end
  if frame then
    local left = timeLeft(drop, frame)
    return left ~= nil and left > N.HOLD_LEFT
  end
  return true
end

local function stash(frame)
  if stashed[frame] == nil then stashed[frame] = number(frame:GetAlpha()) or 1 end
  frame:SetAlpha(0)
  frame:ClearAllPoints()
  frame:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", -1000, -1000)
  placedAt[frame], placedOn[frame] = nil, nil
end

-- Back as it was, on the game's holder where the game keeps it (Need hangs it from there, or
-- another addon takes it).
local function unstash(frame)
  local alpha = stashed[frame]
  if alpha == nil then return end
  stashed[frame] = nil
  frame:SetAlpha(alpha)
  local holder = GroupLootContainer
  local list = holder and holder.rollFrames
  if type(list) == "table" then
    for i, f in pairs(list) do
      if f == frame and type(i) == "number" then
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", holder, "BOTTOM", 0, (number(holder.reservedSize) or 100) * (i - 0.5))
      end
    end
  end
  placedAt[frame], placedOn[frame] = nil, nil
end

-- What gets a place, in the order things dropped: the game's open windows (with the item's
-- list under them), and items whose window has closed (Need's copy, with the list). Also the
-- game's windows waiting out of sight in combat (held).
local function slots()
  local out, framed, byRoll, held = {}, {}, {}, {}
  local hold = holding()
  local open = windows()
  for _, frame in ipairs(open) do
    local id = N.readable(frame.rollID)
    if id ~= nil then byRoll[id] = frame end
  end
  for _, drop in ipairs(N:Visible()) do
    local frame = drop.rollID and byRoll[drop.rollID]
    if hold and waits(drop, frame) then
      if frame then
        framed[frame] = true
        held[frame] = true
      end
    elseif frame then
      -- The game's window stays as long as it's up (after a main spec Need it shows the roll
      -- for a few seconds first).
      framed[frame] = true
      out[#out + 1] = { key = drop, drop = drop, window = frame }
    elseif not drop.open and rolledFor(drop) and not hides(drop) then
      out[#out + 1] = { key = drop, drop = drop }
    end
  end
  -- Windows Need knows nothing about still get a place, first in line.
  for i = #open, 1, -1 do
    local frame = open[i]
    if not framed[frame] then
      if hold and waits(nil, frame) then
        held[frame] = true
      else
        table.insert(out, 1, { key = frame, window = frame })
      end
    end
  end
  return out, held
end

local function detailsAlways() return N.Get("details") == "always" end

function Panel:Refresh()
  noteSpot()
  local others = leftToOthers()
  if others then noteOthers() end
  if not dragging then pinAnchor() end
  -- The windows at one size, the lists at another; the lists open below or another way.
  local ws, ls, dir, now = N.Get("size"), N.Get("listSize"), direction(), N.Now()
  local way = N.Get("opens")
  local popMode = way ~= "below"
  local classic, always = isClassic(), detailsAlways()
  local seen, cursor, used = {}, 0, {}
  order = {}
  local list, held = slots()
  -- Windows that wait in combat go off the screen; the rest come back.
  for frame in pairs(stashed) do
    if not held[frame] then unstash(frame) end
  end
  for frame in pairs(held) do stash(frame) end
  for _, slot in ipairs(list) do
    local st = states[slot.key]
    local fresh = st == nil
    if fresh then
      st = { alpha = 0 }
      states[slot.key] = st
    end
    st.leaving = nil
    seen[slot.key] = true
    st.drop = slot.drop

    -- The game's window while it's up; Need's copy once it has gone, in the very same spot.
    -- The auction price goes on the item's icon, if there's one showing.
    local onIcon = false
    if slot.window then
      used[slot.window] = true
      onIcon = windowPrice(slot.window, slot.drop)
      if st.copy then
        give(copyPool, st.copy)
        st.copy = nil
      end
      st.window = slot.window
      -- If anything put the game's window somewhere else, put it back (unless another addon
      -- is meant to place it).
      if not others and not stillOurs(slot.window) then placedAt[slot.window] = nil end
      st.h = number(slot.window:GetHeight()) or WIN_H
    elseif shrinks(slot.drop) then
      -- Just the line.
      st.window = nil
      if st.copy then
        give(copyPool, st.copy)
        st.copy = nil
      end
      st.h = 0
    else
      local hadWindow = st.window ~= nil
      st.window = nil
      if not st.copy then
        st.copy = take(copyPool, newCopy)
        st.copy:SetAlpha(hadWindow and 1 or st.alpha)
      end
      if classic then fillClassic(st.copy, slot.drop, now) else fillModern(st.copy, slot.drop, now) end
      onIcon = ((classic and st.copy.classic.item.price or st.copy.modern.item.price):GetText() or "") ~= ""
      -- It takes the mouse for right-click to minimize it (when that's on) and for dragging (when
      -- it can move). Otherwise clicks go through it, to whatever is behind.
      st.copy:EnableMouse(rightMinimizes() or moved())
      st.h = classic and CLASSIC_H or WIN_H
    end

    if slot.drop then
      if not st.list then
        st.list = take(listPool, newList)
        st.list:SetAlpha(st.alpha)
      end
      st.compactH, st.fullH = fillList(st.list, slot.drop, slot.window ~= nil, onIcon)
      lineItem(st.list, slot.drop, not slot.window and not st.copy)
      st.list.copy = st.copy
      -- It takes the mouse, for the click that folds it (and for dragging, when it can move).
      st.list:EnableMouse(true)
      local l = st.list
      l.popMode = popMode
      st.popFull = (l.count or 0) > 0 and (2 * PAD + math.min(l.count, ROWS_SHOWN) * ROW) or 0
      if popMode then
        -- The line stays a line; the rows open in a panel off the window's side.
        l.pop = l.pop or newPop(l)
        placeBox(l, l.pop, way)
        placePop(l, st.window or st.copy or l, way, ls)
        styleList(l.pop, slot.drop)
        l.pop:SetAlpha(st.alpha)
        st.listH = st.compactH
        st.popWay = way
        st.popSpan = (way == "above" or st.popFull == 0) and st.popFull or LIST_W
        if always and not l.folded then st.popH = st.popSpan end
        revealPop(l, st.popH or 0, way, st.popSpan, st.popFull)
      else
        placeBox(l, nil)
        if l.pop then l.pop:Hide() end
        st.popH = 0
        -- With the full list always showing, new picks just appear; on hover the frame
        -- unfolds them smoothly.
        if always and not l.folded then
          st.listH = st.fullH
        elseif not st.listH then
          st.listH = st.compactH
        end
      end
      l:SetHeight(st.listH)
      scrollTo(l, l.offset)
      reveal(l, st.listH)
    elseif st.list then
      give(listPool, st.list)
      st.list = nil
    end

    -- Its place: the window on top, the list under it. The stack makes room for the line (or
    -- the whole list, when details always show); a list unfolding on hover covers what's below.
    -- A game window another addon places isn't in the stack at all.
    if others and slot.window then
      st.target, st.y = nil, nil
      st.ws, st.ls, st.dir = ws, ls, dir
    else
      local height = st.h * ws
      if st.list then
        local full = always and not st.list.folded and not popMode
        height = (st.h + 2) * ws + (full and st.fullH or st.compactH) * ls
      end
      st.target = dir > 0 and (cursor + height) or -cursor
      if fresh or not st.y or st.ws ~= ws or st.ls ~= ls or st.dir ~= dir then st.y = st.target end
      st.ws, st.ls, st.dir = ws, ls, dir
      cursor = cursor + height + GAP * ws
    end
    order[#order + 1] = st
  end
  -- Items that are done fade away.
  for key, st in pairs(states) do
    if not seen[key] then
      st.leaving = true
      st.window = nil
    end
  end
  -- A game window that has moved on to other loot (or closed) loses its price.
  for window, fs in pairs(windowPrices) do
    if not used[window] then
      fs:SetText("")
      fs:Hide()
    end
  end
  Panel.order = order
  hangAll()
end

-- Whether any of Need's own pieces are up.
function Panel:Showing()
  for _, st in pairs(states) do
    if not st.leaving and (st.copy or st.list) then return true end
  end
  return false
end

-- Puts the saved settings on: look, size, where it sits, details on hover or always.
function Panel:Apply()
  local width, height = popupSize()
  if anchor:GetWidth() ~= width or anchor:GetHeight() ~= height then anchor:SetSize(width, height) end
  for _, st in pairs(states) do
    if st.list then
      st.list.look = nil
      if st.list.pop then st.list.pop.look = nil end
      shrinkArt(st.list.shrink)
    end
    if st.copy then st.copy.classic.gold = nil end
  end
  for _, l in ipairs(listPool) do
    l.look = nil
    if l.pop then l.pop.look = nil end
    shrinkArt(l.shrink)
  end
  for _, c in ipairs(copyPool) do c.classic.gold = nil end
  pinned = nil
  for frame in pairs(placedAt) do placedAt[frame] = nil end
  if leftToOthers() then
    Panel:HandBack()
  else
    othersAt, othersNow = nil, nil
  end
  self:Refresh()
  if N.History then N.History:Changed() end
end

-- Gives the game's windows back (for "addons"): their normal size, and their place on the
-- game's holder, the way the game lays them out. The other addon moves them from there.
function Panel:HandBack()
  local holder = GroupLootContainer
  local size = holder and number(holder.reservedSize) or 100
  local slotOf = {}
  if holder and type(holder.rollFrames) == "table" then
    for i, frame in pairs(holder.rollFrames) do
      if type(i) == "number" and type(frame) == "table" then slotOf[frame] = i end
    end
  end
  local list = {}
  for i = 1, 4 do list[#list + 1] = _G["GroupLootFrame" .. i] end
  for frame in pairs(slotOf) do list[#list + 1] = frame end
  for _, frame in ipairs(list) do
    if type(frame) == "table" then
      if placedS[frame] and frame:GetScale() ~= 1 then frame:SetScale(1) end
      local ok, rel = pcall(relativeOf, frame)
      local ours = ok and not (issecretvalue and issecretvalue(rel)) and rel == anchor
      if slotOf[frame] and not gamepad() and ours then
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", holder, "BOTTOM", 0, size * (slotOf[frame] - 0.5))
      end
      placedAt[frame], placedS[frame], placedDir[frame] = nil, nil, nil
    end
  end
end

-- Puts a moved stack back where the game keeps its windows.
function Panel:ResetSpot()
  if type(NeedLootPanelState) == "table" then NeedLootPanelState.pos = nil end
  self:Apply()
end

-- The game moves its windows back to its own spot each time it lays them out, including
-- the one it's about to show (it lays out first, then shows it). So after every layout, and
-- whenever one of its windows shows, Need forgets where it last put them and puts them back
-- in the stack straight away, before they're drawn where the game put them.
local function forgetWindows()
  for i = 1, 4 do
    local frame = _G["GroupLootFrame" .. i]
    if type(frame) == "table" then placedAt[frame] = nil end
  end
  local list = GroupLootContainer and GroupLootContainer.rollFrames
  if type(list) == "table" then
    for _, frame in pairs(list) do
      if type(frame) == "table" then placedAt[frame] = nil end
    end
  end
end

if type(hooksecurefunc) == "function" and type(GroupLootContainer_Update) == "function" then
  hooksecurefunc("GroupLootContainer_Update", function()
    forgetWindows()
    Panel:Refresh()
  end)
end
for i = 1, 4 do
  local frame = _G["GroupLootFrame" .. i]
  if type(frame) == "table" and type(frame.HookScript) == "function" then
    frame:HookScript("OnShow", function(self)
      placedAt[self] = nil
      Panel:Refresh()
    end)
  end
end

-- Every frame ---------------------------------------------------------------------------------------
-- Only light work: glide places, fade, unfold lists, run timers. The full refresh runs when
-- something happens, and four times a second for the clock.

local function approach(value, want, rate)
  local v = value + (want - value) * rate
  if math.abs(want - v) < 0.3 then return want end
  return v
end

-- What stays while the mouse is on an item: that item and the ones before it in the stack,
-- so nothing slides under the mouse. The ones after it still go when their time is up.
local function heldBy(key)
  local target, keep = states[key], {}
  for _, st in ipairs(order) do
    if st.drop then keep[st.drop] = true end
    if st == target then return keep end
  end
  return {}
end

local hovered, pointing, sinceSlow = nil, nil, 0
local ticker = CreateFrame("Frame")
ticker:SetScript("OnUpdate", function(_, elapsed)
  elapsed = math.min(elapsed or 0, 0.25)
  sinceSlow = sinceSlow + elapsed
  if not next(states) then hovered, pointing = nil, nil end
  if next(states) then
    local now = N.Now()
    local glide = math.min(1, elapsed * 14)
    -- Opening is quick; folding away is quicker, so it feels instant when you move off.
    local unfold, fold = math.min(1, elapsed * 18), math.min(1, elapsed * 28)
    local fade = elapsed / 0.18
    local always = detailsAlways()

    -- Checked every frame. Only pointing at an item's list (the line under the window, and
    -- the rows once it's open) unfolds it. Pointing at a list, or at the game's window (to
    -- pick), keeps that item and the ones before it in the stack from fading (see heldBy).
    -- Need's copy of a window keeps nothing: after you pick, the mouse is often still resting
    -- on it.
    local over, near
    for key, st in pairs(states) do
      if not st.leaving then
        local l, c, w = st.list, st.copy, st.window
        local p = l and l.popMode and l.pop
        if l and l:IsShown() and l:IsMouseOver() then
          over, near = key, key
        elseif p and p:IsShown() and p:IsMouseOver() then
          over, near = key, key
        elseif (c and c:IsShown() and c:IsMouseOver()) or (w and w:IsShown() and w:IsMouseOver()) then
          -- The game's window, or a test window, still to pick on: aiming at its buttons.
          local aiming = (w and w:IsShown() and w:IsMouseOver())
            or (c and st.drop and choosing(st.drop) and c:IsShown() and c:IsMouseOver())
          if not near and aiming then near = key end
          -- With the rows in a panel beside the window, crossing the window to it keeps it open.
          if p and p:IsShown() and key == hovered then over, near = key, key end
        end
      end
    end
    hovered, pointing = over, near

    -- With "addons", Need's stack glides after the game's windows as they come and go.
    if othersAt and othersNow and othersNow.y ~= othersAt.y and leftToOthers() then
      othersNow.y = approach(othersNow.y, othersAt.y, glide)
      if not dragging then pinAnchor() end
    end
    for key, st in pairs(states) do
      if st.target and st.y ~= st.target then st.y = approach(st.y, st.target, glide) end
      local want = st.leaving and 0 or 1
      if st.alpha ~= want then
        st.alpha = want > st.alpha and math.min(1, st.alpha + fade) or math.max(0, st.alpha - fade)
        if st.copy then st.copy:SetAlpha(st.alpha) end
        if st.list then
          st.list:SetAlpha(st.alpha)
          if st.list.pop then st.list.pop:SetAlpha(st.alpha) end
        end
      end
      if st.leaving and st.alpha <= 0 then
        if st.copy then give(copyPool, st.copy) end
        if st.list then give(listPool, st.list) end
        st.copy, st.list = nil, nil
        states[key] = nil
      else
        local l = st.list
        if l then
          -- A list clicked shut opens again the next time it's pointed at, once the mouse has
          -- moved off it. With the full list always showing, it stays shut until clicked.
          if l.folded and not always and key ~= hovered then l.folded = nil end
          local open = (always or key == hovered) and not l.folded
          if l.popMode then
            local want, now = open and (st.popSpan or 0) or 0, st.popH or 0
            if now ~= want then
              st.popH = approach(now, want, want > now and unfold or fold)
              revealPop(l, st.popH, st.popWay, st.popSpan or 0, st.popFull or 0)
            end
          else
            local h = open and st.fullH or st.compactH
            if st.listH ~= h then
              st.listH = approach(st.listH, h, h > st.listH and unfold or fold)
              l:SetHeight(st.listH)
              reveal(l, st.listH)
            end
          end
          -- The wheel's scroll glides; a folded list goes back to the top.
          if not open then l.want = 0 end
          if l.offset ~= l.want then scrollTo(l, approach(l.offset, l.want, unfold)) end
          local on = key == hovered and not st.leaving
          l.tags:SetShown(not on)
          l.gear:SetShown(on)
          l.shrink:SetShown(on)
          l.close:SetShown(on and not l.inWindow)
          local result = st.drop and (st.drop.winner or st.drop.allPassed) and true or false
          l.share:SetShown(on and result)
          l.share:SetAlpha(st.drop and st.drop.shared and 0.4 or 1)
          l.book:SetShown(on)
          local by = result and l.share or l.gear
          if l.bookBy ~= by then
            l.book:ClearAllPoints()
            l.book:SetPoint("RIGHT", by, "LEFT", -3, 0)
            l.bookBy = by
          end
        end
        -- A 100 or a 1 playing (or waiting) on this list.
        if l and ((l.fx and l.fx.on) or (l.fxQueue and #l.fxQueue > 0)) then playFx(l, st.ls or 1, st.alpha, elapsed) end
        -- The copy's timer runs smoothly, every frame.
        if st.copy and st.drop then
          local left = (not st.drop.done and st.drop.rollEnds) and math.max(0, st.drop.rollEnds - now) or 0
          st.copy.modern.bar:SetValue(left)
          if st.copy.classic.bar:IsShown() then st.copy.classic.bar:SetValue(left) end
        end
      end
    end
    hangAll()
  end

  if sinceSlow >= 0.25 then
    sinceSlow = 0
    -- A drag the game never ended (the piece being dragged went away under the mouse) ends
    -- once the button is up, or everything would stay and follow the mouse.
    if dragging and N.call(IsMouseButtonDown, "LeftButton") == false then stopDrag() end
    if dragging or (N.Options and N.Options:IsOpen()) then
      N:Hold()
    elseif pointing then
      N:Hold(heldBy(pointing))
    end
    if N.Upgrade then N.Upgrade.Step() end
    Panel:Refresh()
  end
end)

Panel.anchor, Panel.states, Panel.ticker = anchor, states, ticker
Panel.stashed = stashed

-- Into and out of combat: rolls waiting for the fight to end go away, and come back.
local fight = CreateFrame("Frame")
pcall(fight.RegisterEvent, fight, "PLAYER_REGEN_DISABLED")
pcall(fight.RegisterEvent, fight, "PLAYER_REGEN_ENABLED")
fight:SetScript("OnEvent", function() Panel:Refresh() end)
Panel.fight = fight
Panel.order = order
Panel:Apply()

-- EllesmereUI hands over its painter at login (only if its skins are on for Need), and Need's
-- windows and lists take its look from then on. Without EllesmereUI this does nothing.
if type(EllesmereUI) == "table" and type(EllesmereUI.RegisterSkin) == "function" then
  pcall(EllesmereUI.RegisterSkin, (...), function(S)
    if type(S) ~= "table" then return end
    skin = S
    Panel:Apply()
  end)
end

-- Shared with the roll history window, so it looks the same.
N.Look = {
  FILE = FILE, KIND = KIND, CLASSES = CLASSES, QUESTION_MARK = QUESTION_MARK,
  isClassic = isClassic, hasAtlas = hasAtlas, setArt = setArt, inline = inline, colored = colored,
  setClassIcon = setClassIcon, itemName = itemName, qualityColor = qualityColor,
}

-- /needui ---------------------------------------------------------------------------------

function N.Command(msg)
  local raw = type(msg) == "string" and msg or ""
  msg = raw:lower():match("^%s*(.-)%s*$")
  local word, rest = msg:match("^(%S*)%s*(.-)$")
  if (word == "score" or word == "why") and N.Upgrade then
    -- /needui score [item] (Shift-click it in), and a player's name for theirs: how Need scores it.
    local link = raw:match("|c%x+|Hitem:.-|h.-|h|r") or raw:match("|Hitem:.-|h.-|h")
    local name
    if link then
      local at = raw:find(link, 1, true)
      name = at and raw:sub(at + #link):match("^%s*(.-)%s*$") or nil
    end
    for i, line in ipairs(N.Upgrade.Explain(link, name)) do
      print(i == 1 and ("|cffffd100Need:|r " .. line) or line)
    end
  elseif word == "test" or word == "demo" or word == "preview" then
    -- A full raid; "/needui test 5" (or dungeon) for a five-player group; "/needui test multi"
    -- for several items at once.
    if rest == "multi" or rest == "many" or rest == "drops" then
      N:DemoMulti()
    else
      N:Demo((rest == "" or rest == "5" or rest == "dungeon" or rest == "group" or rest == "party") and 5 or 40)
    end
  elseif (word == "history" or word == "log" or word == "book") and N.History then
    N.History:Toggle(rest == "example" or rest == "test")
  elseif word == "archive" then
    N.History:Open("archive")
  elseif word == "last" then
    N.Options:ShowLast()
  elseif not N.Options then
    N:Reopen()
  elseif msg == "options" or msg == "settings" or msg == "config" or msg == "setup" then
    N.Options:Open()
  else
    -- Plain /needui opens the Need page, or closes it if it's already open.
    N.Options:Toggle()
  end
end
