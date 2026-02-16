-- QuickAccess Addon
local addonName, addonTable = ...
-- local _, ns = ...
-- local LibEditMode = ns.LibEditMode

-- Per-layout settings
QuickAccessDB = QuickAccessDB or {}
QuickAccessDB.layoutConfiguration = QuickAccessDB.layoutConfiguration or {}

-- Global defaults (used whenever a per-layout value is missing)
DEFAULT_CONFIGURATION = DEFAULT_CONFIGURATION or {
  position = {
    point = "LEFT",
    x = 0,
    y = 30,
  },
  showBar = true,
  buttonScale = 1.0,
  buttonSpacing = 0,
  vertical = true,
  showCooldownManager = true,
  showMacros = true,
  showClickCasting = true,
}

local editModeActive = false
local currentLayoutName = "default"

local function CopyPosition(position)
  return {
    point = position.point,
    x = position.x,
    y = position.y,
  }
end

local function GetLayoutConfiguration(layoutName)
  layoutName = layoutName or "default"
  QuickAccessDB.layoutConfiguration[layoutName] = QuickAccessDB.layoutConfiguration[layoutName] or {}
  local config = QuickAccessDB.layoutConfiguration[layoutName]

  -- Migrate old saved keys (point/x/y) into config.position
  if config.position == nil and (config.point ~= nil or config.x ~= nil or config.y ~= nil) then
    config.position = {
      point = config.point or DEFAULT_CONFIGURATION.position.point,
      x = config.x ~= nil and config.x or DEFAULT_CONFIGURATION.position.x,
      y = config.y ~= nil and config.y or DEFAULT_CONFIGURATION.position.y,
    }
    config.point = nil
    config.x = nil
    config.y = nil
  end

  -- Ensure position exists without sharing the default table reference
  if config.position == nil then
    config.position = CopyPosition(DEFAULT_CONFIGURATION.position)
  else
    if config.position.point == nil then config.position.point = DEFAULT_CONFIGURATION.position.point end
    if config.position.x == nil then config.position.x = DEFAULT_CONFIGURATION.position.x end
    if config.position.y == nil then config.position.y = DEFAULT_CONFIGURATION.position.y end
  end

  for key, value in pairs(DEFAULT_CONFIGURATION) do
    if key ~= "position" and config[key] == nil then
      config[key] = value
    end
  end
  return config, layoutName
end

-- Action bar frame
-- NOTE: Frame names cannot contain spaces; using a safe global name.
local actionBar = CreateFrame("Frame", "QuickAccessBar", UIParent)

-- Button constants and configs
local BUTTON_SIZE = 45
local quickButtons = {}
local buttonConfigs = {
  {
    id = "cooldown",
    name = "QuickAccessCooldownBtn",
    label = "CM",
    tooltip = "Cooldown Manager",
    icon = "Interface\\Icons\\INV_Misc_PocketWatch_01",
    onClick = function() ToggleFrame(CooldownViewerSettings) end,
  },
  {
    id = "macros",
    name = "QuickAccessMacrosBtn",
    label = "M",
    tooltip = "Macros",
    icon = "Interface\\Icons\\INV_Misc_Book_01",
    onClick = function()
      local macroFrame = _G.MacroToolkitFrame or _G.MacroFrame
      if macroFrame then ToggleFrame(macroFrame) else print("|cFFFF6B6BQuickAccess:|r Macro frame not found.") end
    end,
  },
  {
    id = "clickcast",
    name = "QuickAccessClickCastBtn",
    label = "CC",
    tooltip = "Click Casting",
    icon = "Interface\\Icons\\INV_Misc_Key_01",
    onClick = function() ToggleClickBindingFrame() end,
  },
}

-- Button factory
local function CreateActionButton(parent, name, label, tooltipText, anchorPoint, relativePoint, offsetX, offsetY, iconTexture, onClickFunc)
  local button = CreateFrame("Button", name, parent, "SecureActionButtonTemplate,ActionButtonTemplate")
  button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
  button:SetPoint(anchorPoint, parent, relativePoint, offsetX, offsetY)
  local labelFS = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  labelFS:SetPoint("CENTER", button, "CENTER", 0, 0)
  labelFS:SetText(label)
  labelFS:SetFont(STANDARD_TEXT_FONT, 20, "OUTLINE")
  labelFS:SetShadowOffset(1, -1)
  labelFS:SetShadowColor(0, 0, 0, 1)
  labelFS:SetTextColor(1, 1, 1, 1)
  local icon = button:CreateTexture(name.."Icon", "ARTWORK")
  icon:SetPoint("TOPLEFT", button, "TOPLEFT", 4, -4)
  icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -4, 4)
  icon:SetTexture(iconTexture or "Interface\\Icons\\INV_Misc_QuestionMark")
  icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  button:SetNormalTexture("Interface\\Buttons\\UI-ActionButton-Generic")
  button:SetScript("OnClick", onClickFunc)
  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(tooltipText or label, 1, 1, 1)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function(self) GameTooltip:Hide() end)
  return button
end

-- Bar size calculation
local function UpdateBarSize(layoutName)
  local layoutSettings = GetLayoutConfiguration(layoutName)
  local n = #quickButtons
  if n == 0 then n = 3 end
  local spacing = layoutSettings.buttonSpacing
  local scale = layoutSettings.buttonScale
  local width
  local height
  if layoutSettings.vertical then
    width = BUTTON_SIZE
    height = n * BUTTON_SIZE + (n - 1) * spacing
  else
    width = n * BUTTON_SIZE + (n - 1) * spacing
    height = BUTTON_SIZE
  end
  actionBar:SetSize(width * scale, height * scale)
end

local function ApplyBarVisibility(layoutName, layoutSettings)
  local settings = layoutSettings or GetLayoutConfiguration(layoutName)
  local shouldShow = settings.showBar ~= false
  local showNow = shouldShow or editModeActive
  if showNow then
    actionBar:Show()
  else
    actionBar:Hide()
  end
  return showNow
end

-- Rebuild action bar buttons
local function RebuildButtons(layoutName)
  for _, btn_data in ipairs(quickButtons) do
    btn_data.button:Hide()
    btn_data.button:SetParent(nil)
  end
  wipe(quickButtons)
  local layoutSettings
  layoutSettings, layoutName = GetLayoutConfiguration(layoutName)
  currentLayoutName = layoutName or currentLayoutName
  -- Restore saved/default position for this layout
  actionBar:ClearAllPoints()
  actionBar:SetPoint(layoutSettings.position.point, UIParent, layoutSettings.position.point, layoutSettings.position.x, layoutSettings.position.y)

  -- Show/hide entire bar (keep it visible in Edit Mode so it can be re-enabled)
  ApplyBarVisibility(layoutName, layoutSettings)

  local spacing = layoutSettings.buttonSpacing
  local scale = layoutSettings.buttonScale
  local vertical = layoutSettings.vertical == true
  local showCooldownManager = layoutSettings.showCooldownManager ~= false
  local showMacros = layoutSettings.showMacros ~= false
  local showClickCasting = layoutSettings.showClickCasting ~= false
  for _, config in ipairs(buttonConfigs) do
    local show = false
    if config.id == 'cooldown' then show = showCooldownManager
    elseif config.id == 'macros' then show = showMacros
    elseif config.id == 'clickcast' then show = showClickCasting
    end
    if show then
      local idx = #quickButtons
      local offset = idx * (BUTTON_SIZE + spacing)
      local anchorPoint, relativePoint, x, y
      if vertical then
        anchorPoint, relativePoint, x, y = "TOPLEFT", "TOPLEFT", 0, -offset
      else
        anchorPoint, relativePoint, x, y = "LEFT", "LEFT", offset, 0
      end
      local btn = CreateActionButton(actionBar, config.name, config.label, config.tooltip, anchorPoint, relativePoint, x, y, config.icon, config.onClick)
      btn:SetScale(scale)
      quickButtons[#quickButtons+1] = { button = btn, offset = offset, id = config.id }
    end
  end
  UpdateBarSize(layoutName)

  -- Re-apply visibility after size/children updates
  ApplyBarVisibility(layoutName, layoutSettings)
end

local EditMode = LibStub("LibEQOLEditMode-1.0")

local function SaveCurrentPosition(layoutName)
  local layoutConfiguration = GetLayoutConfiguration(layoutName)
  local point, _, _, x, y = actionBar:GetPoint(1)
  if point then
    layoutConfiguration.position.point = point
    layoutConfiguration.position.x = x
    layoutConfiguration.position.y = y
  end
end

local seenLayoutInSession = {}

-- 1) Make your frame moveable via Edit Mode
EditMode:AddFrame(actionBar, function(frame, layoutName, point, x, y)
  currentLayoutName = layoutName or currentLayoutName
  local layoutConfiguration = GetLayoutConfiguration(currentLayoutName)

  -- LibEQOLEditMode may call this when entering Edit Mode using default values.
  -- On the first call per layout, apply our saved position instead of overwriting it.
  if not seenLayoutInSession[currentLayoutName] then
    seenLayoutInSession[currentLayoutName] = true
    frame:ClearAllPoints()
    frame:SetPoint(layoutConfiguration.position.point, UIParent, layoutConfiguration.position.point, layoutConfiguration.position.x, layoutConfiguration.position.y)
    return
  end

  -- During actual dragging/resizing, apply the incoming position.
  frame:ClearAllPoints()
  frame:SetPoint(point, UIParent, point, x, y)
end, CopyPosition(DEFAULT_CONFIGURATION.position))

-- 2) Optional: add settings rows under the Edit Mode dialog
EditMode:AddFrameSettings(actionBar, {
    {
        name = "Show Bar",
        kind = EditMode.SettingType.Checkbox,
        default = DEFAULT_CONFIGURATION.showBar,
        get = function(layoutName)
          local layoutConfiguration = GetLayoutConfiguration(layoutName)
          return layoutConfiguration.showBar ~= false
        end,
        set = function(layoutName, value)
          local layoutConfiguration = GetLayoutConfiguration(layoutName)
          layoutConfiguration.showBar = value and true or false
          ApplyBarVisibility(layoutName, layoutConfiguration)
        end,
    },
    {
        name = "Button Scale",
        kind = EditMode.SettingType.Slider,
        minValue = 0.5,
        maxValue = 2,
        valueStep = 0.1,
        default = DEFAULT_CONFIGURATION.buttonScale,
        get = function(layoutName) 
          local layoutConfiguration = GetLayoutConfiguration(layoutName)
          return layoutConfiguration.buttonScale
        end,
        set = function(layoutName, value) 
          local layoutConfiguration = GetLayoutConfiguration(layoutName)
          layoutConfiguration.buttonScale = value
          RebuildButtons(layoutName)
        end,
        formatter = function(value) return string.format("%.2fx", value) end,
    },
    {
        name = "Button Spacing",
        kind = EditMode.SettingType.Slider,
        minValue = 0,
        maxValue = 20,
        valueStep = 1,
        default = DEFAULT_CONFIGURATION.buttonSpacing,
        get = function(layoutName)
          local layoutConfiguration = GetLayoutConfiguration(layoutName)
          return layoutConfiguration.buttonSpacing
        end,
        set = function(layoutName, value)
          local layoutConfiguration = GetLayoutConfiguration(layoutName)
          layoutConfiguration.buttonSpacing = value
          RebuildButtons(layoutName)
        end,
        formatter = function(value) return tostring(value) end,
    },
    {
        name = "Vertical Layout",
        kind = EditMode.SettingType.Checkbox,
        default = DEFAULT_CONFIGURATION.vertical,
        get = function(layoutName)
          local layoutConfiguration = GetLayoutConfiguration(layoutName)
          return layoutConfiguration.vertical == true
        end,
        set = function(layoutName, value)
          local layoutConfiguration = GetLayoutConfiguration(layoutName)
          layoutConfiguration.vertical = value and true or false
          RebuildButtons(layoutName)
        end,
    },
    {
        name = "Show Cooldown Manager Button",
        kind = EditMode.SettingType.Checkbox,
        default = DEFAULT_CONFIGURATION.showCooldownManager,
        get = function(layoutName)
          local layoutConfiguration = GetLayoutConfiguration(layoutName)
          return layoutConfiguration.showCooldownManager ~= false
        end,
        set = function(layoutName, value)
          local layoutConfiguration = GetLayoutConfiguration(layoutName)
          layoutConfiguration.showCooldownManager = value
          RebuildButtons(layoutName)
        end,
    },
    {
        name = "Show Macros Button",
        kind = EditMode.SettingType.Checkbox,
        default = DEFAULT_CONFIGURATION.showMacros,
        get = function(layoutName)
          local layoutConfiguration = GetLayoutConfiguration(layoutName)
          return layoutConfiguration.showMacros ~= false
        end,
        set = function(layoutName, value)
          local layoutConfiguration = GetLayoutConfiguration(layoutName)
          layoutConfiguration.showMacros = value
          RebuildButtons(layoutName)
        end,
    },
    {
        name = "Show Click Casting Button",
        kind = EditMode.SettingType.Checkbox,
        default = DEFAULT_CONFIGURATION.showClickCasting,
        get = function(layoutName)
          local layoutConfiguration = GetLayoutConfiguration(layoutName)
          return layoutConfiguration.showClickCasting ~= false
        end,
        set = function(layoutName, value)
          local layoutConfiguration = GetLayoutConfiguration(layoutName)
          layoutConfiguration.showClickCasting = value
          RebuildButtons(layoutName)
        end,
    },
})

-- Build once on load using the current/default layout
RebuildButtons(currentLayoutName)

-- 3) Optional: custom button under the settings list
-- EditMode:AddFrameSettingsButton(actionBar, {
--     text = "Open full config",
--     click = function() 
-- 			print("Opening full config dialog...")
-- 			-- Open your full settings dialog here. For example:
-- 			-- if you have a separate settings frame, you could toggle it here:
-- 			-- ToggleFrame(MyAddonSettingsFrame)
-- 			-- For demonstration, we'll just show a simple popup:
-- 		end,
-- })

-- 4) Optional: react to Edit Mode events
EditMode:RegisterCallback("layout", function(layoutName)
    currentLayoutName = layoutName or currentLayoutName
    RebuildButtons(currentLayoutName)
end)

EditMode:RegisterCallback("enter", function(layoutName)
    editModeActive = true
    currentLayoutName = layoutName or currentLayoutName
  ApplyBarVisibility(currentLayoutName)
end)

EditMode:RegisterCallback("exit", function(layoutName)
    editModeActive = false
    currentLayoutName = layoutName or currentLayoutName
    SaveCurrentPosition(currentLayoutName)
  ApplyBarVisibility(currentLayoutName)
end)