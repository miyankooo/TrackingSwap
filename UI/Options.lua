local _, ns = ...

-- The sizes of Blizzard's settings list (Blizzard_SettingsList.lua, Blizzard_SettingControls.lua).
local ROW_HEIGHT, ROW_SPACING, LABEL_X, INTRO_Y, INTRO_GAP = 26, 9, 37, -64, 16
local CHILD_INDENT, CONTROL_X, DROPDOWN_WIDTH = 15, -40, 220

local INTRO = "Swaps your tracking spells as you move, so the minimap shows herbs and ore in turn, or any tracking "
  .. "you tick. Hover a setting to see how it works."

local page, swapCheckbox
local categoryID

-- The dropdown rows, greyed while the swap is off.
local dependentRows = {}

local function CreateText(parent, fontObject)
  local text = parent:CreateFontString(nil, "ARTWORK")
  text:SetFontObject(fontObject or GameFontHighlight)
  text:SetJustifyH("LEFT")
  return text
end

local function AttachTooltip(frame, fill)
  frame:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    fill(GameTooltip)
    GameTooltip:Show()
  end)
  frame:HookScript("OnLeave", GameTooltip_Hide)
end

-- Blizzard's row highlight while the row or its control is hovered. A checkbox brings its own.
local function HighlightRow(row, hovered)
  hovered:HookScript("OnEnter", function() row.highlight:Show() end)
  hovered:HookScript("OnLeave", function() row.highlight:Hide() end)
end

-- An own canvas, never a settings list, whose dropdowns would taint Blizzard's settings until /reload.
local function CreatePanel(introText, restoreDefaults)
  local panel = CreateFrame("Frame")
  local title = CreateText(panel, GameFontHighlightHuge)
  title:SetPoint("TOPLEFT", 7, -22)
  title:SetText(ns.title)
  local divider = panel:CreateTexture(nil, "ARTWORK")
  divider:SetAtlas("Options_HorizontalDivider", true)
  divider:SetPoint("TOP", 0, -50)
  local defaults = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  defaults:SetSize(96, 22)
  defaults:SetPoint("TOPRIGHT", -36, -16)
  defaults:SetText(SETTINGS_DEFAULTS)
  defaults:SetScript("OnClick", restoreDefaults)
  panel.intro = CreateText(panel)
  panel.intro:SetPoint("TOPLEFT", LABEL_X, INTRO_Y)
  panel.intro:SetPoint("TOPRIGHT", -LABEL_X, INTRO_Y)
  panel.intro:SetSpacing(4)
  panel.intro:SetText(introText)
  return panel
end

local function AddRow(panel, index, label, help, indent)
  local function FillTooltip(tooltip)
    GameTooltip_SetTitle(tooltip, label)
    GameTooltip_AddNormalLine(tooltip, help)
  end
  local y = -INTRO_GAP - (index - 1) * (ROW_HEIGHT + ROW_SPACING)
  local row = CreateFrame("Frame", nil, panel)
  row:SetHeight(ROW_HEIGHT)
  row:SetPoint("TOPLEFT", panel.intro, "BOTTOMLEFT", -LABEL_X, y)
  row:SetPoint("TOPRIGHT", panel.intro, "BOTTOMRIGHT", LABEL_X, y)
  row:EnableMouse(true)
  AttachTooltip(row, FillTooltip)

  -- HoverBackgroundTemplate's own colour and edges (Blizzard_SettingControls.xml:4-10).
  row.highlight = row:CreateTexture(nil, "BACKGROUND")
  row.highlight:SetColorTexture(1, 1, 1, 0.1)
  row.highlight:SetPoint("TOPLEFT", -10, 0)
  row.highlight:SetPoint("BOTTOMRIGHT", -5, 0)
  row.highlight:Hide()
  HighlightRow(row, row)

  row.label = CreateText(row, GameFontNormal)
  row.label:SetPoint("LEFT", LABEL_X + (indent or 0), 0)
  row.label:SetPoint("RIGHT", row, "CENTER", -85, 0)
  row.label:SetText(label)
  return row, FillTooltip
end

function ns.RefreshSettings()
  if not page then return end
  local enabled = ns.db.enabled
  swapCheckbox:SetValue(enabled)
  for _, row in ipairs(dependentRows) do
    row.label:SetTextColor((enabled and NORMAL_FONT_COLOR or GRAY_FONT_COLOR):GetRGB())
    row.dropdown:GenerateMenu()
    row.dropdown:SetEnabled(enabled)
  end
end

local function AddSwapRow(panel)
  local row, FillTooltip = AddRow(panel, 1, "Swap Tracking",
    "Casts the ticked tracking spells in turn while you move. Each swap costs a global cooldown. It waits in combat,"
      .. " in towns and instances, on flights and while you stand still, cast, loot or target an enemy.")
  swapCheckbox = CreateFrame("CheckButton", nil, row, "SettingsCheckboxTemplate")
  swapCheckbox:SetPoint("LEFT", row, "CENTER", CONTROL_X, 0)
  swapCheckbox:Init(ns.db.enabled, function() FillTooltip(SettingsTooltip) end)
  swapCheckbox:RegisterCallback(SettingsCheckboxMixin.Event.OnValueChanged, function(_, checked)
    PlaySound(checked and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
    ns.db.enabled = checked
    ns.ApplySwap()
    ns.RefreshSettings()
  end, row)
  row:SetScript("OnMouseUp", function() swapCheckbox:Click() end)
end

local function AddDropdownRow(panel, index, label, help, setup)
  local row, FillTooltip = AddRow(panel, index, label, help, CHILD_INDENT)
  row.dropdown = CreateFrame("DropdownButton", nil, row, "WowStyle1DropdownTemplate")
  row.dropdown:SetWidth(DROPDOWN_WIDTH)
  row.dropdown:SetPoint("LEFT", row, "CENTER", CONTROL_X, 0)
  AttachTooltip(row.dropdown, FillTooltip)
  HighlightRow(row, row.dropdown)
  row.dropdown:SetupMenu(setup)
  dependentRows[#dependentRows + 1] = row
  return row.dropdown
end

-- The spells this character knows, read on every open.
local function SetupSpells(_, rootDescription)
  local spells = ns.ReadTracking()
  if #spells == 0 then rootDescription:CreateTitle(NONE) end
  for _, info in ipairs(spells) do
    rootDescription:CreateCheckbox(info.name,
      function() return ns.db.ticked[info.key] end,
      function() ns.db.ticked[info.key] = not ns.db.ticked[info.key] or nil end)
  end
end

-- Nil falls back to Blizzard's own list of the ticked names.
local function SpellSelectionText(selections)
  if #selections == 0 then return NONE end
  if #selections == #ns.ReadTracking() then return ALL end
end

local function SetupInterval(_, rootDescription)
  for _, seconds in ipairs({ 2, 4 }) do
    rootDescription:CreateRadio(seconds .. " Seconds",
      function() return ns.db.interval == seconds end,
      function() ns.db.interval = seconds end)
  end
end

local function RestoreDefaults()
  for _, key in ipairs({ "enabled", "ticked", "interval" }) do ns.db[key] = ns.DefaultValue(key) end
  ns.ApplySwap()
  ns.RefreshSettings()
end

-- Hidden at first, so the Settings window's first show of the page fires OnShow on every control.
EventUtil.ContinueOnPlayerLogin(function()
  local panel = CreatePanel(INTRO, RestoreDefaults)
  panel:Hide()
  AddSwapRow(panel)
  AddDropdownRow(panel, 2, "Tracking Spells",
    "The spells the swap casts in turn. Tick two or more, such as Find Herbs and Find Minerals or a hunter's Track"
      .. " Beasts and Track Humanoids.", SetupSpells):SetSelectionText(SpellSelectionText)
  AddDropdownRow(panel, 3, "Swap Every", "How long each tracking stays on.", SetupInterval)

  page = panel
  page.OnRefresh = ns.RefreshSettings
  ns.RefreshSettings()

  local category = Settings.RegisterCanvasLayoutCategory(page, ns.title)
  Settings.RegisterAddOnCategory(category)
  categoryID = category:GetID()
end)

-- The settings window cannot open in combat, so the request waits for combat to end.
local waitingForCombat = false
function ns.OpenSettings()
  if not categoryID or waitingForCombat then return end
  if InCombatLockdown() then
    waitingForCombat = true
    ns.Print("Opens after combat.")
    EventUtil.RegisterOnceFrameEventAndCallback("PLAYER_REGEN_ENABLED", function()
      waitingForCombat = false
      ns.OpenSettings()
    end)
    return
  end
  Settings.OpenToCategory(categoryID)
end

local COMMANDS = {
  [""] = ns.OpenSettings,
  swap = ns.ToggleSwap,
  minimap = function() ns.ToggleMinimap() end,
  intro = function() ns.PrintWelcome() end,
  help = function()
    ns.Print("Type /ts for the settings, /ts swap to turn the swap on or off, /ts minimap to show or hide the minimap "
      .. "button or /ts intro to see the welcome line again.")
  end,
}

SLASH_TRACKINGSWAP1, SLASH_TRACKINGSWAP2 = "/trackingswap", "/ts"
function SlashCmdList.TRACKINGSWAP(input)
  local command = COMMANDS[strlower(strtrim(input))]
  if command then command() else ns.Print("Unknown command. Type /ts help for the list.") end
end
