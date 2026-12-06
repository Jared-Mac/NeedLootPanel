-- The Need page: your rolls, the test rolls, and the options, in boxed sections (Rolls, Test / Demo,
-- Loot Window, Chat, Display, Hotkeys). It opens with /needui, the gear on the box, or Options > AddOns > Need.
local ADDON, N = ...
local L = N.L -- the player's language (Locale.lua)
local O = { sets = {} }
N.Options = O

local function sound()
  if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
    pcall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
  end
end

local function words(parent, text, font)
  local fs = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlight")
  fs:SetText(text)
  fs:SetJustifyH("LEFT")
  return fs
end

local function heading(parent, text, x, y)
  local fs = words(parent, text, "GameFontNormal")
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  return fs
end

-- The words next to a round choice or a tick box: the template's own if it has them.
local function label(b, text, width)
  local fs = (type(b.text) == "table" and b.text) or (type(b.Text) == "table" and b.Text) or b:CreateFontString(nil, "ARTWORK")
  fs:SetFontObject(GameFontHighlight)
  fs:ClearAllPoints()
  fs:SetPoint("LEFT", b, "RIGHT", 4, 0)
  fs:SetText(text)
  -- Clicking the words works too.
  b:SetHitRectInsets(0, -width, 0, 0)
  b.label = fs
end

local function choice(parent, text, x, y, width, onClick)
  local ok, b = pcall(CreateFrame, "CheckButton", nil, parent, "UIRadioButtonTemplate")
  if not ok or not b then
    b = CreateFrame("CheckButton", nil, parent)
    b:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
    b:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
  end
  b:SetSize(16, 16)
  b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  label(b, text, width)
  b:SetScript("OnClick", function()
    sound()
    onClick()
  end)
  return b
end

local function tickBox(parent, text, x, y, width, onClick)
  local ok, b = pcall(CreateFrame, "CheckButton", nil, parent, "UICheckButtonTemplate")
  if not ok or not b then
    b = CreateFrame("CheckButton", nil, parent)
    b:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
    b:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
  end
  b:SetSize(26, 26)
  b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  label(b, text, width)
  b:SetScript("OnClick", function(self)
    sound()
    onClick(self:GetChecked() and true or false)
  end)
  return b
end

local function button(parent, text, width, onClick)
  local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
  if not ok or not b then
    b = CreateFrame("Button", nil, parent)
    b:SetNormalFontObject(GameFontNormal)
    b:SetHighlightFontObject(GameFontHighlight)
  end
  b:SetSize(width, 22)
  b:SetText(text)
  b:SetScript("OnClick", function()
    sound()
    onClick()
  end)
  return b
end

-- A small box to type a number in (seconds). Enter, or clicking anywhere else, keeps it;
-- Escape puts back what it was. It only takes the keyboard while you're typing in it.
local function numberBox(parent, onSet)
  local ok, e = pcall(CreateFrame, "EditBox", nil, parent, "InputBoxTemplate")
  if not ok or not e then e = CreateFrame("EditBox", nil, parent) end
  e:SetAutoFocus(false)
  e:SetSize(28, 20)
  e:SetNumeric(true)
  e:SetMaxLetters(2)
  e:SetJustifyH("CENTER")
  if e.SetFontObject then e:SetFontObject(GameFontHighlight) end
  e:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEscapePressed", function(self)
    self.cancel = true
    self:ClearFocus()
  end)
  e:SetScript("OnEditFocusLost", function(self)
    self:HighlightText(0, 0)
    local n = not self.cancel and tonumber(self:GetText()) or nil
    self.cancel = nil
    if n then onSet(n) end
    O:Refresh()
  end)
  return e
end

-- A link the player can copy (addons can't open web pages): a small box with the address
-- picked out, ready for Ctrl+C. title: what the box is for ("Buy me a coffee" to start).
local COFFEE = "https://buymeacoffee.com/propxy"
local DISCORD = "https://discord.gg/gXr7EJAav"
local LINK_BLUE, LINK_BLUE_LIT = { 0.35, 0.65, 1 }, { 0.7, 0.86, 1 }
local copyBox
function O:ShowCopy(text, title)
  if not copyBox then
    local ok, f = pcall(CreateFrame, "Frame", "NeedLootPanelCopyFrame", UIParent, "BasicFrameTemplateWithInset")
    if not ok or not f then f = CreateFrame("Frame", "NeedLootPanelCopyFrame", UIParent) end
    f:SetSize(320, 100)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetToplevel(true)
    f:EnableMouse(true)
    local hint = words(f, L["Press Ctrl+C to copy, then paste it in your browser."], "GameFontHighlightSmall")
    hint:SetPoint("TOP", f, "TOP", 0, -34)
    local okBox, edit = pcall(CreateFrame, "EditBox", nil, f, "InputBoxTemplate")
    if not okBox or not edit then edit = CreateFrame("EditBox", nil, f) end
    edit:SetSize(270, 20)
    edit:SetPoint("TOP", hint, "BOTTOM", 0, -10)
    edit:SetAutoFocus(false)
    if edit.SetFontObject then edit:SetFontObject(ChatFontNormal or GameFontHighlight) end
    -- Typing can't change it; it just picks the address out again.
    edit:SetScript("OnTextChanged", function(self, typed)
      if typed then
        self:SetText(f.text)
        self:HighlightText()
      end
    end)
    edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    edit:SetScript("OnEscapePressed", function() f:Hide() end)
    edit:SetScript("OnEnterPressed", function() f:Hide() end)
    f:SetScript("OnHide", function() edit:ClearFocus() end)
    f.edit = edit
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "NeedLootPanelCopyFrame") end
    copyBox = f
  end
  copyBox.text = text
  copyBox.what = title or L["Buy me a coffee"]
  if type(copyBox.TitleText) == "table" then copyBox.TitleText:SetText(copyBox.what) end
  copyBox.edit:SetText(text)
  copyBox:Show()
  copyBox.edit:SetFocus()
  copyBox.edit:HighlightText()
  return copyBox
end

-- color: { r, g, b } for the words (gold to start), and a lighter one for pointing at them.
local function link(parent, text, onClick, color, lit)
  local b = CreateFrame("Button", nil, parent)
  local fs = b:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
  fs:SetText(text)
  if color then fs:SetTextColor(color[1], color[2], color[3]) end
  fs:SetPoint("RIGHT", b, "RIGHT", 0, 0)
  -- As wide as its words, so links side by side don't cover each other.
  local w = fs.GetStringWidth and fs:GetStringWidth() or 0
  b:SetSize((w and w > 0) and math.ceil(w) + 4 or 120, 18)
  b.label = fs
  b:SetScript("OnEnter", function()
    fs:SetFontObject(GameFontHighlightSmall)
    if lit then fs:SetTextColor(lit[1], lit[2], lit[3]) end
  end)
  b:SetScript("OnLeave", function()
    fs:SetFontObject(GameFontNormalSmall)
    if color then fs:SetTextColor(color[1], color[2], color[3]) end
  end)
  b:SetScript("OnClick", function()
    sound()
    onClick()
  end)
  return b
end

-- Every few seconds the shine that sweeps across the game's own "You won" loot toast passes
-- over a link's words. It only runs while the page is open; without the game's art there's
-- simply no shine.
local SHEEN_ATLAS = "loottoast-sheen"
local SHINE_EVERY, SHINE_TIME = 6, 0.9
local SHEEN_W = 30

local function atlasOK(name)
  return C_Texture and C_Texture.GetAtlasInfo and N.call(C_Texture.GetAtlasInfo, name) and true or false
end

local function shine(b)
  local fs = b.label
  if not atlasOK(SHEEN_ATLAS) then return end
  -- The shine stays on the words: it's cut off at their edges.
  local clip = CreateFrame("Frame", nil, b)
  clip:SetPoint("TOPLEFT", fs, "TOPLEFT", -2, 3)
  clip:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", 2, -3)
  if clip.SetClipsChildren then clip:SetClipsChildren(true) end
  clip:SetFrameLevel(b:GetFrameLevel() + 1)
  local sheen = clip:CreateTexture(nil, "OVERLAY")
  sheen:SetAtlas(SHEEN_ATLAS)
  sheen:SetBlendMode("ADD")
  sheen:SetSize(SHEEN_W, 22)
  sheen:SetAlpha(0)
  b.sheen, b.sheenClip = sheen, clip
  -- The first shine comes a moment after the page opens.
  b.shineT = SHINE_EVERY - 1.5
  b:SetScript("OnShow", function(self) self.shineT = SHINE_EVERY - 1.5 end)
  b:SetScript("OnUpdate", function(self, elapsed)
    local t = (self.shineT or 0) + (tonumber(elapsed) or 0)
    self.shineT = t
    local at = t % SHINE_EVERY
    if at < SHINE_TIME then
      local f = at / SHINE_TIME
      local width = (tonumber(fs:GetStringWidth()) or 0) + 4
      self.sheen:ClearAllPoints()
      self.sheen:SetPoint("CENTER", self.sheenClip, "LEFT", -SHEEN_W / 2 + (width + SHEEN_W) * f, 0)
      self.sheen:SetAlpha(0.7 * math.sin(f * math.pi))
    else
      self.sheen:SetAlpha(0)
    end
  end)
end

-- Puts something on the box when it isn't up, so changes can be seen straight away: the last
-- rolls if there are any, or else the made-up one.
function O:Preview()
  if N.Panel and not N.Panel:Showing() and not N:Reopen() then N:Demo() end
end

function O:ShowLast()
  if not N:Reopen() then
    print("|cffffd100Need:|r " .. L["no loot rolls yet. The Test / Demo buttons on the Need page show made-up ones."])
  end
end

function O:ResetAll()
  -- Everything but having seen the popup about what happens after you pick.
  NeedLootPanelState = { notice = type(NeedLootPanelState) == "table" and NeedLootPanelState.notice or nil }
  N.Panel:ResetSpot()
  N.Panel:Apply()
  self:Refresh()
end

-- What the price tick box says it reads from: the auction addon Need found, or what it needs.
local function priceSource()
  local found = N.Price and N.Price.Installed() or {}
  if #found > 0 then return L["Prices from %s."]:format(found[1]) end
  return L["Needs Auctioneer, AuctionMaster, Auctionator or TSM."]
end

-- What the upgrade tick box says.
local function upgradeSource()
  return L["Need's own scores, from role and gear."]
end

-- The BETA note: a short popup when Upgrade % for others is turned on, saying what the numbers
-- are. It fades and grows in gently (the game's own animations, smooth at any frame rate),
-- and fades out when closed. Escape closes it too.
local BETA_LINES = {
  "Next to each roll, Need shows roughly how much better (green) or worse (red) the item is for that player.",
  "",
  "These are rough estimates:",
  "- Each player's spec is guessed from their group role. The game doesn't tell addons anyone's talents.",
  "- Need scores items with its own simple stat values. Hit and crit aren't counted yet.",
  "- Other players' numbers (with a ~) use the gear Need sees when it inspects them.",
  "",
  "It's in beta, so some numbers will be off. Type /needui score and Shift-click an item to see how Need worked it out, and tell us on Need's CurseForge page if something looks wrong.",
}
local function betaText()
  local out = {}
  for i, line in ipairs(BETA_LINES) do out[i] = line == "" and "" or L[line] end
  return table.concat(out, "\n")
end

-- Calls an animation method if this client has it (the popup still shows without them).
local function try(obj, method, ...)
  if obj and type(obj[method]) == "function" then pcall(obj[method], obj, ...) end
end

local function animation(frame, fromAlpha, toAlpha, fromScale, duration)
  if type(frame.CreateAnimationGroup) ~= "function" then return nil end
  local ok, group = pcall(frame.CreateAnimationGroup, frame)
  if not ok or not group or type(group.CreateAnimation) ~= "function" then return nil end
  local okFade, fade = pcall(group.CreateAnimation, group, "Alpha")
  if okFade and fade then
    try(fade, "SetFromAlpha", fromAlpha)
    try(fade, "SetToAlpha", toAlpha)
    try(fade, "SetDuration", duration)
    try(fade, "SetSmoothing", toAlpha > fromAlpha and "OUT" or "IN")
  end
  if fromScale then
    local okGrow, grow = pcall(group.CreateAnimation, group, "Scale")
    if okGrow and grow then
      try(grow, "SetScaleFrom", fromScale, fromScale)
      try(grow, "SetScaleTo", 1, 1)
      try(grow, "SetDuration", duration)
      try(grow, "SetSmoothing", "OUT")
    end
  end
  try(group, "SetToFinalAlpha", true)
  return group
end

local betaBox
function O:ShowBeta()
  if not betaBox then
    local ok, f = pcall(CreateFrame, "Frame", "NeedLootPanelBetaFrame", UIParent, "BasicFrameTemplateWithInset")
    if not ok or not f then f = CreateFrame("Frame", "NeedLootPanelBetaFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil) end
    f:SetSize(390, 312)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetToplevel(true)
    f:EnableMouse(true)
    if type(f.TitleText) == "table" then f.TitleText:SetText(L["Upgrade % for others"]) end
    f.beta = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.beta:SetPoint("TOP", f, "TOP", 0, -34)
    f.beta:SetText("BETA")
    f.beta:SetTextColor(0.25, 1, 0.25)
    if type(GameFontNormalLarge) == "table" and type(GameFontNormalLarge.GetFont) == "function" then
      local okFont, file, size = pcall(GameFontNormalLarge.GetFont, GameFontNormalLarge)
      if okFont and file then pcall(f.beta.SetFont, f.beta, file, (size or 16) + 4, "OUTLINE") end
    end
    f.body = words(f, betaText(), "GameFontHighlight")
    f.body:SetPoint("TOP", f.beta, "BOTTOM", 0, -12)
    f.body:SetWidth(350)
    -- Taller when the words run longer (some languages need more lines).
    local tall = tonumber(f.body.GetStringHeight and f.body:GetStringHeight())
    if tall and tall > 196 then f:SetHeight(312 + (tall - 196)) end
    f.ok = button(f, L["Got it"], 100, function() O:HideBeta() end)
    f.ok:SetPoint("BOTTOM", f, "BOTTOM", 0, 16)
    f.intro = animation(f, 0, 1, 0.94, 0.25)
    f.outro = animation(f, 1, 0, nil, 0.15)
    if f.outro then try(f.outro, "SetScript", "OnFinished", function() f:Hide() f:SetAlpha(1) end) end
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "NeedLootPanelBetaFrame") end
    betaBox = f
  end
  try(betaBox.outro, "Stop")
  betaBox:SetAlpha(1)
  betaBox:Show()
  if betaBox.intro then
    try(betaBox.intro, "Stop")
    try(betaBox.intro, "Play")
  end
  return betaBox
end

function O:HideBeta()
  if not betaBox or not betaBox:IsShown() then return end
  if betaBox.outro then
    try(betaBox.outro, "Play")
  else
    betaBox:Hide()
  end
end

-- The page is laid out in boxed sections, each with a title, in two columns: Rolls, Test / Demo,
-- Loot Window (its look, the window's and the list's sizes, how long it stays and its place) and
-- Chat on the left; Display (what the lists show and which way they open) and Hotkeys on the
-- right. Built twice: in the Need window and in the game's options (where it scrolls).
local CARD_W, CARD_GAP = 286, 10
local COLUMN = CARD_W + 12 -- from the left column to the right one

local function card(parent, title, x, y, height)
  local f = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  f:SetSize(CARD_W, height)
  if f.SetBackdrop then
    f:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 12,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(0.06, 0.06, 0.08, 0.75)
    f:SetBackdropBorderColor(0.45, 0.45, 0.5, 0.9)
  end
  f.title = heading(f, title, 12, -10)
  return f
end

-- A grey line under a control, lined up with its words.
local function hint(parent, text, x, y)
  local fs = words(parent, text, "GameFontDisableSmall")
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  return fs
end

-- A small label on the left of a row in a section ("Style", "Size", "Position").
local function rowLabel(parent, text, x, y)
  local fs = words(parent, text, "GameFontNormalSmall")
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  return fs
end

-- A big bold green BETA, next to a NEW tag.
local function betaTag(parent, after)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  fs:SetPoint("LEFT", after, "RIGHT", 6, 0)
  fs:SetText("BETA")
  fs:SetTextColor(0.25, 1, 0.25)
  if type(GameFontNormalLarge) == "table" and type(GameFontNormalLarge.GetFont) == "function" then
    local ok, file, size = pcall(GameFontNormalLarge.GetFont, GameFontNormalLarge)
    if ok and file then pcall(fs.SetFont, fs, file, size or 16, "OUTLINE") end
  end
  return fs
end

-- A red * NEW * over an option that's new (just the words, no box).
local function newTag(parent, x, y)
  local f = CreateFrame("Frame", nil, parent)
  f:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  f:SetSize(54, 14)
  f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.text:SetPoint("LEFT", f, "LEFT", 0, 0)
  f.text:SetText(L["* NEW *"])
  f.text:SetTextColor(1, 0.25, 0.25)
  return f
end

-- Hotkeys: a box per action showing its key. Click a box, then press a key (Escape stops
-- waiting); right-click a box to clear it.
--
-- A box takes the keyboard only while it waits for a key. In WoW, a frame with a key handler
-- takes every key press (so you couldn't move with the Need page open), so the handler is put
-- on when a box starts waiting and taken off as soon as it stops.
local waiting -- the box waiting for a key
local function showKey(b)
  if waiting == b then
    b:SetText("|cffffffff" .. L["Press a key"] .. "|r")
  else
    local key = N.Keys and N.Keys.KeyOf(b.action)
    b:SetText(key and N.Keys.Text(key) or ("|cff808080" .. L["Not set"] .. "|r"))
  end
end

local function stopWaiting()
  local b = waiting
  waiting = nil
  if b then
    b:SetScript("OnKeyDown", nil)
    b:EnableKeyboard(false)
    showKey(b)
  end
end

local function onKey(self, key)
  if waiting ~= self then
    stopWaiting()
    return
  end
  if key == "ESCAPE" then
    stopWaiting()
    return
  end
  if N.Keys.Ignored(key) then return end
  local chord = N.Keys.Chord(key)
  stopWaiting()
  N.Keys.Set(self.action, chord)
  O:Refresh()
end

local function keyBox(parent, action)
  local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
  if not ok or not b then
    b = CreateFrame("Button", nil, parent)
    b:SetNormalFontObject(GameFontNormal)
    b:SetHighlightFontObject(GameFontHighlight)
  end
  b:SetSize(124, 20)
  b:EnableKeyboard(false)
  b.action = action
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:SetScript("OnClick", function(self, mouse)
    sound()
    if mouse == "RightButton" then
      stopWaiting()
      if N.Keys then N.Keys.Clear(self.action) end
    elseif waiting == self then
      stopWaiting()
    else
      stopWaiting()
      if N.Keys and not N.Keys.Blocked() then
        waiting = self
        self:SetScript("OnKeyDown", onKey)
        self:EnableKeyboard(true)
      end
    end
    O:Refresh()
  end)
  b:SetScript("OnHide", function(self)
    if waiting == self then stopWaiting() end
  end)
  return b
end

-- A size row's - 100% + (for the window's size or the list's).
local function sizeRow(parent, key, y)
  local smaller = button(parent, "-", 26, function() N.Set(key, N.Get(key) - N.SIZE_STEP) end)
  smaller:SetPoint("TOPLEFT", parent, "TOPLEFT", 84, y)
  local text = words(parent, "100%")
  text:SetWidth(50)
  text:SetJustifyH("CENTER")
  text:SetPoint("LEFT", smaller, "RIGHT", 2, 0)
  local bigger = button(parent, "+", 26, function() N.Set(key, N.Get(key) + N.SIZE_STEP) end)
  bigger:SetPoint("LEFT", text, "RIGHT", 2, 0)
  return smaller, text, bigger
end

local function showSize(smaller, text, bigger, size)
  text:SetText(math.floor(size * 100 + 0.5) .. "%")
  smaller:SetEnabled(size > N.SIZE_MIN + 0.001)
  bigger:SetEnabled(size < N.SIZE_MAX - 0.001)
end

-- Which way a list opens: Below (as before), Above, Left or Right of its window. On a line of
-- their own under their label, evenly spaced, so each word sits clearly with its own circle.
local OPENS = { { "below", "Below", 40 }, { "above", "Above", 40 }, { "left", "Left", 40 }, { "right", "Right", 40 } }
local OPENS_X, OPENS_STEP = 16, 64

-- After I pick: what happens to an item's window once you've picked Need, Greed or Pass. Each
-- choice with a line saying what it does.
local PICKED = {
  { "keep", "Keep", "The window stays until the win." },
  { "shrink", "One line", "Only its line stays, with who won." },
  { "hide", "Hide", "The window and its line go at once." },
}
local PICKED_X, PICKED_STEP = 16, 86

local function pickedHint(picked)
  for _, way in ipairs(PICKED) do
    if way[1] == picked then return L[way[3]] end
  end
  return ""
end

-- The announcement about it: once for each player, the first time they log in with this version
-- (or at all). It shows the choices (to pick from right there, each saying what it does) and how
-- long things stay after the win. It fades and grows in like the BETA note, and Escape closes it.
-- Each piece hangs under the one before, so longer words (some languages) push the rest down.
N.NOTICE = 1
local noticeBox
local NOTICE_W, NOTICE_TEXT = 600, 552
-- Each choice has a little scene beside it showing what it does (Panel:NewScene): Need's own
-- window and line at 60%, in a column on the right. Clicking a scene picks its choice.
local SCENE_SCALE, SCENE_COL = 0.6, 176
local SCENE_W, SCENE_H = 277 * 0.6, 116 * 0.6
local NOTICE_WAYS = {
  keep = "The full window stays until the last person rolls / someone wins.",
  shrink = "Loot toast disappears, but the list bar stays.",
  hide = "Traditional behaviour, loot toast and list disappear after you select Need / Greed or Pass.",
}

-- - [2] sec + after the win, hung under another piece (anchor).
local function staysRow(parent, anchor, dy)
  local row = {}
  row.shorter = button(parent, "-", 26, function() N.Set("linger", N.NextLinger(-1)) end)
  row.shorter:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, dy)
  row.box = numberBox(parent, function(n) N.Set("linger", n) end)
  row.box:SetPoint("LEFT", row.shorter, "RIGHT", 10, 0)
  row.unit = words(parent, L["sec"], "GameFontHighlightSmall")
  row.unit:SetPoint("LEFT", row.box, "RIGHT", 4, 0)
  row.longer = button(parent, "+", 26, function() N.Set("linger", N.NextLinger(1)) end)
  row.longer:SetPoint("LEFT", row.unit, "RIGHT", 6, 0)
  row.hint = words(parent, L["after the win"], "GameFontDisableSmall")
  row.hint:SetPoint("LEFT", row.longer, "RIGHT", 6, 0)
  return row
end

local function showStays(row, linger)
  -- Not while it's being typed in.
  if not row.box:HasFocus() then row.box:SetText(tostring(linger)) end
  row.shorter:SetEnabled(linger > N.LINGER_MIN)
  row.longer:SetEnabled(linger < N.LINGER_MAX)
end

local function refreshNotice()
  if not noticeBox then return end
  local picked = N.Get("picked")
  for key, b in pairs(noticeBox.picked) do b:SetChecked(picked == key) end
  showStays(noticeBox.stays, N.Get("linger"))
end

-- A piece of text NOTICE_TEXT wide (it wraps), hung under another piece. Returns it and its height.
local function noticeText(f, text, font, anchor, dx, dy, width)
  local fs = words(f, text, font)
  fs:SetWidth(width or NOTICE_TEXT)
  fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", dx, dy)
  return fs, tonumber(fs.GetStringHeight and fs:GetStringHeight()) or 12
end

function O:ShowNotice()
  if not noticeBox then
    local ok, f = pcall(CreateFrame, "Frame", "NeedLootPanelNoticeFrame", UIParent, "BasicFrameTemplateWithInset")
    if not ok or not f then f = CreateFrame("Frame", "NeedLootPanelNoticeFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil) end
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:EnableMouse(true)
    if type(f.TitleText) == "table" then f.TitleText:SetText("Need") end
    local tall, h = 34, 0
    f.heading = words(f, L["NEED - IMPORTANT ANNOUNCEMENT\n(Loot Toast Behaviour)"], "GameFontNormalLarge")
    f.heading:SetWidth(NOTICE_TEXT)
    f.heading:SetJustifyH("CENTER")
    f.heading:SetPoint("TOP", f, "TOP", 0, -tall)
    tall = tall + (tonumber(f.heading.GetStringHeight and f.heading:GetStringHeight()) or 32)
    f.intro, h = noticeText(f, L["Please select what you'd like to happen to the loot toast after you select Need, Greed or Pass."],
      "GameFontHighlight", f.heading, 0, -12)
    tall = tall + 12 + h
    -- The three choices, each with what it does under it and its scene beside it. One line is
    -- the one to recommend.
    f.picked, f.hints, f.scenes, f.sceneButtons = {}, {}, {}, {}
    local above, extra = f.intro, 0
    for _, way in ipairs(PICKED) do
      local key = way[1]
      local text = L[way[2]]
      if key == "shrink" then text = text .. " |cff40ff40(" .. L["RECOMMENDED"] .. ")|r" end
      local b = choice(f, text, 0, 0, NOTICE_TEXT - SCENE_COL - 20, function() N.Set("picked", key) end)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", above, "BOTTOMLEFT", above == f.intro and 0 or -20, -12 - extra)
      f.picked[key] = b
      f.hints[key], h = noticeText(f, L[NOTICE_WAYS[key]], "GameFontHighlightSmall", b, 20, -3, NOTICE_TEXT - SCENE_COL - 20)
      -- The scene, on a button that picks this choice when clicked (the scene itself takes no clicks).
      local hold = CreateFrame("Button", nil, f)
      hold:SetSize(SCENE_W, SCENE_H)
      hold:SetPoint("TOPLEFT", b, "TOPLEFT", NOTICE_TEXT - SCENE_COL + 10, 2)
      hold:SetScript("OnClick", function()
        sound()
        N.Set("picked", key)
      end)
      local lit = hold:CreateTexture(nil, "HIGHLIGHT")
      lit:SetAllPoints(hold)
      lit:SetColorTexture(1, 1, 1, 0.06)
      f.sceneButtons[key] = hold
      if N.Panel and N.Panel.NewScene then
        local ok2, sc = pcall(N.Panel.NewScene, N.Panel, hold, key)
        if ok2 and sc then
          sc:SetScale(SCENE_SCALE)
          sc:SetPoint("TOP", hold, "TOP", 0, 0)
          f.scenes[key] = sc
        end
      end
      local block = math.max(16 + 3 + h, SCENE_H)
      extra = block - (16 + 3 + h)
      tall = tall + 12 + block
      above = f.hints[key]
    end
    -- The scenes play in step, only while the announcement is up.
    f.clock = 0
    f:SetScript("OnShow", function(self) self.clock = 0 end)
    f:SetScript("OnUpdate", function(self, elapsed)
      local loop = N.Panel and N.Panel.SCENE_LOOP or 6
      self.clock = ((self.clock or 0) + (tonumber(elapsed) or 0)) % loop
      for _, sc in pairs(self.scenes) do pcall(N.Panel.SceneAt, sc, self.clock) end
    end)
    -- A thin line, then how long it stays after the win.
    f.rule = f:CreateTexture(nil, "ARTWORK")
    f.rule:SetColorTexture(1, 1, 1, 0.15)
    f.rule:SetSize(NOTICE_TEXT, 1)
    f.rule:SetPoint("TOPLEFT", above, "BOTTOMLEFT", -20, -14 - extra)
    tall = tall + 14 + 1
    f.staysAsk, h = noticeText(f, L["How long would you like the Loot toast + List to stay after a winner?"],
      "GameFontHighlight", f.rule, 0, -12)
    tall = tall + 12 + h
    f.stays = staysRow(f, f.staysAsk, -8)
    tall = tall + 8 + 22
    f.footer, h = noticeText(f, L["IMPORTANT: This can be changed at any time in the settings, just type /needui"],
      "GameFontNormalSmall", f.stays.shorter, 0, -14)
    tall = tall + 14 + h
    f:SetSize(NOTICE_W, tall + 16 + 22 + 16)
    -- The scenes start at the beginning of their loop.
    for _, sc in pairs(f.scenes) do pcall(N.Panel.SceneAt, sc, 0) end
    f.ok = button(f, L["Got it"], 100, function() O:HideNotice() end)
    f.ok:SetPoint("BOTTOM", f, "BOTTOM", 0, 16)
    f.intro2 = animation(f, 0, 1, 0.94, 0.25)
    f.outro = animation(f, 1, 0, nil, 0.15)
    if f.outro then try(f.outro, "SetScript", "OnFinished", function() f:Hide() f:SetAlpha(1) end) end
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "NeedLootPanelNoticeFrame") end
    noticeBox = f
  end
  refreshNotice()
  try(noticeBox.outro, "Stop")
  noticeBox:SetAlpha(1)
  noticeBox:Show()
  if noticeBox.intro2 then
    try(noticeBox.intro2, "Stop")
    try(noticeBox.intro2, "Play")
  end
  return noticeBox
end

function O:HideNotice()
  if not noticeBox or not noticeBox:IsShown() then return end
  if noticeBox.outro then
    try(noticeBox.outro, "Play")
  else
    noticeBox:Hide()
  end
end

-- Shows the popup if this player hasn't seen it yet (not in a fight: then once it ends). True
-- if it showed.
function O:MaybeNotice()
  if type(NeedLootPanelState) ~= "table" or (tonumber(NeedLootPanelState.notice) or 0) >= N.NOTICE then return false end
  if N.call(InCombatLockdown) == true then
    self.events:RegisterEvent("PLAYER_REGEN_ENABLED")
    return false
  end
  NeedLootPanelState.notice = N.NOTICE
  self:ShowNotice()
  return true
end

local function build(parent, x, y)
  local set = { cards = {}, keys = {} }
  local cards = set.cards

  set.about = words(parent, L["Under each Need / Greed window: who picked what, their rolls, and who got it."], "GameFontHighlightSmall")
  set.about:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 2, y)
  set.about:SetWidth(CARD_W * 2 + 12)
  y = y - 22
  local top = y

  -- Left column -------------------------------------------------------------------------------
  local left = x
  cards.rolls = card(parent, L["Rolls"], left, y, 116)
  set.last = button(cards.rolls, L["Show last rolls"], 124, function() O:ShowLast() end)
  set.last:SetPoint("TOPLEFT", cards.rolls, "TOPLEFT", 12, -32)
  set.history = button(cards.rolls, L["Roll history"], 124, function() if N.History then N.History:Open(false) end end)
  set.history:SetPoint("LEFT", set.last, "RIGHT", 8, 0)
  -- Off to start: rolls wait out of sight while you're in combat.
  set.newCombat = newTag(cards.rolls, 14, -58)
  set.combat = tickBox(cards.rolls, L["Hide loot rolls in combat"], 10, -70, 220,
    function(on) N.Set("combat", on and "wait" or "show") end)
  set.combatHint = hint(cards.rolls, L["They show when the fight ends, or with 15 s left."], 40, -94)
  y = y - 116 - CARD_GAP

  -- Made-up rolls to try things with.
  cards.test = card(parent, L["Test / Demo"], left, y, 80)
  set.raid = button(cards.test, L["Raid (40)"], 74, function() N:Demo(40) end)
  set.raid:SetPoint("TOPLEFT", cards.test, "TOPLEFT", 12, -32)
  set.dungeon = button(cards.test, L["Dungeon (5)"], 84, function() N:Demo(5) end)
  set.dungeon:SetPoint("LEFT", set.raid, "RIGHT", 4, 0)
  set.multi = button(cards.test, L["Multi Loot Drop"], 98, function() N:DemoMulti() end)
  set.multi:SetPoint("LEFT", set.dungeon, "RIGHT", 4, 0)
  set.preview = set.raid
  set.testHint = hint(cards.test, L["Click Need, Greed or Pass on the test window."], 14, -60)
  y = y - 80 - CARD_GAP

  -- The loot windows: their look, their size, how long they stay and where they show.
  cards.window = card(parent, L["Loot Window"], left, y, 269)
  local w = cards.window
  set.styleLabel = rowLabel(w, L["Style"], 14, -37)
  set.modern = choice(w, L["Match the game"], 62, -34, 110, function() N.Set("look", "modern") end)
  set.classic = choice(w, L["Classic"], 190, -34, 70, function() N.Set("look", "classic") end)
  -- The window and the list each have their own size.
  set.sizeLabel = rowLabel(w, L["Window size"], 14, -64)
  set.smaller, set.sizeText, set.bigger = sizeRow(w, "size", -58)
  set.newListSize = newTag(w, 14, -84)
  set.listSizeLabel = rowLabel(w, L["List size"], 14, -100)
  set.listSmaller, set.listSizeText, set.listBigger = sizeRow(w, "listSize", -94)
  -- How long a finished roll's window and list stay once the winner is known.
  set.newLinger = newTag(w, 14, -120)
  set.lingerLabel = rowLabel(w, L["Stays"], 14, -136)
  set.shorter = button(w, "-", 26, function() N.Set("linger", N.NextLinger(-1)) end)
  set.shorter:SetPoint("TOPLEFT", w, "TOPLEFT", 84, -130)
  -- Type any number of seconds (1 to 60), or step a second at a time with - and +.
  set.lingerBox = numberBox(w, function(n) N.Set("linger", n) end)
  set.lingerBox:SetPoint("LEFT", set.shorter, "RIGHT", 10, 0)
  set.lingerUnit = words(w, L["sec"], "GameFontHighlightSmall")
  set.lingerUnit:SetPoint("LEFT", set.lingerBox, "RIGHT", 4, 0)
  set.longer = button(w, "+", 26, function() N.Set("linger", N.NextLinger(1)) end)
  set.longer:SetPoint("LEFT", set.lingerUnit, "RIGHT", 6, 0)
  set.lingerHint = words(w, L["after the win"], "GameFontDisableSmall")
  set.lingerHint:SetPoint("LEFT", set.longer, "RIGHT", 6, 0)
  set.placeLabel = rowLabel(w, L["Position"], 14, -162)
  set.loot = choice(w, L["Where the game puts them"], 22, -180, 200, function() N.Set("spot", "loot") end)
  set.free = choice(w, L["Somewhere I choose"], 22, -201, 200, function()
    N.Set("spot", "free")
    O:Preview()
  end)
  set.addons = choice(w, L["Leave it to my other addons"], 22, -222, 200, function()
    N.Set("spot", "addons")
  end)
  set.hint = hint(w, L["Drag the preview to move."], 44, -245)
  set.reset = button(w, L["Reset spot"], 90, function() N.Panel:ResetSpot() end)
  set.reset:SetPoint("TOPRIGHT", w, "TOPRIGHT", -12, -239)
  y = y - 269 - CARD_GAP

  cards.chat = card(parent, L["Chat"], left, y, 64)
  set.hideChat = tickBox(cards.chat, L["Hide roll messages in chat"], 10, -26, 200,
    function(on) N.Set("chat", on and "hide" or "show") end)
  set.chatHint = hint(cards.chat, L["Who won still shows in chat."], 40, -48)
  local leftBottom = y - 64

  -- Right column ------------------------------------------------------------------------------
  local right = x + COLUMN
  y = top
  -- What the lists show. Each new option has a red * NEW * tag over it.
  cards.display = card(parent, L["Display"], right, y, 446)
  local d = cards.display
  set.always = tickBox(d, L["Always show the full list"], 10, -28, 200,
    function(on) N.Set("details", on and "always" or "hover") end)
  -- After I pick: Keep, One line or Hide, with a line saying what the chosen one does.
  set.pickedLabel = rowLabel(d, L["After I pick"], 14, -60)
  set.newPicked = newTag(d, 0, 0)
  set.newPicked:ClearAllPoints()
  set.newPicked:SetPoint("LEFT", set.pickedLabel, "RIGHT", 8, 0)
  set.picked = {}
  for i, way in ipairs(PICKED) do
    set.picked[way[1]] = choice(d, L[way[2]], PICKED_X + (i - 1) * PICKED_STEP, -76, 62,
      function() N.Set("picked", way[1]) end)
  end
  set.pickedHint = hint(d, "", 16, -96)
  -- Off to start: right-click Need's window (once you've picked) to shrink it into its line.
  set.newRightMin = newTag(d, 14, -116)
  set.rightMin = tickBox(d, L["Right-click to minimize"], 10, -128, 220,
    function(on) N.Set("rightMin", on and "on" or "off") end)
  set.showSpec = tickBox(d, L["Show Main spec / Off spec"], 10, -154, 220,
    function(on) N.Set("spec", on and "show" or "hide") end)
  set.newOpens = newTag(d, 14, -182)
  set.opensLabel = rowLabel(d, L["List opens"], 14, -198)
  set.opens = {}
  for i, way in ipairs(OPENS) do
    set.opens[way[1]] = choice(d, L[way[2]], OPENS_X + (i - 1) * OPENS_STEP, -214, way[3],
      function() N.Set("opens", way[1]) end)
  end
  set.newFun = newTag(d, 14, -242)
  set.fun = tickBox(d, L["Fun effects for 100s and 1s"], 10, -254, 220,
    function(on) N.Set("fun", on and "on" or "off") end)
  set.newBoe = newTag(d, 14, -282)
  set.showBoe = tickBox(d, L["Show BOE tag"], 10, -294, 200,
    function(on) N.Set("boe", on and "show" or "hide") end)
  set.newPrice = newTag(d, 14, -322)
  set.showPrice = tickBox(d, L["Show auction price"], 10, -334, 200,
    function(on) N.Set("ah", on and "show" or "hide") end)
  -- Two lines of room: with no auction addon it names the ones that work.
  set.priceHint = hint(d, priceSource(), 40, -358)
  set.priceHint:SetWidth(CARD_W - 52)
  -- Off to start: upgrade % next to each player's roll. Turning it on explains it.
  set.newUpgrades = newTag(d, 14, -388)
  set.betaTag = betaTag(d, set.newUpgrades.text)
  set.upgrades = tickBox(d, L["Upgrade % for others"], 10, -404, 220, function(on)
    N.Set("upgrades", on and "on" or "off")
    if on then O:ShowBeta() end
  end)
  set.upgradeHint = hint(d, upgradeSource(), 40, -428)
  y = y - 446 - CARD_GAP

  -- Keys for Need's actions, the same ones as in the game's Key Bindings.
  cards.keys = card(parent, L["Hotkeys"], right, y, 148)
  local k = cards.keys
  set.newKeys = newTag(k, 0, 0)
  set.newKeys:ClearAllPoints()
  set.newKeys:SetPoint("LEFT", k.title, "RIGHT", 8, 0)
  for i, entry in ipairs(N.Keys and N.Keys.LIST or {}) do
    local box = keyBox(k, entry.action)
    box:SetPoint("TOPRIGHT", k, "TOPRIGHT", -12, -30 - (i - 1) * 24)
    box.label = words(k, L[entry.text], "GameFontHighlightSmall")
    box.label:SetPoint("TOPLEFT", k, "TOPLEFT", 14, -35 - (i - 1) * 24)
    set.keys[i] = box
  end
  set.keysHint = hint(k, L["Click a box, then press a key. Right-click clears it."], 14, -128)
  local rightBottom = y - 148

  -- Under both columns ------------------------------------------------------------------------
  y = math.min(leftBottom, rightBottom) - 12
  set.defaults = button(parent, L["Reset all"], 90, function() O:ResetAll() end)
  set.defaults:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 2, y)
  set.coffee = link(parent, L["Buy me a coffee"], function() O:ShowCopy(COFFEE) end)
  set.coffee:SetPoint("TOPRIGHT", parent, "TOPLEFT", x + COLUMN + CARD_W, y - 2)
  shine(set.coffee)
  -- Report a bug: Need's Discord, in blue, just left of the coffee link.
  set.bug = link(parent, L["Report a bug"], function() O:ShowCopy(DISCORD, L["Report a bug"]) end, LINK_BLUE, LINK_BLUE_LIT)
  set.bug:SetPoint("TOPRIGHT", set.coffee, "TOPLEFT", -16, 0)
  set.bottom = y - 22

  O.sets[#O.sets + 1] = set
  return set
end

function O:Refresh()
  local look, spot, size, always = N.Get("look"), N.Get("spot"), N.Get("size"), N.Get("details") == "always"
  local linger = N.Get("linger")
  for _, set in ipairs(self.sets) do
    set.modern:SetChecked(look == "modern")
    set.classic:SetChecked(look == "classic")
    set.loot:SetChecked(spot == "loot")
    set.free:SetChecked(spot == "free")
    set.addons:SetChecked(spot == "addons")
    set.hint:SetText(spot == "addons" and L["For UI addons that move loot windows."] or L["Drag the preview to move."])
    set.hint:SetShown(spot == "free" or spot == "addons")
    set.reset:SetShown(spot == "free")
    showSize(set.smaller, set.sizeText, set.bigger, size)
    showSize(set.listSmaller, set.listSizeText, set.listBigger, N.Get("listSize"))
    for key, b in pairs(set.opens) do b:SetChecked(N.Get("opens") == key) end
    -- Not while it's being typed in.
    if not set.lingerBox:HasFocus() then set.lingerBox:SetText(tostring(linger)) end
    set.shorter:SetEnabled(linger > N.LINGER_MIN)
    set.longer:SetEnabled(linger < N.LINGER_MAX)
    set.always:SetChecked(always)
    set.hideChat:SetChecked(N.Get("chat") == "hide")
    set.combat:SetChecked(N.Get("combat") == "wait")
    local picked = N.Get("picked")
    for key, b in pairs(set.picked) do b:SetChecked(picked == key) end
    set.pickedHint:SetText(pickedHint(picked))
    set.rightMin:SetChecked(N.Get("rightMin") == "on")
    set.showSpec:SetChecked(N.ShowSpec())
    set.fun:SetChecked(N.Get("fun") ~= "off")
    set.showBoe:SetChecked(N.Get("boe") ~= "hide")
    set.showPrice:SetChecked(N.Get("ah") ~= "hide")
    set.priceHint:SetText(priceSource())
    set.upgrades:SetChecked(N.Get("upgrades") == "on")
    set.upgradeHint:SetText(upgradeSource())
    for _, box in ipairs(set.keys) do showKey(box) end
  end
  refreshNotice()
end

-- The Need window ---------------------------------------------------------------------------

local okWin, win = pcall(CreateFrame, "Frame", "NeedLootPanelOptionsFrame", UIParent, "BasicFrameTemplateWithInset")
if not okWin or not win then
  win = CreateFrame("Frame", "NeedLootPanelOptionsFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  if win.SetBackdrop then
    win:SetBackdrop({
      bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
      edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
      tile = true, tileSize = 32, edgeSize = 32,
      insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
  end
end
win:SetSize(620, 704)
win:SetPoint("TOP", UIParent, "TOP", 0, -40)
win:SetFrameStrata("DIALOG")
win:SetToplevel(true)
win:SetClampedToScreen(true)
win:SetMovable(true)
win:EnableMouse(true)
win:RegisterForDrag("LeftButton")
win:SetScript("OnDragStart", function(self) self:StartMoving() end)
win:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
pcall(win.SetDontSavePosition, win, true)
win:Hide()

if type(win.TitleText) == "table" then
  win.TitleText:SetText("Need")
else
  local title = words(win, "Need", "GameFontNormal")
  title:SetPoint("TOP", win, "TOP", 0, -8)
end
if type(win.CloseButton) ~= "table" then
  local ok, x = pcall(CreateFrame, "Button", nil, win, "UIPanelCloseButton")
  if ok and x then x:SetPoint("TOPRIGHT", win, "TOPRIGHT", -4, -4) end
end
-- Escape closes it, like the game's own windows.
if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "NeedLootPanelOptionsFrame") end

-- A single set of controls moves into the active EllesmereUI page wrapper.
local content = CreateFrame("Frame", nil, win)
local contentWidth = CARD_W * 2 + 12
content:SetPoint("TOPLEFT", win, "TOPLEFT", 18, -34)
local controls = build(content, 0, 0)
local contentHeight = -controls.bottom + 8
content:SetSize(contentWidth, contentHeight)
O.content = content
content:SetScript("OnShow", function(self)
  if self:GetParent() ~= win and self:IsVisible() then O:Preview() end
end)

function O:Mount(parent, y)
  content:SetParent(parent)
  content:ClearAllPoints()
  local width = parent:GetWidth()
  local scale = width and width > 16 and math.min(1, (width - 16) / contentWidth) or 1
  content:SetScale(scale)
  content:SetPoint("TOPLEFT", parent, "TOPLEFT", 8 / scale, y / scale)
  content:Show()
  self:Refresh()
  return -y + contentHeight * scale + 8
end
O.frame = win

function O:Open()
  if N.OpenSuite then N.OpenSuite(); return end
  self:Refresh()
  win:Show()
  self:Preview()
end

function O:Toggle()
  if N.OpenSuite and content:IsVisible() then EllesmereUI:Hide()
  elseif win:IsShown() then win:Hide()
  else self:Open() end
end

function O:IsOpen()
  return content:IsVisible() or win:IsShown() or (self.panel ~= nil and self.panel:IsVisible()) or false
end

-- Options > AddOns > Need --------------------------------------------------------------------

if not (EllesmereUI and EllesmereUI.RegisterPlugin) and Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
  -- Hidden until the game's options show it (a frame with no parent would count as open).
  local panel = CreateFrame("Frame")
  panel:Hide()
  -- The page is taller than the room the game's options give it, so there it scrolls.
  local okScroll, scroll = pcall(CreateFrame, "ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
  if not okScroll or not scroll then
    scroll = CreateFrame("ScrollFrame", nil, panel)
    if scroll.EnableMouseWheel then scroll:EnableMouseWheel(true) end
    scroll:SetScript("OnMouseWheel", function(self, delta)
      local most = math.max(0, (self.inner:GetHeight() or 0) - (self:GetHeight() or 0))
      self:SetVerticalScroll(math.max(0, math.min(most, (self:GetVerticalScroll() or 0) - delta * 40)))
    end)
  end
  scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -2)
  scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -28, 2)
  local inner = CreateFrame("Frame", nil, scroll)
  inner:SetSize(CARD_W * 2 + 12 + 32, 600)
  scroll:SetScrollChild(inner)
  scroll.inner = inner
  local title = words(inner, "Need", "GameFontHighlightHuge")
  title:SetPoint("TOPLEFT", inner, "TOPLEFT", 16, -16)
  local page = build(inner, 16, -56)
  inner:SetHeight(-page.bottom + 16)
  panel.scroll, panel.inner = scroll, inner
  panel.OnRefresh = function() O:Refresh() end
  panel:SetScript("OnShow", function()
    O:Refresh()
    O:Preview()
  end)
  panel.OnDefault = function() O:ResetAll() end
  local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, panel, "Need Loot Panel")
  if ok and category then
    pcall(Settings.RegisterAddOnCategory, category)
    O.category = category
    O.panel = panel
  end
end

-- Saved settings arrive once the addon has loaded.
local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, event, name)
  if event == "PLAYER_ENTERING_WORLD" then
    -- Once the world is up, the popup (if it's due) a few seconds in, so it isn't missed.
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    local after = C_Timer and C_Timer.After
    if after then after(4, function() O:MaybeNotice() end) else O:MaybeNotice() end
    return
  elseif event == "PLAYER_REGEN_ENABLED" then
    -- It waited for the fight to end.
    self:UnregisterEvent("PLAYER_REGEN_ENABLED")
    O:MaybeNotice()
    return
  end
  if name ~= ADDON then return end
  N.UpgradeSavedData()
  if type(NeedLootPanelState) ~= "table" then NeedLootPanelState = {} end
  -- Settings from before 0.5 used the classic card by default; start them on the game's look.
  if NeedLootPanelState.v ~= 2 then
    NeedLootPanelState.look = nil
    NeedLootPanelState.v = 2
  end
  -- Before 0.9.8 one size covered the window and the list; the list keeps it.
  if NeedLootPanelState.listSize == nil and type(NeedLootPanelState.size) == "number" then NeedLootPanelState.listSize = NeedLootPanelState.size end
  N.Panel:Apply()
  O:Refresh()
  self:UnregisterEvent("ADDON_LOADED")
  self:RegisterEvent("PLAYER_ENTERING_WORLD")
end)
O.events = loader
O:Refresh()
