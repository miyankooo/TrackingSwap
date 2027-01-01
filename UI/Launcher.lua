local _, ns = ...

-- Matches the toc IconTexture.
local ICON = "Interface\\Icons\\inv_10_dungeonjewelry_explorer_trinket_1compass_color1"

local button, ring

local HELP = "Left-click the minimap button or type /ts to turn the swap on or off. Right-click it to pick the "
  .. "tracking spells. Type /ts minimap to hide or show the button."

-- The spells this character knows, each with the game's own spell tooltip, then the interval and when to swap.
local function FillMenu(_, root)
  root:CreateTitle("Swap Between")
  local spells = ns.ReadTracking()
  if #spells == 0 then root:CreateTitle("No tracking spells known", GRAY_FONT_COLOR) end
  for _, info in ipairs(spells) do
    root:CreateCheckbox(info.name,
      function() return ns.db.ticked[info.key] == true end,
      function() ns.db.ticked[info.key] = not ns.db.ticked[info.key] or nil end
    ):SetTooltip(function(tooltip) tooltip:SetSpellByID(info.spellID) end)
  end

  root:CreateDivider()
  root:CreateTitle("Swap Every")
  for _, seconds in ipairs({ 2, 4 }) do
    root:CreateRadio(seconds .. " Seconds",
      function() return ns.db.interval == seconds end,
      function() ns.db.interval = seconds end
    ):SetTooltip(function(tooltip) GameTooltip_AddNormalLine(tooltip, "Each swap costs a global cooldown.") end)
  end

  root:CreateDivider()
  root:CreateTitle("Swap When")
  root:CreateRadio("Moving",
    function() return ns.db.movingOnly end,
    function() ns.db.movingOnly = true end)
  root:CreateRadio("Always",
    function() return not ns.db.movingOnly end,
    function() ns.db.movingOnly = false end
  ):SetTooltip(function(tooltip)
    GameTooltip_AddNormalLine(tooltip, "Also swaps while you stand still, which can interrupt eating and drinking.")
  end)
  root:CreateCheckbox("Also in Rested Areas",
    function() return ns.db.restedAreas end,
    function() ns.db.restedAreas = not ns.db.restedAreas end
  ):SetTooltip(function(tooltip) GameTooltip_AddNormalLine(tooltip, "Also swaps in cities and inns.") end)
end

-- The addon menu closes every open menu after its click, so this one opens a frame later.
local function OnClick(_, button)
  if button == "RightButton" then
    RunNextFrame(function() MenuUtil.CreateContextMenu(nil, FillMenu) end)
  else
    ns.ToggleSwap()
  end
end

local function FillTooltip(tooltip)
  GameTooltip_SetTitle(tooltip, ns.title)
  GameTooltip_AddHighlightLine(tooltip, ns.StatusText())
  GameTooltip_AddInstructionLine(tooltip, "Left-click to turn the swap on or off.")
  GameTooltip_AddInstructionLine(tooltip, "Right-click to pick the tracking spells.")
end

-- The ring shows that the swap is on. An open tooltip is filled again, so its status follows the click.
function ns.RefreshButton()
  ring:SetShown(ns.db.enabled)
  if button:IsMouseMotionFocus() then button:GetScript("OnEnter")(button) end
end

-- One launcher draws the minimap button and the addon menu entry. Its icon is the active tracking.
ns.OnSettingsLoaded(function()
  local LDBIcon = LibStub("LibDBIcon-1.0")
  local launcher = LibStub("LibDataBroker-1.1"):NewDataObject(ns.title, {
    type = "launcher",
    text = ns.title,
    icon = ICON,
    OnClick = OnClick,
    OnTooltipShow = FillTooltip,
  })
  LDBIcon:Register(ns.title, launcher, ns.db.minimap)
  LDBIcon:AddButtonToCompartment(ns.title)

  button = LDBIcon:GetMinimapButton(ns.title)
  ring = button:CreateTexture(nil, "OVERLAY")
  ring:SetAtlas("GarrLanding-CircleGlow")
  ring:SetBlendMode("ADD")
  ring:SetSize(36, 36)
  ring:SetPoint("CENTER")
  ns.RefreshButton()

  local events = CreateFrame("Frame")
  events:RegisterEvent("PLAYER_ENTERING_WORLD")
  events:RegisterEvent("MINIMAP_UPDATE_TRACKING")
  events:RegisterEvent("SPELLS_CHANGED")
  events:SetScript("OnEvent", function()
    local _, active = ns.ReadTracking()
    launcher.icon = active and active.texture or ICON
  end)
end)

local function ToggleMinimapButton()
  local LDBIcon, minimap = LibStub("LibDBIcon-1.0"), ns.db.minimap
  minimap.hide = not minimap.hide
  if minimap.hide then
    LDBIcon:Hide(ns.title)
    ns.Print("Minimap button hidden. Type /ts minimap to show it again.")
  else
    LDBIcon:Show(ns.title)
  end
end

SLASH_TRACKINGSWAP1, SLASH_TRACKINGSWAP2 = "/trackingswap", "/ts"
function SlashCmdList.TRACKINGSWAP(input)
  local command = strlower(strtrim(input))
  if command == "" then
    ns.ToggleSwap()
  elseif command == "minimap" then
    ToggleMinimapButton()
  else
    ns.Print(HELP)
  end
end

EventUtil.ContinueOnPlayerLogin(function()
  if ns.firstRun then ns.Print(HELP) end
end)
