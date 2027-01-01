local addonName, ns = ...

ns.title = C_AddOns.GetAddOnMetadata(addonName, "Title")

-- Off by default, since each swap casts a spell and costs a global cooldown.
local DEFAULTS = {
  enabled = false,
  interval = 4,
  movingOnly = true,
  restedAreas = false,
  ticked = { herb = true, ore = true },
  minimap = { hide = false },
}

local loadedCallbacks = {}

-- Runs callbacks in the order the files registered, once the saved settings are there.
function ns.OnSettingsLoaded(callback)
  loadedCallbacks[#loadedCallbacks + 1] = callback
end

function ns.Print(message)
  print(NORMAL_FONT_COLOR:WrapTextInColorCode("[" .. ns.title .. "]") .. ": " .. message)
end

-- False for a secret value, which breaks comparisons. The pcall is there because secrets can raise.
function ns.CanAccess(value)
  if type(value) == "nil" then return true end
  local ok, accessible = pcall(canaccessvalue, value)
  return ok and accessible == true
end

EventUtil.ContinueOnAddOnLoaded(addonName, function()
  ns.firstRun = TrackingSwapDB == nil
  TrackingSwapDB = TrackingSwapDB or {}
  ns.db = TrackingSwapDB
  for key, default in pairs(DEFAULTS) do
    if ns.db[key] == nil then ns.db[key] = default end
  end
  for _, callback in ipairs(loadedCallbacks) do callback() end
end)
