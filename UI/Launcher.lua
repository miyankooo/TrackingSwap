local _, ns = ...

-- Matches the toc IconTexture.
local ICON = "Interface\\Icons\\inv_10_dungeonjewelry_explorer_trinket_1compass_color1"

local setMinimapShown

local function FillTooltip(tooltip)
  GameTooltip_AddHighlightLine(tooltip, ns.StatusText())
  GameTooltip_AddInstructionLine(tooltip, "Left-click to open the settings.")
  GameTooltip_AddInstructionLine(tooltip, "Right-click to turn the swap on or off.")
end

local function OnClick(button)
  if button == "RightButton" then ns.ToggleSwap() else ns.OpenSettings() end
end

-- One launcher for the minimap button and the addon menu entry, so both share click and tooltip.
local function CreateLauncher(icon, db, onClick, fillTooltip)
  local LDBIcon = LibStub("LibDBIcon-1.0")
  local object = LibStub("LibDataBroker-1.1"):NewDataObject(ns.title, {
    type = "launcher",
    text = ns.title,
    icon = icon,
    OnClick = function(_, button) onClick(button) end,
    OnTooltipShow = function(tooltip)
      GameTooltip_SetTitle(tooltip, ns.title)
      fillTooltip(tooltip)
    end,
  })
  LDBIcon:Register(ns.title, object, db)
  LDBIcon:AddButtonToCompartment(ns.title)

  -- Hides only the minimap button. The addon menu entry stays.
  return function(shown)
    db.hide = not shown
    if shown then LDBIcon:Show(ns.title) else LDBIcon:Hide(ns.title) end
  end, object
end

-- The icon is the active tracking, so it alternates while the swap runs.
ns.OnSettingsLoaded(function()
  local launcher
  setMinimapShown, launcher = CreateLauncher(ICON, ns.db.minimap, OnClick, FillTooltip)

  local events = CreateFrame("Frame")
  events:RegisterEvent("PLAYER_ENTERING_WORLD")
  events:RegisterEvent("MINIMAP_UPDATE_TRACKING")
  events:RegisterEvent("SPELLS_CHANGED")
  events:SetScript("OnEvent", function()
    local _, active = ns.ReadTracking()
    launcher.icon = active and active.texture or ICON
  end)
end)

function ns.ToggleMinimap()
  local show = ns.db.minimap.hide
  setMinimapShown(show)
  if not show then ns.Print("Minimap button hidden. Type /ts minimap to show it again.") end
end
