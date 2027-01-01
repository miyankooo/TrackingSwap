local _, ns = ...

-- Minimap blips are drawn by the engine and are not Lua objects, so the only documented way to read one
-- is to run the engine's own hit test at a point and then ask for the tooltip it produced.
-- UpdateMouseoverAtPoint is documented as two bare numbers with no stated coordinate space, so which of
-- these readings is correct is a runtime question rather than something the sources can answer.

-- Try each coordinate space with y up and y down so calibration discovers what the engine expects.
ns.spaces = {
  { key = "center", label = "centre-relative pixels" },
  { key = "centerDown", base = "center", down = true, label = "centre-relative pixels, y down" },
  { key = "corner", label = "frame-local pixels" },
  { key = "cornerDown", base = "corner", down = true, label = "frame-local pixels, y down" },
  { key = "normalized", label = "normalised -1 to 1" },
  { key = "normalizedDown", base = "normalized", down = true, label = "normalised -1 to 1, y down" },
  { key = "unit", label = "normalised 0 to 1" },
  { key = "unitDown", base = "unit", down = true, label = "normalised 0 to 1, y down" },
  { key = "ui", label = "UI coordinates" },
  { key = "uiDown", base = "ui", down = true, label = "UI coordinates, y down" },
  { key = "screen", label = "screen pixels" },
  { key = "screenDown", base = "screen", down = true, label = "screen pixels, y down" },
  { key = "physical", label = "physical screen pixels" },
  { key = "physicalDown", base = "physical", down = true, label = "physical screen pixels, y down" },
  { key = "viewport", label = "normalised viewport 0 to 1" },
  { key = "viewportDown", base = "viewport", down = true, label = "normalised viewport 0 to 1, y down" },
}

local spaceByKey = {}
for _, space in ipairs(ns.spaces) do spaceByKey[space.key] = space end

ns.NO_MATCH = "No known way to read this minimap matched the blip under your cursor. Hover another blip near the edge."

local failedSpaces = {}

local function ToSpace(dx, dy, key)
  local space = spaceByKey[key]
  local base = space.base or key
  local halfWidth, halfHeight = Minimap:GetWidth() / 2, Minimap:GetHeight() / 2

  -- Keep bottom plus top edge as ySum so ySum - y mirrors y to count downward.
  local x, y, ySum
  if base == "corner" then
    x, y, ySum = halfWidth + dx, halfHeight + dy, halfHeight * 2
  elseif base == "normalized" then
    x, y, ySum = dx / halfWidth, dy / halfHeight, 0
  elseif base == "unit" then
    x, y, ySum = (dx / halfWidth + 1) / 2, (dy / halfHeight + 1) / 2, 1
  elseif base == "ui" then
    local centerX, centerY = Minimap:GetCenter()
    if not centerX then return nil end

    local ratio = Minimap:GetEffectiveScale() / UIParent:GetEffectiveScale()
    x, y, ySum = (centerX + dx) * ratio, (centerY + dy) * ratio, UIParent:GetHeight()
  elseif base == "screen" then
    local centerX, centerY = Minimap:GetCenter()
    if not centerX then return nil end

    local scale = Minimap:GetEffectiveScale()
    x, y, ySum = (centerX + dx) * scale, (centerY + dy) * scale, GetScreenHeight() * UIParent:GetEffectiveScale()
  elseif base == "physical" then
    local centerX, centerY = Minimap:GetCenter()
    if not centerX then return nil end

    local physW, physH = GetPhysicalScreenSize()
    local screenScale = UIParent:GetEffectiveScale()
    local scale = Minimap:GetEffectiveScale()
    local rx = physW / (GetScreenWidth() * screenScale)
    local ry = physH / (GetScreenHeight() * screenScale)
    x, y, ySum = (centerX + dx) * scale * rx, (centerY + dy) * scale * ry, physH
  elseif base == "viewport" then
    local centerX, centerY = Minimap:GetCenter()
    if not centerX then return nil end

    local scale = Minimap:GetEffectiveScale()
    local screenScale = UIParent:GetEffectiveScale()
    x = (centerX + dx) * scale / (GetScreenWidth() * screenScale)
    y = (centerY + dy) * scale / (GetScreenHeight() * screenScale)
    ySum = 1
  else
    x, y, ySum = dx, dy, 0
  end

  if space.down then y = ySum - y end
  return x, y
end

-- A space whose arguments the engine rejects is dropped for the session, so a wrong guess costs one
-- error instead of one per probe. Losing the calibrated space stops the minimap source, so that one says so.
function ns.ProbeAt(dx, dy, space)
  if failedSpaces[space] then return nil end

  local x, y = ToSpace(dx, dy, space)
  if not x then return nil end

  local mode = ns.db.probeMode or "sync"
  local useSoft = mode ~= "noSoft"
  if useSoft then Minimap:SetUsingSoftCursor(true) end
  local ok = pcall(Minimap.UpdateMouseoverAtPoint, Minimap, x, y)
  if ok and mode == "blips" then Minimap:UpdateBlips() end
  local data = ok and C_TooltipInfo.GetMinimapMouseover()
  if useSoft then Minimap:SetUsingSoftCursor(false) end

  if not ok then
    failedSpaces[space] = true
    if space == ns.db.space then
      ns.readFailed = true
      ns.Print("The minimap stopped answering, so minimap alerts are off. Type /reload to start them again.")
    end
    return nil
  end

  if ns.HasBlip(data) then return data end
end

function ns.Probe(dx, dy)
  if not ns.db.space then return nil end
  return ns.ProbeAt(dx, dy, ns.db.space)
end

-- We count any first tooltip line as a blip because Forever 1.60.1 hands the blip name to addons as a secret.
function ns.HasBlip(data)
  local line = data and data.lines and data.lines[1]
  return line ~= nil and type(line.leftText) ~= "nil"
end

-- A secret name can be neither compared nor used as a key, so it reads as no blip at all.
function ns.BlipName(data)
  local name = data and data.lines and data.lines[1] and data.lines[1].leftText
  if name and ns.CanAccess(name) then return name end
end

function ns.CursorOffset()
  local centerX, centerY = Minimap:GetCenter()
  if not centerX then return nil end

  local x, y = GetCursorPosition()
  local scale = Minimap:GetEffectiveScale()
  return x / scale - centerX, y / scale - centerY
end

-- We list a table's fields with secrets marked because a secret can be neither saved nor joined to text.
local function FieldList(fields)
  local names = {}
  for key, value in pairs(fields) do
    names[#names + 1] = tostring(key) .. (ns.CanAccess(value) and "" or " (secret)")
  end
  table.sort(names)
  return table.concat(names, ", ")
end

local function DescribeHover(data)
  local gtLines = GameTooltip:IsShown() and GameTooltip:NumLines() or 0
  if not data then return "no tooltip (GameTooltip lines " .. gtLines .. ")" end

  local line = data.lines and data.lines[1]
  return "tooltip fields " .. FieldList(data) .. ", first line fields " .. (line and FieldList(line) or "none")
    .. " (GameTooltip lines " .. gtLines .. ")"
end

-- Probing moves the engine's minimap mouseover, so it has to be put back where the player's cursor
-- actually is or their own tooltip goes stale.
function ns.RestoreCursorMouseover()
  if not ns.db.space then return end

  local dx, dy = ns.CursorOffset()
  if dx then ns.ProbeAt(dx, dy, ns.db.space) end
end

local pendingCalibrate
local calFrame = CreateFrame("Frame")
calFrame:Hide()

local function AbortCalibration(reason)
  calFrame:SetScript("OnUpdate", nil)
  calFrame:Hide()
  Minimap:SetUsingSoftCursor(false)
  if pendingCalibrate and reason then
    pendingCalibrate.log[#pendingCalibrate.log + 1] = "aborted: " .. reason
    ns.db.calibrateLog = table.concat(pendingCalibrate.log, " | ")
    ns.Print(reason)
  end
  pendingCalibrate = nil
end

local function FinishCalibration(state, match, mode)
  Minimap:SetUsingSoftCursor(false)
  ns.db.calibrateLog = table.concat(state.log, " | ")
  pendingCalibrate = nil
  if match then
    ns.db.space = match
    ns.db.probeMode = mode
    ns.readFailed = false
    ns.Print("Ready. Minimap alerts are on (" .. match .. ", " .. mode .. ").")
  else
    ns.Print("Off-minimap probe found no match. Type /reload so we can check calibrateLog.")
  end
end

-- Step one coordinate space per frame while the cursor is off the minimap so both sync and next-frame updates are tested.
local function RunOffMinimapSweep(state)
  local passes = { { name = "soft", soft = true }, { name = "noSoft", soft = false } }
  local passIndex, spaceIndex = 1, 0

  local function NextStep()
    if pendingCalibrate ~= state then return end
    if Minimap:IsMouseOver() or ns.IsMoving() then
      return AbortCalibration("Moved or returned to minimap during calibration. Hover a blip again.")
    end

    spaceIndex = spaceIndex + 1
    local pass = passes[passIndex]
    if spaceIndex > #ns.spaces then
      passIndex, spaceIndex = passIndex + 1, 0
      if passIndex > #passes then return FinishCalibration(state, nil, nil) end
      Minimap:SetUsingSoftCursor(passes[passIndex].soft)
      state.log[#state.log + 1] = "pass=" .. passes[passIndex].name
      C_Timer.After(0, NextStep)
      return
    end

    local space = ns.spaces[spaceIndex]
    local x, y = ToSpace(state.dx, state.dy, space.key)
    if not x then return C_Timer.After(0, NextStep) end

    local ok = pcall(Minimap.UpdateMouseoverAtPoint, Minimap, x, y)
    if not ok then
      failedSpaces[space.key] = true
      state.log[#state.log + 1] = space.key .. ":err"
      return C_Timer.After(0, NextStep)
    end

    local sHit = ns.HasBlip(C_TooltipInfo.GetMinimapMouseover())
    Minimap:UpdateBlips()
    local bHit = ns.HasBlip(C_TooltipInfo.GetMinimapMouseover())

    C_Timer.After(0, function()
      if pendingCalibrate ~= state then return end
      if Minimap:IsMouseOver() or ns.IsMoving() then
        return AbortCalibration("Moved or returned to minimap during calibration. Hover a blip again.")
      end

      local nHit = ns.HasBlip(C_TooltipInfo.GetMinimapMouseover())
      local code = (sHit and "s" or "-") .. (bHit and "b" or "-") .. (nHit and "n" or "-")
      state.log[#state.log + 1] = space.key .. ":" .. code

      if not (sHit or bHit or nHit) then return NextStep() end

      -- Confirm the mirrored point misses so we never accept a stale tooltip that ignored UpdateMouseoverAtPoint.
      local mx, my = ToSpace(-state.dx, -state.dy, space.key)
      local mok = mx and pcall(Minimap.UpdateMouseoverAtPoint, Minimap, mx, my)
      local ms = mok and ns.HasBlip(C_TooltipInfo.GetMinimapMouseover())
      if mok then Minimap:UpdateBlips() end
      local mb = mok and ns.HasBlip(C_TooltipInfo.GetMinimapMouseover())

      C_Timer.After(0, function()
        if pendingCalibrate ~= state then return end
        local mn = mok and ns.HasBlip(C_TooltipInfo.GetMinimapMouseover())
        state.log[#state.log + 1] = "mir:" .. (ms and "s" or "-") .. (mb and "b" or "-") .. (mn and "n" or "-")

        if sHit and not ms then
          return FinishCalibration(state, space.key, pass.soft and "sync" or "noSoft")
        elseif bHit and not mb then
          return FinishCalibration(state, space.key, pass.soft and "blips" or "noSoft")
        elseif nHit and not mn then
          return FinishCalibration(state, space.key, pass.soft and "next" or "noSoftNext")
        end
        NextStep()
      end)
    end)
  end

  local baseline = ns.HasBlip(C_TooltipInfo.GetMinimapMouseover())
  state.log[#state.log + 1] = "offBaseline=" .. (baseline and "blip" or "-")
  Minimap:SetUsingSoftCursor(true)
  state.log[#state.log + 1] = "pass=soft"
  C_Timer.After(0, NextStep)
end

-- Ground truth is a real blip hovered on the minimap; we lock its offset and probe once the cursor leaves the minimap.
function ns.CalibrateFromCursor(manual)
  if pendingCalibrate then return false, "pending" end
  if not Minimap:IsMouseOver() then return false, "Hover a tracked blip on the minimap first." end

  local data = C_TooltipInfo.GetMinimapMouseover()
  local hasBlip = ns.HasBlip(data)
  local log = { "hover found " .. DescribeHover(data) }

  -- Never overwrite a real blip log with an idle empty-minimap hover, since GetMinimapMouseover returns an empty table.
  if hasBlip or manual or not ns.db.calibrateLog then ns.db.calibrateLog = log[1] end
  if not hasBlip then return false, "No blip is under the cursor. Hover a tracked blip on the minimap." end

  local dx, dy = ns.CursorOffset()
  if not dx then return false, "The minimap is not placed yet. Try again in a moment." end

  local radius = Minimap:GetWidth() / 2
  local physW, physH = GetPhysicalScreenSize()
  log[#log + 1] = ("at (%.0f, %.0f) r=%.0f scr=%.0fx%.0f phys=%.0fx%.0f uis=%.3f mms=%.3f"):format(
    dx, dy, radius, GetScreenWidth(), GetScreenHeight(), physW, physH,
    UIParent:GetEffectiveScale(), Minimap:GetEffectiveScale())
  if math.sqrt(dx * dx + dy * dy) < radius * 0.4 then
    log[#log + 1] = "too near the centre"
    ns.db.calibrateLog = table.concat(log, " | ")
    return false, "Hover a blip nearer the minimap edge."
  end

  local state = { dx = dx, dy = dy, log = log }
  pendingCalibrate = state
  ns.db.calibrateLog = table.concat(log, " | ")
  ns.Print("Blip locked. Stand still and move your cursor off the minimap.")

  calFrame:Show()
  calFrame:SetScript("OnUpdate", function()
    if pendingCalibrate ~= state then
      calFrame:SetScript("OnUpdate", nil)
      calFrame:Hide()
      return
    end
    if ns.IsMoving() then
      return AbortCalibration("Moved before cursor left the minimap. Hover a blip again.")
    end
    if not Minimap:IsMouseOver() then
      calFrame:SetScript("OnUpdate", nil)
      calFrame:Hide()
      -- Wait one frame after leaving the minimap so the engine clears the hardware cursor mouseover first.
      C_Timer.After(0, function()
        if pendingCalibrate == state then RunOffMinimapSweep(state) end
      end)
    end
  end)

  return false, "pending"
end

-- The next idle hover over a blip calibrates again, so forgetting is all a recalibration needs.
function ns.Recalibrate()
  AbortCalibration()
  ns.db.space = false
  ns.db.probeMode = nil
  ns.Print("Calibration cleared. Hover a tracked blip near the minimap edge to calibrate again.")
end

function ns.SpaceLabel()
  local space = spaceByKey[ns.db.space]
  return space and space.label
end
