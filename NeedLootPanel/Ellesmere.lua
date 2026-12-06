local addon, N = ...
local ui = EllesmereUI

local function build(page, parent, y)
    if page == "Settings" then return N.Options:Mount(parent, y) end
    local function show(label, mode)
        local _, height = ui.Widgets:Button(parent, label, y, function()
            ui:Hide()
            N.History:Open(mode)
        end)
        y = y - height
    end
    show("Current dungeon or raid", false)
    show("Last 100 saved rolls", "archive")
    show("Preview the history book", true)
    return -y
end

if ui and ui.RegisterPlugin and ui.RegisterPlugin(addon, {
    label = "Need Loot Panel",
    modules = {{
        key = "Loot", title = "Loot Rolls",
        description = "Group loot, player rolls, and roll history.",
        pages = {"Settings", "History"}, buildPage = build, searchPrebuild = false,
    }},
}) then
    function N.OpenSuite()
        ui.OpenPlugin(addon, "Loot", "Settings")
    end
end

if ui and ui.MakeUnlockElement and ui.RegisterUnlockElements then
    local panel = N.Panel
    local key = addon .. "_LootPopups"
    local module = ui.GetPluginModuleKey and ui.GetPluginModuleKey(addon, "Loot")
    ui:RegisterUnlockElements({
        ui.MakeUnlockElement({
            key = key, label = "Loot Popups", group = "Need Loot Panel", order = 1,
            getFrame = function() return panel.anchor end,
            getSize = function() return panel.anchor:GetSize() end,
            loadPos = function() return panel:LoadUnlockPosition() end,
            savePos = function(_, _, _, x, y) panel:SaveUnlockPosition(x, y) end,
            clearPos = function() panel:ResetSpot() end,
            applyPos = function() panel:Apply() end,
            onLiveMove = ui.RegisterUnlockModeListener and function() panel.unlockMoving = true end,
            -- The game, another addon, or a saved position can own this stack.
            -- Leave that decision to the panel when Unlock Mode closes.
            ownsPosition = true, noInitHook = true, noResize = true,
            elementOptions = module and { module = module, page = "Settings" },
        }),
    }, addon)
    if ui.RegisterUnlockModeListener then
        ui:RegisterUnlockModeListener(key, function(active)
            if not active then
                panel.unlockMoving = nil
                panel:Apply()
            end
        end)
    end
end

SLASH_NEEDLOOTPANEL1 = "/needui"
SlashCmdList.NEEDLOOTPANEL = N.Command
