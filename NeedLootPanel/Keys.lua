-- Hotkeys: Need's actions as key bindings. They're in the game's own Key Bindings (Options >
-- Keybindings > AddOns, from Bindings.xml), and the Need page's Hotkeys section sets the same
-- ones: click a box, press a key. No keys are set to start.
local _, N = ...
local L = N.L -- the player's language (Locale.lua)
local Keys = {}
N.Keys = Keys
local call = N.call

-- The names the game's Key Bindings list shows (the game reads them from these globals).
BINDING_HEADER_NEEDLOOTPANEL = "Need Loot Panel"
BINDING_NAME_NEEDLOOTPANEL_HISTORY = "Need: " .. L["roll history"]
BINDING_NAME_NEEDLOOTPANEL_LAST = "Need: " .. L["show / hide last rolls"]
BINDING_NAME_NEEDLOOTPANEL_FULL = "Need: " .. L["full lists on / off"]
BINDING_NAME_NEEDLOOTPANEL_OPTIONS = "Need: " .. L["settings"]

-- Each action, in the order the Need page lists them, with the words it uses there (in English;
-- the page shows them in the player's language).
Keys.LIST = {
  { action = "NEEDLOOTPANEL_HISTORY", what = "history", text = "Roll history" },
  { action = "NEEDLOOTPANEL_LAST", what = "last", text = "Show / hide last rolls" },
  { action = "NEEDLOOTPANEL_FULL", what = "full", text = "Full lists on / off" },
  { action = "NEEDLOOTPANEL_OPTIONS", what = "options", text = "Need settings" },
}

local function say(text) print("|cffffd100Need:|r " .. text) end

-- What a hotkey does (Bindings.xml calls this).
function N.Hotkey(what)
  if what == "history" then
    if N.History then N.History:Toggle(false) end
  elseif what == "last" then
    -- Closes the lists if any are up, or brings the last rolls back.
    if N.Panel and N.Panel:Showing() then
      N:Dismiss()
    elseif N.Options then
      N.Options:ShowLast()
    else
      N:Reopen()
    end
  elseif what == "full" then
    local always = N.Get("details") ~= "always"
    N.Set("details", always and "always" or "hover")
    say(always and L["full lists always show."] or L["full lists show when pointed at."])
  elseif what == "options" then
    if N.Options then N.Options:Toggle() end
  end
end

-- The key on an action ("CTRL-H"), or nil.
function Keys.KeyOf(action)
  local key = call(GetBindingKey, action)
  return type(key) == "string" and key ~= "" and key or nil
end

-- A key the way the game writes it ("Ctrl-H").
function Keys.Text(key)
  if not key then return nil end
  local text = call(GetBindingText, key)
  return type(text) == "string" and text ~= "" and text or key
end

-- Keys that are only Shift, Ctrl or Alt on their own: wait for the real key.
local META = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true, LMETA = true, RMETA = true, UNKNOWN = true }
function Keys.Ignored(key)
  if META[key] then return true end
  if type(IsKeyPressIgnoredForBinding) == "function" then
    local ok, skip = pcall(IsKeyPressIgnoredForBinding, key)
    return ok and skip == true
  end
  return false
end

-- The key with Alt, Ctrl and Shift in front, the way the game's own Key Bindings write it.
function Keys.Chord(key)
  if type(CreateKeyChordStringUsingMetaKeyState) == "function" then
    local ok, chord = pcall(CreateKeyChordStringUsingMetaKeyState, key)
    if ok and type(chord) == "string" and chord ~= "" then return chord end
  end
  local out = ""
  if call(IsAltKeyDown) then out = out .. "ALT-" end
  if call(IsControlKeyDown) then out = out .. "CTRL-" end
  if call(IsShiftKeyDown) then out = out .. "SHIFT-" end
  return out .. key
end

local function save()
  if type(SaveBindings) == "function" and type(GetCurrentBindingSet) == "function" then
    pcall(function() SaveBindings(GetCurrentBindingSet()) end)
  end
end

-- The game doesn't let key bindings change during combat.
function Keys.Blocked()
  if call(InCombatLockdown) then
    say(L["hotkeys can't be changed during combat."])
    return true
  end
  return false
end

-- Puts a key on an action, in place of the key it had. If the key did something else, says
-- what. True if it worked.
function Keys.Set(action, key)
  if type(key) ~= "string" or key == "" or type(SetBinding) ~= "function" or Keys.Blocked() then return false end
  local old = Keys.KeyOf(action)
  if old == key then return true end
  local was = call(GetBindingAction, key)
  if old then pcall(SetBinding, old) end
  local ok, done = pcall(SetBinding, key, action)
  if not (ok and done) then
    if old then pcall(SetBinding, old, action) end
    say(L["couldn't use %s for that."]:format(Keys.Text(key)))
    return false
  end
  save()
  if type(was) == "string" and was ~= "" and was ~= action then
    local name = call(GetBindingName, was)
    say(L["%s was %s; now it's Need's."]:format(Keys.Text(key), (type(name) == "string" and name ~= "") and name or was))
  end
  return true
end

-- Takes every key off an action.
function Keys.Clear(action)
  if type(SetBinding) ~= "function" or Keys.Blocked() then return false end
  local any = false
  for _ = 1, 4 do
    local key = Keys.KeyOf(action)
    if not key then break end
    pcall(SetBinding, key)
    any = true
  end
  if any then save() end
  return true
end

-- Keys changed in the game's own Key Bindings show on the Need page too.
local events = CreateFrame("Frame")
pcall(events.RegisterEvent, events, "UPDATE_BINDINGS")
events:SetScript("OnEvent", function()
  if N.Options then N.Options:Refresh() end
end)
Keys.events = events

-- Bindings.xml runs outside this addon's private namespace.
NeedLootPanelHotkey = N.Hotkey
