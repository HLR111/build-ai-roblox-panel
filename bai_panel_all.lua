-- Build an AI Hardware Control Panel - Part 1: core, theme, data, catalogue
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local LP = Players.LocalPlayer
local MY_UID = LP.UserId
local Client = LP.PlayerScripts:WaitForChild("Client")

local Net = require(RS.Shared.RBXUtil.Net)
local Economy = require(RS.Shared.Core.Economy)
local Machine = require(RS.Shared.Core.Machine)
local BulkCore = require(RS.Shared.Core.Bulk)
local DataController = require(Client.Init.Data.DataController)

local SHOP_RF = Net:RemoteFunction("ShopIntent")
local PART_RF = Net:RemoteFunction("PartIntent")
local POWER_RF = Net:RemoteFunction("PowerIntent")

local function rgb(r,g,b) return Color3.fromRGB(r,g,b) end
local COL = {
  bg = rgb(9, 14, 26),
  panel = rgb(15, 23, 42),
  card = rgb(21, 31, 50),
  card2 = rgb(28, 40, 62),
  card3 = rgb(35, 49, 74),
  border = rgb(51, 65, 85),
  border2 = rgb(71, 85, 105),
  text = rgb(226, 232, 240),
  muted = rgb(148, 163, 184),
  dim = rgb(100, 116, 139),
  accent = rgb(56, 189, 248),
  accentDark = rgb(14, 116, 144),
  green = rgb(34, 197, 94),
  greenDark = rgb(21, 128, 61),
  amber = rgb(245, 158, 11),
  amberDark = rgb(180, 83, 9),
  red = rgb(239, 68, 68),
  purple = rgb(167, 139, 250),
  cyan = rgb(34, 211, 238),
  ink = rgb(8, 13, 24),
}

local CATEGORY_ORDER = {"All","CPUs","Motherboards","GPUs","RAM","CPU Coolers","Power Supplies","Storage","Fans","Cables","Other components"}
local KIND_TO_CAT = {
  Cpu = "CPUs",
  Motherboard = "Motherboards",
  Gpu = "GPUs",
  Ram = "RAM",
  Cooler = "CPU Coolers",
  Psu = "Power Supplies",
  Storage = "Storage",
  Fan = "Fans",
  Cable = "Cables",
}
local SEAT_KINDS = {Cpu=true, Motherboard=true, Gpu=true, Ram=true, Cooler=true, Psu=true, Storage=true, Fan=true}

local function serverNow()
  local ok, v = pcall(function() return workspace:GetServerTimeNow() end)
  if ok and type(v) == "number" then return v end
  return os.time()
end

local function money(v)
  v = tonumber(v) or 0
  local neg = v < 0
  v = math.abs(v)
  local whole = math.floor(v + 0.000001)
  local cents = math.floor((v - whole) * 100 + 0.5)
  if cents >= 100 then whole += 1; cents = 0 end
  local s = string.reverse(tostring(whole))
  s = string.gsub(s, "(%d%d%d)", "%1,")
  s = string.reverse(s)
  s = string.gsub(s, "^,", "")
  if cents > 0 then
    return (neg and "-$" or "$") .. s .. "." .. string.format("%02d", cents)
  end
  return (neg and "-$" or "$") .. s
end

local function fmtNum(v)
  v = tonumber(v) or 0
  if v >= 1000000 then return string.format("%.1fM", v / 1000000) end
  if v >= 1000 then return string.format("%.1fK", v / 1000) end
  if v % 1 == 0 then return tostring(math.floor(v)) end
  return string.format("%.1f", v)
end

local function fmtDuration(sec)
  sec = tonumber(sec) or 0
  if sec <= 0 then return "now" end
  sec = math.ceil(sec)
  if sec < 60 then return sec .. "s" end
  local m = math.floor(sec / 60)
  local s = sec % 60
  if m >= 60 then
    local h = math.floor(m / 60)
    m = m % 60
    return h .. "h " .. m .. "m"
  end
  return m .. "m " .. s .. "s"
end

local function getData()
  local ok, res = pcall(DataController.GetLocalData)
  if ok and type(res) == "table" and type(res.Data) == "table" then return res.Data end
  return nil
end

local function getOwnLot()
  local lots = workspace:FindFirstChild("Street") and workspace.Street:FindFirstChild("Lots")
  if not lots then return nil end
  for _, lot in ipairs(lots:GetChildren()) do
    if lot:GetAttribute("OwnerUserId") == MY_UID then return lot end
  end
  for _, lot in ipairs(lots:GetChildren()) do
    local panel = lot:FindFirstChild("Building") and lot.Building:FindFirstChild("Panel")
    if panel and panel:GetAttribute("Owner") == MY_UID then return lot end
    local router = lot:FindFirstChild("Building") and lot.Building:FindFirstChild("Router")
    if router and router:GetAttribute("Owner") == MY_UID then return lot end
  end
  return nil
end

local function getCash()
  local d = getData()
  if d and d.Economy then return tonumber(d.Economy.Cash) or 0 end
  return 0
end

local function unlockContext()
  local d = getData()
  local gen = 0
  if d and type(d.Training) == "table" then gen = tonumber(d.Training.Gen) or 0 end
  local premises = "Garage"
  if d and type(d.Premises) == "table" and type(d.Premises.Tier) == "string" then premises = d.Premises.Tier end
  local lot = getOwnLot()
  if lot then
    local attr = lot:GetAttribute("Premises")
    if type(attr) == "string" and attr ~= "" then premises = attr end
  end
  return { Gen = gen, Premises = premises, HandBuilt = (d and d.HandBuilt) or {} }
end

local function isUnlocked(item)
  local ok, unlocked = pcall(Economy.Unlocked, item, unlockContext())
  if ok then return unlocked == true end
  return true
end

local function deliverySeconds(item, qty)
  local ok, sec = pcall(Economy.DeliverySeconds, item, qty or 1)
  if ok and tonumber(sec) then return tonumber(sec) end
  return tonumber(item.Seconds) or 20
end

local PRODUCTS = {}
local PRODUCT_BY_ID = {}
local CAT_ITEMS = {}
for _, cat in ipairs(CATEGORY_ORDER) do CAT_ITEMS[cat] = {} end
local ALL_ITEMS = {}
do
  local ok, groups = pcall(Economy.Catalogue)
  if ok and type(groups) == "table" then
    for _, group in ipairs(groups) do
      for _, item in ipairs(group.Items or {}) do
        if type(item) == "table" and item.Id and not PRODUCT_BY_ID[item.Id] then
          local cat = KIND_TO_CAT[item.Kind] or "Other components"
          table.insert(ALL_ITEMS, item)
          table.insert(CAT_ITEMS[cat], item)
          PRODUCT_BY_ID[item.Id] = item
        end
      end
    end
  end
  for _, cat in ipairs(CATEGORY_ORDER) do
    table.sort(CAT_ITEMS[cat], function(a, b)
      if (a.Price or 0) ~= (b.Price or 0) then return (a.Price or 0) < (b.Price or 0) end
      return tostring(a.Name) < tostring(b.Name)
    end)
  end
  table.sort(ALL_ITEMS, function(a, b)
    if (a.Price or 0) ~= (b.Price or 0) then return (a.Price or 0) < (b.Price or 0) end
    return tostring(a.Name) < tostring(b.Name)
  end)
end

local function categoryOf(item)
  return KIND_TO_CAT[item.Kind] or "Other components"
end

local function itemSpecs(item)
  local r = type(item.Row) == "table" and item.Row or {}
  local parts = {}
  local function add(s) if type(s) == "string" and s ~= "" and #parts < 6 then table.insert(parts, s) end end
  if tonumber(r.Compute) and tonumber(r.Compute) > 0 then add("Compute " .. fmtNum(r.Compute) .. " TF") end
  if tonumber(r.Watts) and tonumber(r.Watts) > 0 then add(fmtNum(r.Watts) .. " W") end
  if tonumber(r.CapacityWatts) and tonumber(r.CapacityWatts) > 0 then add(fmtNum(r.CapacityWatts) .. " W capacity") end
  if tonumber(r.RamGB) and tonumber(r.RamGB) > 0 then add(fmtNum(r.RamGB) .. " GB") end
  if tonumber(r.RamNeedGB) and tonumber(r.RamNeedGB) > 0 then add("needs " .. fmtNum(r.RamNeedGB) .. " GB RAM") end
  if tonumber(r.StorageGB) and tonumber(r.StorageGB) > 0 then add(fmtNum(r.StorageGB) .. " GB") end
  if tonumber(r.Airflow) and tonumber(r.Airflow) > 0 then add(fmtNum(r.Airflow) .. " airflow") end
  if type(r.Type) == "string" then add(r.Type .. " cable") end
  if tonumber(r.Length) and item.Kind == "Cable" then add(fmtNum(r.Length) .. " studs") end
  if type(r.Tier) == "string" and r.Tier ~= "" then add(r.Tier) end
  if type(r.Form) == "string" and r.Form ~= "" then add(r.Form .. " form") end
  if tonumber(r.Bag) and tonumber(r.Bag) > 0 then add("bag of " .. fmtNum(r.Bag)) end
  if tonumber(r.Hands) and tonumber(r.Hands) > 0 then add(tostring(r.Hands) .. " hand carry") end
  if item.Source == "Built" then add("ready-built") end
  add(fmtDuration(deliverySeconds(item, 1)) .. " delivery")
  return table.concat(parts, "  •  ")
end

local function itemDescription(item)
  local k = item.Kind
  local r = type(item.Row) == "table" and item.Row or {}
  if item.Source == "Built" then return "Ready-built machine — arrives assembled. Unpack and place it as a new rig." end
  if k == "Cpu" then return "Processor — installs in a compatible motherboard CPU socket." end
  if k == "Motherboard" then return "Motherboard — mounts in the case board tray and hosts CPU, cooler, RAM and GPU." end
  if k == "Gpu" then return "Graphics card — installs in a free GPU slot and adds compute." end
  if k == "Ram" then return "Memory module — installs in a free RAM slot on the motherboard." end
  if k == "Cooler" then return "CPU cooler — mounts on the motherboard after the CPU is seated." end
  if k == "Psu" then return "Power supply — installs in the case power supply bay." end
  if k == "Storage" then return "Storage drive — installs in a free drive bay." end
  if k == "Fan" then return "Case fan — installs in a free fan mount." end
  if k == "Cable" then
    if r.Type == "Power" then return "Power cable — connects a wall outlet (source) to a machine power port (sink)." end
    if r.Type == "Net" then return "Network cable — connects the router to a machine network port." end
    return "Cable — links matching ports."
  end
  if k == "Case" then return "Computer case — a new rig base. Unpacking opens it as a machine on your lot." end
  return "Other component — delivered and unpacked into inventory; not auto-installed on a rig."
end

local function isInstallable(item)
  if not item then return false end
  if SEAT_KINDS[item.Kind] or item.Kind == "Cable" or item.Kind == "Case" then return true end
  if item.Source == "Built" then return true end
  return false
end

local function shortName(id)
  local it = PRODUCT_BY_ID[id]
  return it and it.Name or tostring(id)
end

local State = {
  selected = {},
  lines = {},
  items = {},
  boxes = {},
  boxByUid = {},
  claimed = {},
  openedBoxes = {},
  openedCount = 0,
  lineCounter = 0,
  itemCounter = 0,
  busyPurchase = false,
  autoInstall = true,
  targetMachineUid = nil,
  activeTab = "Shop",
  shopCategory = "All",
  shopSearch = "",
  log = {},
  logDirty = true,
  uiDirty = true,
  workerBusy = false,
  lastScanAt = 0,
  orderSeq = 0,
  initialised = false,
}
-- Part 2: UI toolkit, window shell, dashboard, tabs, log
do
  local UI = {}
  State.UI = UI
  UI.F = {
    bold = Enum.Font.GothamBold,
    black = Enum.Font.GothamBlack,
    med = Enum.Font.GothamMedium,
    reg = Enum.Font.Gotham,
    mono = Enum.Font.Code,
  }

  function UI.make(class, props, children)
    local inst = Instance.new(class)
    local parent = nil
    for k, v in pairs(props or {}) do
      if k == "Parent" then parent = v
      elseif k ~= "Children" and k ~= "Radius" then inst[k] = v end
    end
    for _, ch in ipairs(children or {}) do ch.Parent = inst end
    if parent then inst.Parent = parent end
    return inst
  end

  function UI.corner(parent, radius)
    local c = Instance.new("UICorner")
    if radius == "pill" then c.CornerRadius = UDim.new(1, 0) else c.CornerRadius = UDim.new(0, radius or 8) end
    c.Parent = parent
    return c
  end

  function UI.stroke(parent, color, thickness, transparency)
    local s = Instance.new("UIStroke")
    s.Color = color or COL.border
    s.Thickness = thickness or 1
    s.Transparency = transparency or 0
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = parent
    return s
  end

  function UI.pad(parent, top, right, bottom, left)
    local p = Instance.new("UIPadding")
    p.PaddingTop = UDim.new(0, top or 0)
    p.PaddingRight = UDim.new(0, right or top or 0)
    p.PaddingBottom = UDim.new(0, bottom or top or 0)
    p.PaddingLeft = UDim.new(0, left or right or top or 0)
    p.Parent = parent
    return p
  end

  function UI.list(parent, dir, padding, hAlign, vAlign)
    local l = Instance.new("UIListLayout")
    l.FillDirection = dir == "h" and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical
    l.Padding = UDim.new(0, padding or 0)
    l.SortOrder = Enum.SortOrder.LayoutOrder
    l.HorizontalAlignment = hAlign or Enum.HorizontalAlignment.Left
    l.VerticalAlignment = vAlign or Enum.VerticalAlignment.Top
    l.Parent = parent
    return l
  end

  function UI.label(parent, props)
    local p = { BackgroundTransparency = 1, BorderSizePixel = 0, Font = UI.F.reg, TextColor3 = COL.text, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Center }
    for k, v in pairs(props or {}) do p[k] = v end
    p.Parent = parent
    return UI.make("TextLabel", p)
  end

  function UI.frame(parent, props)
    local p = { BackgroundColor3 = COL.card, BorderSizePixel = 0 }
    for k, v in pairs(props or {}) do p[k] = v end
    p.Parent = parent
    return UI.make("Frame", p)
  end

  function UI.card(parent, props)
    local p = { BackgroundColor3 = COL.panel, BorderSizePixel = 0 }
    for k, v in pairs(props or {}) do p[k] = v end
    local f = UI.frame(parent, p)
    UI.corner(f, 12)
    UI.stroke(f, COL.border, 1, 0.15)
    return f
  end

  function UI.button(parent, props, text)
    local p = {
      BackgroundColor3 = COL.card2, BorderSizePixel = 0, AutoButtonColor = false,
      Text = text or "", Font = UI.F.bold, TextSize = 12, TextColor3 = COL.text,
      TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center,
      Active = true, Selectable = true,
    }
    for k, v in pairs(props or {}) do p[k] = v end
    p.Parent = parent
    local b = UI.make("TextButton", p)
    UI.corner(b, p.Radius or 8)
    return b
  end

  function UI.divider(parent, y, x, width)
    return UI.frame(parent, { BackgroundColor3 = COL.border, BackgroundTransparency = 0.25, Position = UDim2.new(0, x or 0, 0, y), Size = UDim2.new(1, -(x or 0) * 2, 0, 1), ZIndex = 2 })
  end

  function UI.scroll(parent, props)
    local p = {
      BackgroundTransparency = 1, BorderSizePixel = 0, ScrollingDirection = Enum.ScrollingDirection.Y,
      ScrollBarThickness = 4, ScrollBarImageColor3 = COL.border2, CanvasSize = UDim2.new(0, 0, 0, 0),
      AutomaticCanvasSize = Enum.AutomaticSize.Y, ElasticBehavior = Enum.ElasticBehavior.Never,
      ClipsDescendants = true, Active = true,
    }
    for k, v in pairs(props or {}) do p[k] = v end
    p.Parent = parent
    return UI.make("ScrollingFrame", p)
  end

  -- Fonts / colors shortcuts used by later parts
  local F = UI.F
  local function label(parent, props) return UI.label(parent, props) end
  local function frame(parent, props) return UI.frame(parent, props) end
  local function button(parent, props, text) return UI.button(parent, props, text) end

  -- ===================== ROOT & WINDOW =====================
  local old = LP:WaitForChild("PlayerGui"):FindFirstChild("AIHardwarePanel")
  if old then old:Destroy() end
  local root = UI.make("ScreenGui", { Name = "AIHardwarePanel", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 60, ZIndexBehavior = Enum.ZIndexBehavior.Sibling })
  root.Parent = LP:WaitForChild("PlayerGui")
  State.root = root

  local vs = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1366, 768)
  local W = math.clamp(math.floor(vs.X * 0.88), 1020, 1300)
  local H = math.clamp(math.floor(vs.Y * 0.86), 620, 800)
  local MIN_W, MIN_H = 1000, 610

  local win = UI.make("Frame", { Name = "Window", Parent = root, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 0), Size = UDim2.fromOffset(W, H), BackgroundColor3 = COL.bg, BorderSizePixel = 0, ClipsDescendants = true, Active = true })
  UI.corner(win, 16)
  UI.stroke(win, COL.border2, 1, 0.25)
  State.win = win
  State.ui = State.ui or {}

  -- Header
  local header = frame(win, { Name = "Header", Position = UDim2.new(0, 0, 0, 0), Size = UDim2.new(1, 0, 0, 56), BackgroundColor3 = COL.panel, ZIndex = 3 })
  UI.corner(header, 16)
  -- hide bottom corners of header by covering lower area
  frame(header, { Position = UDim2.new(0, 0, 0, 46), Size = UDim2.new(1, 0, 0, 10), BackgroundColor3 = COL.panel, ZIndex = 3 })
  frame(header, { Position = UDim2.new(0, 0, 1, -1), Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = COL.border, BackgroundTransparency = 0.3, ZIndex = 4 })

  local dragArea = frame(header, { Position = UDim2.new(0, 0, 0, 0), Size = UDim2.new(0, 430, 0, 56), BackgroundTransparency = 1, ZIndex = 5, Active = true })
  local logo = frame(dragArea, { Position = UDim2.new(0, 14, 0, 11), Size = UDim2.fromOffset(34, 34), BackgroundColor3 = COL.accentDark, ZIndex = 6 })
  UI.corner(logo, 10)
  label(logo, { Text = "AI", Font = F.black, TextSize = 14, TextColor3 = COL.text, Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 7 })
  label(dragArea, { Text = "AI HARDWARE CONTROL PANEL", Font = F.black, TextSize = 18, TextColor3 = COL.text, Position = UDim2.fromOffset(58, 7), Size = UDim2.fromOffset(370, 22), ZIndex = 6 })
  label(dragArea, { Text = "Build an AI  ·  Lot 4  ·  " .. LP.DisplayName .. " (" .. tostring(MY_UID) .. ")", Font = F.med, TextSize = 11, TextColor3 = COL.muted, Position = UDim2.fromOffset(58, 29), Size = UDim2.fromOffset(370, 16), ZIndex = 6 })

  -- Header right cluster
  local cashPill = frame(header, { Name = "CashPill", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -88, 0.5, 0), Size = UDim2.fromOffset(156, 32), BackgroundColor3 = COL.card, ZIndex = 6 })
  UI.corner(cashPill, 10)
  UI.stroke(cashPill, COL.border, 1, 0.2)
  label(cashPill, { Text = "CASH", Font = F.bold, TextSize = 9, TextColor3 = COL.dim, Position = UDim2.fromOffset(10, 3), Size = UDim2.fromOffset(60, 10), ZIndex = 7 })
  local cashPillLabel = label(cashPill, { Text = "$0", Font = F.black, TextSize = 15, TextColor3 = COL.green, Position = UDim2.fromOffset(10, 13), Size = UDim2.fromOffset(140, 18), ZIndex = 7 })
  UI.cashPillLabel = cashPillLabel

  local function headerBtn(x, text, tip)
    local b = button(header, { Position = UDim2.new(1, x, 0.5, 0), AnchorPoint = Vector2.new(1, 0.5), Size = UDim2.fromOffset(30, 30), BackgroundColor3 = COL.card2, Text = text, Font = F.bold, TextSize = 15, TextColor3 = COL.text, ZIndex = 6 }, text)
    UI.stroke(b, COL.border, 1, 0.2)
    return b
  end
  local btnScan = headerBtn(-8, "R", "Rescan")
  local btnMin = headerBtn(-44, "-", "Minimize")
  btnScan.Text = "↻"
  btnScan.TextSize = 16
  UI.btnScan = btnScan
  UI.btnMin = btnMin

  -- Window dragging
  local dragging, dragStart, startPos = false, nil, nil
  dragArea.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
      dragging = true
      dragStart = input.Position
      startPos = win.Position
    end
  end)
  UIS.InputChanged:Connect(function(input)
    if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
      local d = input.Position - dragStart
      win.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
    end
  end)
  UIS.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
      dragging = false
    end
  end)

  -- Resize grip
  local grip = frame(win, { Name = "ResizeGrip", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -2, 1, -2), Size = UDim2.fromOffset(18, 18), BackgroundTransparency = 1, Active = true, ZIndex = 40 })
  label(grip, { Text = "◢", Font = F.bold, TextSize = 11, TextColor3 = COL.dim, Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right, TextYAlignment = Enum.TextYAlignment.Bottom, ZIndex = 41 })
  local resizing, resizeStart, startSize = false, nil, nil
  grip.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
      resizing = true
      resizeStart = input.Position
      startSize = win.Size
    end
  end)
  UIS.InputChanged:Connect(function(input)
    if resizing and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
      local d = input.Position - resizeStart
      local maxW = math.max(MIN_W, (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize.X or 1400) + 40)
      local maxH = math.max(MIN_H, (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize.Y or 800) + 40)
      win.Size = UDim2.fromOffset(math.clamp(startSize.X.Offset + d.X, MIN_W, maxW), math.clamp(startSize.Y.Offset + d.Y, MIN_H, maxH))
    end
  end)
  UIS.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
      resizing = false
    end
  end)

  -- Launcher (shown when panel is hidden)
  local launcher = button(root, { Name = "Launcher", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 8), Size = UDim2.fromOffset(168, 34), BackgroundColor3 = COL.panel, Text = "Hardware Panel", Font = F.bold, TextSize = 13, TextColor3 = COL.text, Visible = false, ZIndex = 2 }, "Hardware Panel")
  UI.corner(launcher, "pill")
  UI.stroke(launcher, COL.accent, 1.5, 0.1)
  UI.pad(launcher, 0, 14, 0, 14)
  local launcherDot = frame(launcher, { Position = UDim2.fromOffset(12, 13), Size = UDim2.fromOffset(8, 8), BackgroundColor3 = COL.green, ZIndex = 3 })
  UI.corner(launcherDot, "pill")
  launcher.Text = "   Hardware Panel"

  local function setHidden(hidden)
    State.hidden = hidden
    win.Visible = not hidden
    launcher.Visible = hidden
  end
  btnMin.Activated:Connect(function() setHidden(true) end)
  launcher.Activated:Connect(function() setHidden(false) end)
  UI.setHidden = setHidden

  -- ===================== DASHBOARD =====================
  local dash = frame(win, { Name = "Dashboard", Position = UDim2.new(0, 12, 0, 64), Size = UDim2.new(1, -24, 0, 128), BackgroundTransparency = 1, ZIndex = 3 })
  State.METRICS = {
    { key = "cash", label = "CASH BALANCE", color = COL.green, sub = "Available to spend" },
    { key = "cost", label = "PURCHASE TOTAL", color = COL.accent, sub = "Selected items" },
    { key = "ordered", label = "ITEMS ORDERED", color = COL.text, sub = "This session" },
    { key = "delivered", label = "ITEMS DELIVERED", color = COL.cyan, sub = "Reached your lot" },
    { key = "boxes", label = "BOXES OPENED", color = COL.amber, sub = "Verified open" },
    { key = "installed", label = "COMPONENTS INSTALLED", color = COL.green, sub = "Verified seated" },
    { key = "awaitingDelivery", label = "AWAITING DELIVERY", color = COL.amber, sub = "In transit" },
    { key = "awaitingInstall", label = "AWAITING INSTALLATION", color = COL.purple, sub = "Unpacked, not seated" },
    { key = "machine", label = "MACHINE STATUS", color = COL.green, sub = "—" },
    { key = "assembly", label = "ASSEMBLY COMPLETION", color = COL.accent, sub = "0%", bar = true },
  }
  State.metric = {}
  for i, m in ipairs(State.METRICS) do
    local row = math.floor((i - 1) / 5)
    local col = (i - 1) % 5
    local card = frame(dash, { Position = UDim2.new(0.2 * col, col * 1.6, 0, row * 68), Size = UDim2.new(0.2, -6.4, 0, 62), BackgroundColor3 = COL.card, ZIndex = 4 })
    UI.corner(card, 10)
    UI.stroke(card, COL.border, 1, 0.25)
    frame(card, { Position = UDim2.fromOffset(0, 10), Size = UDim2.fromOffset(3, 42), BackgroundColor3 = m.color, ZIndex = 5 }).Name = "Accent"
    label(card, { Text = m.label, Font = F.bold, TextSize = 9, TextColor3 = COL.dim, Position = UDim2.fromOffset(10, 5), Size = UDim2.new(1, -16, 0, 11), ZIndex = 5 })
    local val = label(card, { Text = "—", Font = F.black, TextSize = 19, TextColor3 = m.color, Position = UDim2.fromOffset(10, 16), Size = UDim2.new(1, -16, 0, 23), ZIndex = 5 })
    local sub = label(card, { Text = m.sub or "", Font = F.med, TextSize = 10, TextColor3 = COL.muted, Position = UDim2.fromOffset(10, 39), Size = UDim2.new(1, -16, 0, 13), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 5 })
    local bar, fill = nil, nil
    if m.bar then
      bar = frame(card, { Position = UDim2.new(0, 10, 0, 53), Size = UDim2.new(1, -20, 0, 4), BackgroundColor3 = COL.card3, ZIndex = 5 })
      UI.corner(bar, "pill")
      fill = frame(bar, { Position = UDim2.new(0, 0, 0, 0), Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = COL.accent, ZIndex = 6 })
      UI.corner(fill, "pill")
    end
    State.metric[m.key] = { value = val, sub = sub, bar = fill, color = m.color }
  end
  UI.dash = dash

  function UI.metric(key, valueText, subText, color)
    local m = State.metric[key]
    if not m then return end
    m.value.Text = tostring(valueText)
    if subText ~= nil then m.sub.Text = tostring(subText) end
    if color then m.value.TextColor3 = color end
  end

  -- ===================== BODY LAYOUT =====================
  local body = frame(win, { Name = "Body", Position = UDim2.new(0, 12, 0, 198), Size = UDim2.new(1, -24, 1, -210), BackgroundTransparency = 1, ZIndex = 3 })
  local RIGHT_W = 390
  local left = frame(body, { Name = "Left", Position = UDim2.new(0, 0, 0, 0), Size = UDim2.new(1, -(RIGHT_W + 12), 1, 0), BackgroundTransparency = 1, ZIndex = 3 })
  local right = frame(body, { Name = "Right", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.new(0, RIGHT_W, 1, 0), BackgroundTransparency = 1, ZIndex = 3 })

  -- Tabs
  local tabBar = frame(left, { Name = "TabBar", Position = UDim2.new(0, 0, 0, 0), Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, ZIndex = 4 })
  UI.list(tabBar, "h", 6, Enum.HorizontalAlignment.Left, Enum.VerticalAlignment.Center)
  local pageHolder = frame(left, { Name = "PageHolder", Position = UDim2.new(0, 0, 0, 40), Size = UDim2.new(1, 0, 1, -40), BackgroundTransparency = 1, ZIndex = 4 })
  UI.left = left
  UI.pageHolder = pageHolder

  State.TAB_ORDER = { "Shop", "Deliveries", "Inventory", "Assembly", "Advisor" }
  State.TAB_LABELS = { Shop = "Shop", Deliveries = "Delivery Status", Inventory = "Inventory", Assembly = "Automatic Assembly", Advisor = "Smart Build Advisor" }
  State.pages = {}
  State.pageDirty = {}
  State.tabButtons = {}
  for i, name in ipairs(State.TAB_ORDER) do
    local page = frame(pageHolder, { Name = "Page_" .. name, Position = UDim2.new(0, 0, 0, 0), Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1, Visible = false, ZIndex = 4 })
    State.pages[name] = page
    local btn
    btn = button(tabBar, { Name = "Tab_" .. name, Size = UDim2.fromOffset(120, 32), BackgroundColor3 = COL.card, Text = State.TAB_LABELS[name], Font = F.bold, TextSize = 11, TextColor3 = COL.muted, LayoutOrder = i, ZIndex = 5 }, State.TAB_LABELS[name])
    UI.stroke(btn, COL.border, 1, 0.3)
    btn.AutomaticSize = Enum.AutomaticSize.X
    UI.pad(btn, 0, 10, 0, 10)
    State.tabButtons[name] = btn
    btn.Activated:Connect(function() State.setTab(name) end)
  end

  function State.setTab(name)
    if not State.pages[name] then return end
    State.activeTab = name
    for n, page in pairs(State.pages) do
      page.Visible = (n == name)
      local b = State.tabButtons[n]
      if b then
        if n == name then
          b.BackgroundColor3 = COL.accentDark
          b.TextColor3 = COL.text
        else
          b.BackgroundColor3 = COL.card
          b.TextColor3 = COL.muted
        end
      end
    end
    State.pageDirty[name] = true
    if State.onTabShown then pcall(State.onTabShown, name) end
  end

  -- Right column containers
  State.selCard = UI.card(right, { Name = "SelectedCard", Position = UDim2.new(0, 0, 0, 0), Size = UDim2.new(1, 0, 0, 228), ZIndex = 4 })
  local logCard = UI.card(right, { Name = "LogCard", Position = UDim2.new(0, 0, 0, 238), Size = UDim2.new(1, 0, 1, -238), ZIndex = 4 })
  label(logCard, { Text = "ACTIVITY LOG", Font = F.bold, TextSize = 11, TextColor3 = COL.muted, Position = UDim2.fromOffset(14, 9), Size = UDim2.fromOffset(150, 16), ZIndex = 5 })
  local liveDot = frame(logCard, { Position = UDim2.fromOffset(112, 14), Size = UDim2.fromOffset(6, 6), BackgroundColor3 = COL.green, ZIndex = 5 })
  UI.corner(liveDot, "pill")
  local logCount = label(logCard, { Text = "0 events", Font = F.med, TextSize = 10, TextColor3 = COL.dim, Position = UDim2.new(1, -130, 0, 9), Size = UDim2.fromOffset(78, 16), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 5 })
  local clearLog = button(logCard, { Position = UDim2.new(1, -46, 0, 6), Size = UDim2.fromOffset(36, 22), BackgroundColor3 = COL.card2, Text = "Clear", Font = F.med, TextSize = 10, TextColor3 = COL.muted, ZIndex = 5 }, "Clear")
  UI.divider(logCard, 33, 12)
  local logList = UI.scroll(logCard, { Name = "LogList", Position = UDim2.new(0, 8, 0, 40), Size = UDim2.new(1, -16, 1, -48), ZIndex = 5 })
  UI.list(logList, "v", 4)
  UI.pad(logList, 0, 4, 6, 2)
  State.logList = logList
  State.logEntries = State.logEntries or {}
  State.logDrawn = 0
  State.logDirty = false
  local LOG_COLORS = { info = COL.muted, ok = COL.green, action = COL.accent, warn = COL.amber, error = COL.red, deliver = COL.cyan }

  function State.log(text, kind)
    kind = kind or "info"
    local entry = { clock = os.date("%H:%M:%S"), kind = kind, text = tostring(text) }
    State.logEntries[#State.logEntries + 1] = entry
    State.logDirty = true
    if #State.logEntries <= 1 or State.logEntries[#State.logEntries - 1].text ~= text then
      pcall(print, "[AI-PANEL " .. entry.clock .. "] " .. entry.text)
    end
  end

  local function drawLogRow(entry)
    local c = LOG_COLORS[entry.kind] or COL.muted
    local row = frame(logList, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, ZIndex = 6 })
    local bar = frame(row, { Position = UDim2.fromOffset(0, 1), Size = UDim2.fromOffset(2, 13), BackgroundColor3 = c, ZIndex = 7 })
    UI.corner(bar, "pill")
    label(row, { Text = entry.clock, Font = F.mono, TextSize = 10, TextColor3 = COL.dim, Position = UDim2.fromOffset(8, 0), Size = UDim2.fromOffset(46, 14), ZIndex = 7 })
    label(row, { Text = entry.text, Font = F.reg, TextSize = 11, TextColor3 = (entry.kind == "error" and COL.red) or (entry.kind == "warn" and COL.amber) or (entry.kind == "ok" and COL.text) or COL.muted, Position = UDim2.fromOffset(58, 0), Size = UDim2.new(1, -60, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextWrapped = true, ZIndex = 7 })
    return row
  end

  function UI.flushLog()
    if not State.logDirty then return end
    State.logDirty = false
    local total = #State.logEntries
    if State.logDrawn > total then State.logDrawn = 0; logList:ClearAllChildren(); UI.list(logList, "v", 4); UI.pad(logList, 0, 4, 6, 2) end
    for i = State.logDrawn + 1, total do
      local row = drawLogRow(State.logEntries[i])
      row.LayoutOrder = i
    end
    State.logDrawn = total
    local kids = logList:GetChildren()
    if #kids > 170 then
      local rows = {}
      for _, k in ipairs(kids) do if k:IsA("Frame") then rows[#rows + 1] = k end end
      table.sort(rows, function(a, b) return a.LayoutOrder < b.LayoutOrder end)
      for i = 1, #rows - 140 do rows[i]:Destroy() end
    end
    logCount.Text = tostring(total) .. (total == 1 and " event" or " events")
    task.defer(function()
      if logList and logList.Parent then logList.CanvasPosition = Vector2.new(0, math.max(0, (logList.AbsoluteCanvasSize and logList.AbsoluteCanvasSize.Y or 100000) - logList.AbsoluteWindowSize.Y)) end
    end)
  end
  clearLog.Activated:Connect(function()
    State.logEntries = {}
    State.logDrawn = 0
    State.logDirty = false
    logList:ClearAllChildren()
    UI.list(logList, "v", 4)
    UI.pad(logList, 0, 4, 6, 2)
    logCount.Text = "0 events"
  end)

  -- Toast
  local toast = frame(win, { Name = "Toast", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 60), Size = UDim2.fromOffset(560, 32), BackgroundColor3 = COL.card3, ZIndex = 55, Visible = false })
  UI.corner(toast, 10)
  local toastStroke = UI.stroke(toast, COL.accent, 1.5, 0)
  local toastLabel = label(toast, { Text = "", Font = F.bold, TextSize = 12, TextColor3 = COL.text, Position = UDim2.new(0, 12, 0, 0), Size = UDim2.new(1, -24, 1, 0), TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 56 })
  local toastToken = 0
  function UI.toast(text, color)
    toastToken = toastToken + 1
    local tok = toastToken
    toastLabel.Text = tostring(text)
    toastStroke.Color = color or COL.accent
    toast.Visible = true
    task.delay(3.4, function()
      if toastToken == tok then toast.Visible = false end
    end)
  end
  UI.toastFrame = toast

  -- initial log + tab
  State.log("Hardware control panel loaded. Scanning shop catalogue...", "info")
  State.setTab("Shop")
end
-- Part 3: Shop tab UI, category filters, selection helpers
do
  local UI = State.UI
  local F = UI.F

  local frame, button, label = UI.frame, UI.button, UI.label  local page = State.pages.Shop

  local KIND_COLORS = {
    Cpu = rgb(56, 189, 248), Motherboard = rgb(96, 165, 250), Gpu = rgb(167, 139, 250),
    Ram = rgb(52, 211, 153), Cooler = rgb(45, 212, 191), Psu = rgb(251, 191, 36),
    Storage = rgb(244, 114, 182), Fan = rgb(125, 211, 252), Cable = rgb(148, 163, 184),
    Case = rgb(251, 146, 60), Cart = rgb(250, 204, 21), Decor = rgb(232, 121, 249),
  }
  local KIND_ABBR = {
    Cpu = "CPU", Motherboard = "MB", Gpu = "GPU", Ram = "RAM", Cooler = "COOL",
    Psu = "PSU", Storage = "SSD", Fan = "FAN", Cable = "CBL", Case = "CASE",
    Cart = "CART", Decor = "DEC", Device = "DEV", BoxFan = "FAN", Fiber = "FIB", Server = "SRV",
  }
  local function kindColor(kind) return KIND_COLORS[kind] or rgb(148, 163, 184) end
  local function kindAbbr(item)
    local k = item.Kind
    return KIND_ABBR[k] or tostring(k or "?"):sub(1, 4):upper()
  end

  State.shopRows = State.shopRows or {}
  State.shopCategory = State.shopCategory or "All"
  State.shopSearch = State.shopSearch or ""
  State.catButtons = State.catButtons or {}
  State.lockCache = State.lockCache or {}

  function State.maxQty()
    local ok, n = pcall(Economy.MaxQuantity, unlockContext().Premises)
    if ok and tonumber(n) then return math.max(1, math.floor(tonumber(n))) end
    return 10
  end

  local function roundMoney(v)
    local ok, r = pcall(Economy.Round, v)
    if ok and tonumber(r) then return tonumber(r) end
    return math.floor(v + 0.5)
  end
  State.roundMoney = roundMoney

  function State.lockInfo(item)
    local ok, unlocked, code, msg = pcall(Economy.Unlocked, item, unlockContext())
    if ok then
      if unlocked == true then return true, "" end
      local reason = (type(msg) == "string" and msg ~= "") and msg or tostring(code or "Locked")
      return false, reason
    end
    return true, ""
  end

  function State.livePrice(item)
    local id = type(item) == "table" and item.Id or item
    if id == nil then return 0 end
    local ok, live = pcall(Economy.Item, id)
    if ok and type(live) == "table" and tonumber(live.Price) then return tonumber(live.Price) end
    if type(item) == "table" and tonumber(item.Price) then return tonumber(item.Price) end
    local it = PRODUCT_BY_ID[id]
    return tonumber(it and it.Price) or 0
  end

  function State.lineCost(id, qty)
    local item = PRODUCT_BY_ID[id]
    if not item then return 0 end
    return roundMoney(State.livePrice(item) * math.max(1, math.floor(tonumber(qty) or 1)))
  end

  function State.selectedTotal()
    local total, units, lines = 0, 0, 0
    for id, qty in pairs(State.selected) do
      local it = PRODUCT_BY_ID[id]
      if it then
        local q = math.max(1, math.floor(tonumber(qty) or 1))
        total = total + roundMoney(State.livePrice(it) * q)
        units = units + q
        lines = lines + 1
      end
    end
    return total, units, lines
  end

  -- ===== Top controls =====
  local topBar = frame(page, { Position = UDim2.new(0, 0, 0, 0), Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1, ZIndex = 5 })
  local searchBox = UI.make("TextBox", {
    Parent = topBar, Position = UDim2.fromOffset(0, 0), Size = UDim2.fromOffset(236, 30),
    BackgroundColor3 = COL.card, BorderSizePixel = 0, Font = F.med, TextSize = 12, TextColor3 = COL.text,
    PlaceholderText = "Search components by name or spec...", PlaceholderColor3 = COL.dim,
    Text = State.shopSearch, ClearTextOnFocus = false, ClipsDescendants = true, ZIndex = 6,
  })
  UI.corner(searchBox, 8)
  UI.stroke(searchBox, COL.border, 1, 0.2)
  UI.pad(searchBox, 0, 10, 0, 10)
  searchBox.TextXAlignment = Enum.TextXAlignment.Left
  local searchClear = button(topBar, { Position = UDim2.fromOffset(242, 0), Size = UDim2.fromOffset(30, 30), BackgroundColor3 = COL.card, Text = "×", Font = F.bold, TextSize = 15, TextColor3 = COL.muted, ZIndex = 6 }, "×")
  UI.stroke(searchClear, COL.border, 1, 0.2)
  local shopCountLabel = label(topBar, { Text = "", Font = F.med, TextSize = 11, TextColor3 = COL.dim, Position = UDim2.new(1, -270, 0, 0), Size = UDim2.fromOffset(126, 30), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 6 })
  label(topBar, { Text = "Click Select to add items, then purchase in Selected Items", Font = F.med, TextSize = 10.5, TextColor3 = COL.dim, Position = UDim2.new(1, -436, 0, 0), Size = UDim2.fromOffset(160, 30), TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 6 }).Visible = false
  UI.shopCountLabel = shopCountLabel

  -- ===== Category bar =====
  local catBar = UI.scroll(page, {
    Position = UDim2.new(0, 0, 0, 36), Size = UDim2.new(1, -4, 0, 28),
    ScrollingDirection = Enum.ScrollingDirection.X, AutomaticCanvasSize = Enum.AutomaticSize.X,
    CanvasSize = UDim2.new(0, 0, 0, 0), ScrollBarThickness = 2,
  })
  catBar.ZIndex = 5
  UI.list(catBar, "h", 5, Enum.HorizontalAlignment.Left, Enum.VerticalAlignment.Center)
  for _, cat in ipairs(CATEGORY_ORDER) do
    local b = button(catBar, { Size = UDim2.fromOffset(0, 26), BackgroundColor3 = COL.card, Text = cat, Font = F.bold, TextSize = 11, TextColor3 = COL.muted, ZIndex = 6, Radius = 13, AutomaticSize = Enum.AutomaticSize.X }, cat)
    UI.pad(b, 0, 12, 0, 12)
    UI.stroke(b, COL.border, 1, 0.35)
    State.catButtons[cat] = b
    b.Activated:Connect(function()
      State.shopCategory = cat
      for c, bb in pairs(State.catButtons) do
        if c == cat then
          bb.BackgroundColor3 = COL.accentDark
          bb.TextColor3 = COL.text
        else
          bb.BackgroundColor3 = COL.card
          bb.TextColor3 = COL.muted
        end
      end
      State.rebuildShop()
    end)
  end
  for c, bb in pairs(State.catButtons) do
    if c == State.shopCategory then bb.BackgroundColor3 = COL.accentDark; bb.TextColor3 = COL.text end
  end

  -- ===== Item list =====
  local list = UI.scroll(page, { Position = UDim2.new(0, 0, 0, 70), Size = UDim2.new(1, 0, 1, -70), ZIndex = 5 })
  UI.shopList = list

  local function setSelected(id, on, qty)
    if State.busyPurchase then return end
    if on then
      State.selected[id] = math.clamp(math.floor(qty or 1), 1, State.maxQty())
    else
      State.selected[id] = nil
    end
    if State.onSelectionChanged then State.onSelectionChanged() end
  end
  State.setSelected = setSelected

  local function isShown(item)
    if State.shopCategory ~= "All" and categoryOf(item) ~= State.shopCategory then return false end
    local q = (State.shopSearch or ""):lower():match("^%s*(.-)%s*$")
    if q ~= "" then
      local hay = (tostring(item.Name) .. " " .. tostring(item.Id) .. " " .. categoryOf(item) .. " " .. itemSpecs(item) .. " " .. itemDescription(item)):lower()
      if not hay:find(q, 1, true) then return false end
    end
    return true
  end

  local function buildRow(item)
    local kind = item.Kind
    local kc = kindColor(kind)
    local maxQ = State.maxQty()
    local card = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 86), ZIndex = 6, ClipsDescendants = false })
    UI.corner(card, 10)
    local stroke = UI.stroke(card, COL.border, 1, 0.25)

    local chip = frame(card, { Position = UDim2.fromOffset(10, 14), Size = UDim2.fromOffset(42, 42), BackgroundColor3 = kc:Lerp(COL.ink, 0.74), ZIndex = 7 })
    UI.corner(chip, 10)
    UI.stroke(chip, kc, 1, 0.55)
    label(chip, { Text = kindAbbr(item), Font = F.black, TextSize = 11, TextColor3 = kc, Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 8 })

    local infoW = UDim2.new(1, -62 - 188, 0, 0)
    local nameL = label(card, { Text = item.Name, Font = F.bold, TextSize = 14, TextColor3 = locked and COL.dim or COL.text, Position = UDim2.fromOffset(62, 6), Size = UDim2.new(1, -62 - 188, 0, 20), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 7 })
    local specL = label(card, { Text = itemSpecs(item), Font = F.med, TextSize = 10.5, TextColor3 = locked and COL.dim or rgb(186, 220, 240), Position = UDim2.fromOffset(62, 26), Size = UDim2.new(1, -62 - 188, 0, 14), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 7 })
    local descL = label(card, { Text = itemDescription(item), Font = F.reg, TextSize = 10.5, TextColor3 = COL.muted, Position = UDim2.fromOffset(62, 41), Size = UDim2.new(1, -62 - 188, 0, 14), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 7 })
    local metaL = label(card, { Text = "", Font = F.med, TextSize = 10, TextColor3 = COL.dim, Position = UDim2.fromOffset(62, 58), Size = UDim2.new(1, -62 - 188, 0, 16), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 7 })
    local metaText = categoryOf(item) .. "  ·  " .. fmtDuration(deliverySeconds(item, 1)) .. " delivery  ·  " .. tostring(item.Id)

    local action = frame(card, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 0), Size = UDim2.fromOffset(180, 86), BackgroundTransparency = 1, ZIndex = 7 })
    local priceL = label(action, { Text = money(item.Price), Font = F.black, TextSize = 17, TextColor3 = locked and COL.dim or COL.text, Position = UDim2.fromOffset(0, 6), Size = UDim2.new(1, 0, 0, 22), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 8 })
    local hintL = label(action, { Text = "", Font = F.med, TextSize = 10, TextColor3 = COL.dim, Position = UDim2.fromOffset(0, 27), Size = UDim2.new(1, 0, 0, 14), TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })

    local selectBtn = button(action, { Position = UDim2.fromOffset(0, 48), Size = UDim2.fromOffset(180, 28), BackgroundColor3 = COL.card3, Text = "+ Select", Font = F.bold, TextSize = 12, TextColor3 = COL.text, ZIndex = 9 }, "+ Select")
    UI.stroke(selectBtn, COL.border2, 1, 0.2)

    local stepper = frame(action, { Position = UDim2.fromOffset(0, 48), Size = UDim2.fromOffset(180, 28), BackgroundTransparency = 1, Visible = false, ZIndex = 9 })
    local minus = button(stepper, { Position = UDim2.fromOffset(0, 0), Size = UDim2.fromOffset(28, 28), BackgroundColor3 = COL.card2, Text = "−", Font = F.bold, TextSize = 16, TextColor3 = COL.text, ZIndex = 10 }, "−")
    local qtyL = label(stepper, { Text = "1", Font = F.bold, TextSize = 13, TextColor3 = COL.text, Position = UDim2.fromOffset(30, 0), Size = UDim2.fromOffset(40, 28), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 10 })
    local plus = button(stepper, { Position = UDim2.fromOffset(72, 0), Size = UDim2.fromOffset(28, 28), BackgroundColor3 = COL.card2, Text = "+", Font = F.bold, TextSize = 16, TextColor3 = COL.text, ZIndex = 10 }, "+")
    local rm = button(stepper, { Position = UDim2.fromOffset(152, 0), Size = UDim2.fromOffset(28, 28), BackgroundColor3 = rgb(69, 26, 32), Text = "×", Font = F.bold, TextSize = 16, TextColor3 = COL.red, ZIndex = 10 }, "×")
    UI.stroke(minus, COL.border, 1, 0.3); UI.stroke(plus, COL.border, 1, 0.3); UI.stroke(rm, COL.red, 1, 0.55)

    local function refresh()
      local unlocked, lockReason = State.lockInfo(item)
      local locked = not unlocked
      local qty = State.selected[item.Id]
      local selected = qty ~= nil
      local cash = getCash()
      local livePrice = State.livePrice(item)
      local unitCost = roundMoney(livePrice)
      local lineCost = roundMoney(livePrice * (qty or 1))
      priceL.Text = money(livePrice)
      priceL.TextColor3 = locked and COL.dim or COL.text
      if locked then
        nameL.Text = item.Name
        nameL.TextColor3 = COL.dim
        specL.TextColor3 = COL.dim
        descL.Text = "Locked — " .. lockReason
        descL.TextColor3 = COL.amber
        hintL.Text = "Not unlocked"
        hintL.TextColor3 = COL.amber
        selectBtn.Text = "Locked"
        selectBtn.BackgroundColor3 = COL.card
        selectBtn.TextColor3 = COL.dim
        selectBtn.Active = false
        selectBtn.AutoButtonColor = false
        stepper.Visible = false
        selectBtn.Visible = true
        metaL.Text = metaText
        card.BackgroundColor3 = COL.card
        stroke.Color = COL.border
        stroke.Transparency = 0.25
        return
      end
      nameL.Text = item.Name
      nameL.TextColor3 = COL.text
      specL.TextColor3 = rgb(186, 220, 240)
      descL.Text = itemDescription(item)
      descL.TextColor3 = COL.muted
      metaL.Text = metaText
      selectBtn.Active = true
      selectBtn.AutoButtonColor = true
      if selected then
        card.BackgroundColor3 = rgb(20, 38, 58)
        stroke.Color = COL.accent
        stroke.Transparency = 0.1
        selectBtn.Visible = false
        stepper.Visible = true
        qtyL.Text = tostring(qty)
        minus.TextColor3 = qty <= 1 and COL.dim or COL.text
        plus.TextColor3 = qty >= maxQ and COL.dim or COL.text
        if cash < lineCost then
          hintL.Text = "Short " .. money(lineCost - cash)
          hintL.TextColor3 = COL.amber
        else
          hintL.Text = "In selection  ·  " .. money(lineCost)
          hintL.TextColor3 = COL.green
        end
      else
        card.BackgroundColor3 = COL.card
        stroke.Color = COL.border
        stroke.Transparency = 0.25
        selectBtn.Visible = true
        stepper.Visible = false
        selectBtn.Text = State.busyPurchase and "Locked (purchasing)" or "+ Select"
        if cash < unitCost then
          hintL.Text = "Short " .. money(unitCost - cash)
          hintL.TextColor3 = COL.amber
        else
          hintL.Text = "Unlocked  ·  " .. fmtDuration(deliverySeconds(item, 1)) .. " delivery"
          hintL.TextColor3 = COL.dim
        end
      end
    end

    selectBtn.Activated:Connect(function()
      local unlockedNow, reasonNow = State.lockInfo(item)
      if not unlockedNow then UI.toast(string.format("%s is locked: %s", item.Name, reasonNow), COL.amber); return end
      if State.busyPurchase then UI.toast("Purchase in progress — please wait", COL.amber); return end
      setSelected(item.Id, true, 1)
    end)
    plus.Activated:Connect(function()
      local q = State.selected[item.Id] or 1
      if q >= maxQ then UI.toast(string.format("Max %d per order at your premises tier", maxQ), COL.amber); return end
      setSelected(item.Id, true, q + 1)
    end)
    minus.Activated:Connect(function()
      local q = State.selected[item.Id] or 1
      if q <= 1 then return end
      setSelected(item.Id, true, q - 1)
    end)
    rm.Activated:Connect(function()
      setSelected(item.Id, false)
    end)

    State.shopRows[item.Id] = { refresh = refresh, item = item }
    refresh()
    return card
  end

  function State.rebuildShop()
    list:ClearAllChildren()
    UI.list(list, "v", 6)
    UI.pad(list, 2, 5, 8, 0)
    State.shopRows = {}
    local shown = 0
    for _, item in ipairs(ALL_ITEMS) do
      if isShown(item) then
        buildRow(item)
        shown = shown + 1
      end
    end
    if shown == 0 then
      local empty = label(list, { Text = "No components match your search / category.", Font = F.med, TextSize = 12, TextColor3 = COL.dim, Size = UDim2.new(1, -8, 0, 60), TextXAlignment = Enum.TextXAlignment.Center })
      empty.LayoutOrder = 1
    end
    shopCountLabel.Text = string.format("%d of %d items", shown, #ALL_ITEMS)
    list.CanvasPosition = Vector2.new(0, 0)
  end

  function State.refreshShopRows()
    for _, row in pairs(State.shopRows) do
      pcall(row.refresh)
    end
  end

  searchBox:GetPropertyChangedSignal("Text"):Connect(function()
    if State.shopSearch ~= searchBox.Text then
      State.shopSearch = searchBox.Text
      State.rebuildShop()
    end
  end)
  searchClear.Activated:Connect(function()
    searchBox.Text = ""
  end)

  function State.onSelectionChanged()
    State.refreshShopRows()
    if State.refreshSelected then State.refreshSelected() end
    if State.refreshMetrics then State.refreshMetrics() end
  end

  State.rebuildShop()
  State.log(string.format("Shop catalogue loaded: %d products across %d categories.", #ALL_ITEMS, #CATEGORY_ORDER - 1), "info")
end
-- Part 4: Selected Items card and purchase workflow
do
  local UI = State.UI
  local F = UI.F

  local frame, button, label = UI.frame, UI.button, UI.label  local selCard = State.selCard
  State.selected = State.selected or {}
  State.lastSpent = State.lastSpent or 0
  State.purchaseCount = State.purchaseCount or 0

  label(selCard, { Text = "SELECTED ITEMS", Font = F.bold, TextSize = 11, TextColor3 = COL.muted, Position = UDim2.fromOffset(14, 9), Size = UDim2.fromOffset(110, 16), ZIndex = 5 })
  local selSummary = label(selCard, { Text = "0 items", Font = F.med, TextSize = 10, TextColor3 = COL.dim, Position = UDim2.fromOffset(130, 9), Size = UDim2.fromOffset(150, 16), ZIndex = 5 })
  local clearSel = UI.button(selCard, { Position = UDim2.new(1, -58, 0, 6), Size = UDim2.fromOffset(48, 22), BackgroundColor3 = COL.card2, Text = "Clear", Font = F.med, TextSize = 10, TextColor3 = COL.muted, ZIndex = 5 }, "Clear")
  UI.divider(selCard, 33, 12)
  local selList = UI.scroll(selCard, { Name = "SelList", Position = UDim2.new(0, 8, 0, 38), Size = UDim2.new(1, -16, 0, 98), ZIndex = 5 })
  UI.list(selList, "v", 1)
  UI.pad(selList, 0, 3, 0, 2)

  local footTop = 140
  UI.divider(selCard, footTop, 12)
  label(selCard, { Text = "TOTAL PURCHASE COST", Font = F.bold, TextSize = 10, TextColor3 = COL.muted, Position = UDim2.fromOffset(14, 147), Size = UDim2.fromOffset(160, 14), ZIndex = 5 })
  local totalL = label(selCard, { Text = "$0", Font = F.black, TextSize = 18, TextColor3 = COL.text, Position = UDim2.new(1, -180, 0, 143), Size = UDim2.fromOffset(166, 22), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 5 })
  local cashAfterL = label(selCard, { Text = "Nothing selected", Font = F.med, TextSize = 10, TextColor3 = COL.dim, Position = UDim2.fromOffset(14, 166), Size = UDim2.new(1, -28, 0, 14), TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 5 })
  local buyBtn = UI.button(selCard, { Name = "BuyButton", Position = UDim2.fromOffset(12, 184), Size = UDim2.new(1, -24, 0, 36), BackgroundColor3 = COL.card2, Text = "Purchase Selected Items", Font = F.black, TextSize = 13, TextColor3 = COL.text, ZIndex = 6 }, "Purchase Selected Items")
  UI.buyBtn = buyBtn
  UI.selSummary = selSummary
  local buyStroke = UI.stroke(buyBtn, COL.border2, 1, 0.2)
  State.buyStroke = buyStroke

  local function drawEmpty()
    label(selList, { Text = "No items selected yet.", Font = F.bold, TextSize = 12, TextColor3 = COL.muted, Position = UDim2.fromOffset(0, 12), Size = UDim2.new(1, 0, 0, 18), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 6 })
    label(selList, { Text = "Pick components from the Shop tab. Nothing is bought until you press Purchase.", Font = F.reg, TextSize = 10, TextColor3 = COL.dim, Position = UDim2.fromOffset(0, 32), Size = UDim2.new(1, 0, 0, 28), TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 6 })
  end

  local function refreshFooter()
    local total, units, lines = State.selectedTotal()
    local cash = getCash()
    local shortfall = total - cash
    totalL.Text = money(total)
    selSummary.Text = string.format("%d line%s · %d unit%s", lines, lines == 1 and "" or "s", units, units == 1 and "" or "s")
    if State.busyPurchase then
      cashAfterL.Text = "Purchase in progress — do not close the game"
      cashAfterL.TextColor3 = COL.accent
      buyBtn.Text = "Purchasing..."
      buyBtn.BackgroundColor3 = COL.card3
      buyBtn.TextColor3 = COL.muted
      buyStroke.Color = COL.accent
      buyStroke.Transparency = 0.2
      totalL.TextColor3 = COL.text
    elseif lines == 0 then
      cashAfterL.Text = "Select items from the Shop tab to begin"
      cashAfterL.TextColor3 = COL.dim
      buyBtn.Text = "Purchase Selected Items"
      buyBtn.BackgroundColor3 = COL.card2
      buyBtn.TextColor3 = COL.dim
      buyStroke.Color = COL.border2
      buyStroke.Transparency = 0.3
      totalL.TextColor3 = COL.text
    elseif shortfall > 0 then
      cashAfterL.Text = "Insufficient cash — short " .. money(shortfall) .. " (cash " .. money(cash) .. ")"
      cashAfterL.TextColor3 = COL.amber
      buyBtn.Text = "Insufficient Cash — Short " .. money(shortfall)
      buyBtn.BackgroundColor3 = rgb(58, 42, 16)
      buyBtn.TextColor3 = COL.amber
      buyStroke.Color = COL.amber
      buyStroke.Transparency = 0.25
      totalL.TextColor3 = COL.amber
    else
      cashAfterL.Text = "Cash after purchase: " .. money(cash - total)
      cashAfterL.TextColor3 = COL.green
      buyBtn.Text = "Purchase Selected Items  ·  " .. money(total)
      buyBtn.BackgroundColor3 = rgb(21, 128, 61)
      buyBtn.TextColor3 = COL.text
      buyStroke.Color = COL.green
      buyStroke.Transparency = 0.15
      totalL.TextColor3 = COL.text
    end
  end

  local function refreshSelected()
    selList:ClearAllChildren()
    UI.list(selList, "v", 1)
    UI.pad(selList, 0, 3, 0, 2)
    local total, units, lines = State.selectedTotal()
    if lines == 0 then
      drawEmpty()
    else
      local ids, order = {}, 1
      for id in pairs(State.selected) do
        if PRODUCT_BY_ID[id] then ids[#ids + 1] = id end
      end
      table.sort(ids, function(a, b)
        local pa = State.livePrice(PRODUCT_BY_ID[a])
        local pb = State.livePrice(PRODUCT_BY_ID[b])
        if pa ~= pb then return pa < pb end
        return tostring(a) < tostring(b)
      end)
      for _, id in ipairs(ids) do
        local it = PRODUCT_BY_ID[id]
        local qty = State.selected[id] or 1
        local lineCost = State.lineCost(id, qty)
        local row = frame(selList, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28), LayoutOrder = order, ZIndex = 6 })
        order = order + 1
        label(row, { Text = it.Name, Font = F.med, TextSize = 11.5, TextColor3 = COL.text, Position = UDim2.fromOffset(3, 0), Size = UDim2.new(1, -152, 0, 28), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 7 })
        local costL = label(row, { Text = money(lineCost), Font = F.bold, TextSize = 11.5, TextColor3 = (getCash() < lineCost) and COL.amber or COL.green, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -146, 0, 0), Size = UDim2.fromOffset(72, 28), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 7 })
        local function miniBtn(xOff, text, textColor, bg)
          local b = UI.button(row, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, xOff, 0, 3), Size = UDim2.fromOffset(22, 22), BackgroundColor3 = bg or COL.card2, Text = text, Font = F.bold, TextSize = 13, TextColor3 = textColor or COL.text, ZIndex = 8 }, text)
          return b
        end
        local rm = miniBtn(-2, "×", COL.red, rgb(69, 26, 32))
        local plus = miniBtn(-26, "+", COL.text, COL.card2)
        label(row, { Text = tostring(qty), Font = F.bold, TextSize = 11.5, TextColor3 = COL.text, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -50, 0, 0), Size = UDim2.fromOffset(22, 28), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 7 })
        local minus = miniBtn(-72, "−", qty <= 1 and COL.dim or COL.text, COL.card2)
        rm.Activated:Connect(function()
          if State.busyPurchase then return end
          State.selected[id] = nil
          State.onSelectionChanged()
        end)
        plus.Activated:Connect(function()
          if State.busyPurchase then return end
          local mq = State.maxQty()
          local cur = State.selected[id] or 1
          if cur >= mq then UI.toast(string.format("Max %d per order at your current premises tier", mq), COL.amber); return end
          State.selected[id] = cur + 1
          State.onSelectionChanged()
        end)
        minus.Activated:Connect(function()
          if State.busyPurchase then return end
          local cur = State.selected[id] or 1
          if cur <= 1 then return end
          State.selected[id] = cur - 1
          State.onSelectionChanged()
        end)
      end
    end
    refreshFooter()
  end
  State.refreshSelected = refreshSelected
  State.refreshSelectedFooter = refreshFooter

  clearSel.Activated:Connect(function()
    if State.busyPurchase then UI.toast("Purchase in progress — please wait", COL.amber); return end
    if next(State.selected) == nil then return end
    State.selected = {}
    State.onSelectionChanged()
    State.log("Selection cleared. Nothing was purchased.", "info")
  end)

  local function orderCounts(orders)
    local counts = {}
    for _, o in ipairs(orders or {}) do
      if type(o) == "table" then
        local k = tostring(o.Id) .. "|" .. tostring(o.Count) .. "|" .. tostring(o.At) .. "|" .. tostring(o.Placed)
        counts[k] = (counts[k] or 0) + 1
      end
    end
    return counts
  end
  local function findNewOrder(beforeCounts, orders, productId)
    for _, o in ipairs(orders or {}) do
      if type(o) == "table" then
        local k = tostring(o.Id) .. "|" .. tostring(o.Count) .. "|" .. tostring(o.At) .. "|" .. tostring(o.Placed)
        if (beforeCounts[k] or 0) > 0 then
          beforeCounts[k] = beforeCounts[k] - 1
        elseif o.Id == productId then
          return o
        end
      end
    end
    return nil
  end

  -- Pure preflight shared by purchaseSelected and verification.
  -- sel: optional id->qty map (defaults to State.selected); cashOverride: optional number.
  -- Returns ok, total, units, lines, reason, cash, lineResults.
  function State.preflightSelected(sel, cashOverride)
    sel = sel or State.selected or {}
    local ids = {}
    for id, qty in pairs(sel) do
      if PRODUCT_BY_ID[id] then
        ids[#ids + 1] = { id = id, qty = math.max(1, math.floor(tonumber(qty) or 1)) }
      end
    end
    table.sort(ids, function(a, b)
      local pa = State.livePrice(PRODUCT_BY_ID[a.id])
      local pb = State.livePrice(PRODUCT_BY_ID[b.id])
      if pa ~= pb then return pa < pb end
      return tostring(a.id) < tostring(b.id)
    end)
    local cash = tonumber(cashOverride)
    if cash == nil then cash = getCash() end -- read the authoritative Replica balance fresh
    local d = getData()
    local orders = (d and d.Economy and d.Economy.Orders) or {}
    -- Match the authoritative server Monitor context: Pending is #orders (all active orders entries).
    local pending = #orders
    local ctx = unlockContext()
    ctx.Pending = pending
    local total, units = 0, 0
    local results = {}
    for idx, line in ipairs(ids) do
      local it = PRODUCT_BY_ID[line.id]
      -- Each line is checked against the cash and pending orders left after earlier lines.
      ctx.Cash = cash - total
      ctx.Pending = pending + (idx - 1)
      local okc, can, a, b = pcall(Economy.CanBuy, line.id, line.qty, ctx)
      local lineTotal = tonumber(a)
      if okc and can == true then
        -- CanBuy's second return value is already Economy.Round(price * qty): the line total.
        if lineTotal == nil then lineTotal = State.lineCost(line.id, line.qty) end
        total = State.roundMoney(total + lineTotal)
        units = units + line.qty
        results[#results + 1] = { id = line.id, name = it.Name, qty = line.qty, ok = true, lineTotal = lineTotal, unitPrice = State.livePrice(it) }
        if cash < total then
          local short = State.roundMoney(total - cash)
          return false, total, units, line.id, "Insufficient cash — short " .. money(short), cash, results
        end
      else
        local code = okc and type(a) == "string" and a or nil
        local reason
        if not okc then
          reason = "preflight error: " .. tostring(can)
        elseif type(b) == "string" and b ~= "" then
          reason = b
        elseif type(a) == "string" and a ~= "" then
          reason = a
        else
          reason = "not available"
        end
        if code == "CantAfford" then
          local need = State.roundMoney(total + State.lineCost(line.id, line.qty))
          local short = State.roundMoney(math.max(0, need - cash))
          results[#results + 1] = { id = line.id, name = it.Name, qty = line.qty, ok = false, reason = "Insufficient funds" }
          return false, need, units + line.qty, line.id, "Insufficient cash — short " .. money(short), cash, results
        end
        results[#results + 1] = { id = line.id, name = it.Name, qty = line.qty, ok = false, reason = reason }
        return false, total, units, line.id, reason, cash, results
      end
    end
    if cash < total then
      return false, total, units, nil, "Insufficient cash — short " .. money(State.roundMoney(total - cash)), cash, results
    end
    return true, total, units, ids, nil, cash, results
  end

  function State.purchaseSelected()
    if State.busyPurchase then UI.toast("Purchase already in progress — please wait", COL.amber); return end
    local any = false
    for id in pairs(State.selected) do if PRODUCT_BY_ID[id] then any = true break end end
    if not any then
      UI.toast("Select at least one item in the Shop tab first", COL.amber)
      return
    end

    -- Preflight against live game rules and a freshly-read balance: all-or-nothing, never partial spend.
    local okPre, total, units, ids, reason, cash = State.preflightSelected()
    if not okPre then
      if type(ids) == "string" and PRODUCT_BY_ID[ids] then
        local blockedId = ids
        local nm = PRODUCT_BY_ID[blockedId] and PRODUCT_BY_ID[blockedId].Name or tostring(blockedId)
        local isCash = type(reason) == "string" and (reason:find("Insufficient cash", 1, true) or reason:find("CantAfford", 1, true) or reason:find("cash", 1, true))
        if isCash then
          State.log(string.format("Purchase blocked: total %s exceeds cash %s (short %s).", money(total), money(cash), money(math.max(0, total - cash))), "error")
          UI.toast(string.format("Insufficient cash — short %s", money(math.max(0, total - cash))), COL.red)
        else
          State.log(string.format("Purchase blocked before ordering: %s — %s", nm, tostring(reason)), "error")
          UI.toast(string.format("Cannot buy %s: %s", nm, tostring(reason)), COL.red)
        end
      else
        State.log(string.format("Purchase blocked: %s", tostring(reason)), "error")
        UI.toast(tostring(reason), COL.red)
      end
      State.refreshSelectedFooter()
      return
    end
    if not ids or #ids == 0 then
      UI.toast("Select at least one item in the Shop tab first", COL.amber)
      return
    end

    State.busyPurchase = true
    State.purchaseCount = State.purchaseCount + 1
    local batchId = State.purchaseCount
    State.log(string.format("Purchase #%d started: %d line(s), %d unit(s), total %s. Cash before: %s.", batchId, #ids, units, money(total), money(cash)), "action")
    UI.toast("Placing order — please wait...", COL.accent)
    State.onSelectionChanged()

    task.spawn(function()
      local boughtLines, failedLines, spent, boughtUnits = 0, 0, 0, 0
      for idx, line in ipairs(ids) do
        local it = PRODUCT_BY_ID[line.id]
        if not it then
          failedLines = failedLines + 1
        else
          local d0 = getData()
          local beforeOrders = orderCounts(d0 and d0.Economy and d0.Economy.Orders)
          local cashBefore = getCash()
          local ok, res, a, b = pcall(function() return SHOP_RF:InvokeServer("Buy", line.id, line.qty) end)
          local success = ok and res == true
          task.wait(0.2)
          local d1 = getData()
          local afterOrders = (d1 and d1.Economy and d1.Economy.Orders) or {}
          local cashAfter = getCash()
          if success then
            local newEntry = findNewOrder(beforeOrders, afterOrders, line.id)
            if State.registerPurchaseLine then
              pcall(State.registerPurchaseLine, it, line.qty, a, newEntry, batchId, cashBefore, cashAfter)
            end
            State.selected[line.id] = nil
            boughtLines = boughtLines + 1
            boughtUnits = boughtUnits + line.qty
            local lineCost = State.roundMoney(State.livePrice(it) * line.qty)
            spent = spent + lineCost
            local at = newEntry and tonumber(newEntry.At) or (type(a) == "table" and tonumber(a.At)) or nil
            local eta = at and math.max(0, at - serverNow()) or deliverySeconds(it, line.qty)
            State.log(string.format("Purchased %s ×%d for %s — %s  (ETA %s).", it.Name, line.qty, money(lineCost), success and "order accepted" or "", fmtDuration(eta)), "ok")
          else
            failedLines = failedLines + 1
            local reason
            if not ok then
              reason = "request error: " .. tostring(res)
            else
              reason = (type(b) == "string" and b ~= "" and b) or (type(a) == "string" and a) or (type(a) == "table" and (a.Text or a.Message or a.Reason)) or (res ~= true and "declined by server") or "unknown failure"
            end
            State.log(string.format("Purchase FAILED: %s ×%d — %s", it.Name, line.qty, tostring(reason)), "error")
          end
        end
        State.refreshSelectedFooter()
        State.refreshShopRows()
        task.wait(0.05)
      end
      State.busyPurchase = false
      State.lastSpent = (State.lastSpent or 0) + spent
      if failedLines == 0 and boughtLines > 0 then
        local msg = string.format("Order placed: %d line(s), %d unit(s), spent %s. Tracking delivery...", boughtLines, boughtUnits, money(spent))
        State.log(msg, "ok")
        UI.toast(msg, COL.green)
      elseif boughtLines > 0 then
        local msg = string.format("%d line(s) purchased (%s), %d failed — see Activity Log.", boughtLines, money(spent), failedLines)
        State.log(msg, "warn")
        UI.toast(msg, COL.amber)
      elseif failedLines > 0 then
        UI.toast("Purchase failed — nothing was spent. See Activity Log.", COL.red)
      end
      State.onSelectionChanged()
      if State.scanNow then pcall(State.scanNow) end
    end)
  end

  buyBtn.Activated:Connect(function()
    State.purchaseSelected()
  end)

  refreshSelected()
end
-- Part 5a-1: tracking state, lines, machine helpers
do
  local NOW = function() return serverNow() end
  State.tracked = State.tracked or {}
  State.trackedByKey = State.trackedByKey or {}
  State.trackedByLiveKey = State.trackedByLiveKey or {}
  State.boxes = State.boxes or {}
  State.boxList = State.boxList or {}
  State.knownBoxUids = State.knownBoxUids or {}
  State.items = State.items or {}
  State.itemOrder = State.itemOrder or {}
  State.counts = State.counts or { ordered = 0, delivered = 0, boxesOpened = 0, installed = 0 }
  State.machineCache = State.machineCache or {}
  State.seatedCache = State.seatedCache or {}
  State.baseline = State.baseline or { objects = {}, cables = {}, boxes = {} }
  State.lineSeq = State.lineSeq or 0
  State.deliveryEvents = State.deliveryEvents or {}
  if State.autoOpen == nil then State.autoOpen = true end
  if State.autoInstall == nil then State.autoInstall = true end
  if State.autoWire == nil then State.autoWire = true end
  State.pageDirty = State.pageDirty or {}

  State.SEATABLE_KINDS = { Cpu = true, Motherboard = true, Gpu = true, Ram = true, Cooler = true, Psu = true, Storage = true, Fan = true, Case = true, Cable = true }
  State.STATUS_RANK = { Ordered = 1, ["In Transit"] = 2, Delivered = 3, ["Ready to Unpack"] = 4, Unpacked = 5, Installed = 6 }
  local RANK = State.STATUS_RANK
  function State.isInstallableKind(kind) return State.SEATABLE_KINDS[kind] == true end

  function State.newLine(fields)
    State.lineSeq = State.lineSeq + 1
    local line = fields or {}
    line.key = line.key or ("L" .. tostring(State.lineSeq))
    line.itemUids = line.itemUids or {}
    line.unpackedUnits = line.unpackedUnits or 0
    line.installedUnits = line.installedUnits or 0
    line.qty = tonumber(line.qty) or 1
    line.status = line.status or "Ordered"
    line.statusAt = line.statusAt or NOW()
    State.tracked[#State.tracked + 1] = line
    State.trackedByKey[line.key] = line
    return line
  end

  function State.raiseLine(line, status)
    if not line then return false end
    local cur = RANK[line.status] or 0
    if (RANK[status] or 0) > cur then
      local now = NOW()
      line.status = status
      line.statusAt = now
      if status == "Delivered" then
        line.deliveredAt = line.deliveredAt or now
      elseif status == "Ready to Unpack" then
        line.deliveredAt = line.deliveredAt or now
        line.readyAt = line.readyAt or now
      elseif status == "Unpacked" then
        line.unpackedAt = line.unpackedAt or now
      elseif status == "Installed" then
        line.installedAt = now
      end
      State.pageDirty.Deliveries = true
      State.pageDirty.Inventory = true
      State.pageDirty.Assembly = true
      return true
    end
    return false
  end

  function State.liveKeyOf(o)
    return tostring(o.Id) .. "|" .. tostring(o.Count) .. "|" .. tostring(o.At) .. "|" .. tostring(o.Placed)
  end

  -- ===== Machine helpers =====
  function State.parseMachine(json)
    if type(json) ~= "string" or #json < 2 then return nil end
    if State.machineCache[json] then return State.machineCache[json] end
    local ok, parsed = pcall(function() return HttpService:JSONDecode(json) end)
    if ok and type(parsed) == "table" and type(parsed.Case) == "table" then
      State.machineCache[json] = parsed
      return parsed
    end
    return nil
  end

  function State.seatedMap(m)
    if not m or not m.parsed then return {} end
    local key = m.json or tostring(m.uid)
    if State.seatedCache[key] then return State.seatedCache[key] end
    local map = {}
    local function walk(part, path)
      if type(part.Sockets) ~= "table" then return end
      for k, child in pairs(part.Sockets) do
        if type(child) == "table" then
          local p = (path == "") and tostring(k) or (path .. "/" .. tostring(k))
          if type(child.Uid) == "string" then
            map[child.Uid] = { path = p, machineUid = m.uid, machineTitle = m.title }
          end
          walk(child, p)
        end
      end
    end
    walk(m.parsed.Case, "")
    State.seatedCache[key] = map
    return map
  end

  function State.getMachines(lot)
    local result = {}
    lot = lot or State.lot or getOwnLot()
    if not lot or not lot:FindFirstChild("Objects") then return result end
    for _, obj in ipairs(lot.Objects:GetChildren()) do
      if (obj:IsA("Model") or obj:IsA("Part")) and obj:GetAttribute("Kind") == "Case" then
        local owner = obj:GetAttribute("Owner")
        if owner == nil or owner == MY_UID then
          local json = obj:GetAttribute("MachineJson")
          if type(json) == "string" and #json > 2 then
            local parsed = State.parseMachine(json)
            if parsed then
              local uid = obj:GetAttribute("Uid") or obj.Name
              local m = {
                uid = uid, obj = obj, json = json, parsed = parsed,
                title = obj:GetAttribute("Title") or "Rig",
                running = obj:GetAttribute("Running") == true,
                need = obj:GetAttribute("Need") or "",
                compute = tonumber(obj:GetAttribute("ComputeTF")) or 0,
                temp = obj:GetAttribute("TempC"),
                heat = obj:GetAttribute("Heat"),
                throttle = obj:GetAttribute("Throttle"),
                blink = obj:GetAttribute("Blink"),
                class = parsed.Class,
              }
              local sm = State.seatedMap(m)
              local n = 0
              for _ in pairs(sm) do n = n + 1 end
              m.seatedCount = n
              m.seated = sm
              result[#result + 1] = m
            end
          end
        end
      end
    end
    table.sort(result, function(a, b)
      if a.seatedCount ~= b.seatedCount then return a.seatedCount > b.seatedCount end
      return tostring(a.uid) < tostring(b.uid)
    end)
    return result
  end

  function State.getMachineByUid(uid, lot)
    for _, m in ipairs(State.getMachines(lot)) do
      if m.uid == uid then return m end
    end
    return nil
  end

  function State.findSeat(parsed, partId)
    if not parsed or type(partId) ~= "string" then return nil, "UnknownPart" end
    local reason = nil
    local ok, path, why = pcall(Machine.FindSocket, parsed, partId)
    if ok and type(path) == "string" then
      local ok2, can, why2 = pcall(Machine.CanSeat, parsed, path, partId)
      if ok2 and can == true then return path end
      reason = why2
    else
      reason = why
    end
    local okS, socks = pcall(Machine.Sockets, parsed)
    if okS and type(socks) == "table" then
      for _, s in ipairs(socks) do
        if s.Part == nil then
          local ok2, can, why2 = pcall(Machine.CanSeat, parsed, s.Path, partId)
          if ok2 and can == true then return s.Path end
          if not reason and type(why2) == "string" then reason = why2 end
        end
      end
    end
    return nil, reason
  end

  function State.findTargetForPart(partId, kind)
    local machines = State.getMachines()
    local lastWhy = nil
    for _, m in ipairs(machines) do
      local path, why = State.findSeat(m.parsed, partId)
      if path then return { machine = m, path = path }, nil end
      if why then lastWhy = why end
    end
    return nil, lastWhy or (#machines == 0 and "NoC rigs on lot" or "NoFreeSlot")
  end

  State.partNameCache = State.partNameCache or {}
  function State.resolvePartName(partId, kind)
    local key = tostring(partId) .. "|" .. tostring(kind)
    local cached = State.partNameCache[key]
    if cached then return cached end
    local name = nil
    if type(partId) == "string" then
      local prod = PRODUCT_BY_ID[partId]
      if prod and prod.Name then name = prod.Name end
      if not name then
        local ok, row = pcall(Machine.Part, partId)
        if ok and type(row) == "table" and type(row.Name) == "string" then name = row.Name end
      end
      if not name then
        local okE, it = pcall(Economy.Item, partId)
        if okE and type(it) == "table" and type(it.Name) == "string" then name = it.Name end
      end
      if not name then
        local okC, Cab = pcall(require, RS.Balancing.Core.Cables)
        if okC and type(Cab) == "table" then
          local row = (Cab.Cables and Cab.Cables[partId]) or (Cab.Devices and Cab.Devices[partId])
          if type(row) == "table" and type(row.Name) == "string" then name = row.Name end
        end
      end
    end
    if not name then
      local prod = PRODUCT_BY_ID[partId or ""]
      name = (prod and prod.Name) or tostring(kind or partId or "Component")
    end
    State.partNameCache[key] = name
    return name
  end

  function State.findPartByUid(uid)
    if not uid then return nil end
    local lot = State.lot or getOwnLot()
    if not lot then return nil end
    local objs = lot:FindFirstChild("Objects")
    if objs then
      for _, o in ipairs(objs:GetChildren()) do
        if o:GetAttribute("Uid") == uid or o.Name == uid then return o end
      end
    end
    local cables = lot:FindFirstChild("Cables")
    if cables then
      for _, c in ipairs(cables:GetChildren()) do
        if c:GetAttribute("Uid") == uid or c.Name == uid then return c end
        for _, ch in ipairs(c:GetChildren()) do
          if ch:GetAttribute("Uid") == uid then return ch end
        end
      end
    end
    local char = LP.Character
    if char then
      for _, d in ipairs(char:GetDescendants()) do
        if d:GetAttribute("Uid") == uid then return d end
      end
    end
    local ok, tagged = pcall(function() return CollectionService:GetTagged("Part") end)
    if ok and type(tagged) == "table" then
      for _, o in ipairs(tagged) do
        if o:GetAttribute("Uid") == uid and o:GetAttribute("Owner") == MY_UID then return o end
      end
    end
    return nil
  end

  function State.objectPosition(obj)
    if not obj or not obj.Parent then return nil end
    local ok, pos = pcall(function()
      if obj:IsA("Model") then
        local root = obj:FindFirstChild("Root") or obj.PrimaryPart
        if root and root:IsA("BasePart") then return root.Position end
        local ok2, cf = pcall(function() return obj:GetPivot() end)
        if ok2 and typeof(cf) == "CFrame" then return cf.Position end
        local bb = obj:GetBoundingBox()
        return bb.Position
      elseif obj:IsA("BasePart") then
        return obj.Position
      end
      return nil
    end)
    if ok and typeof(pos) == "Vector3" then return pos end
    return nil
  end

  function State.usedPorts(lot)
    local used = {}
    lot = lot or State.lot or getOwnLot()
    if not lot or not lot:FindFirstChild("Cables") then return used end
    for _, c in ipairs(lot.Cables:GetChildren()) do
      for _, d in ipairs(c:GetDescendants()) do
        if d:GetAttribute("Intent") == "PowerIntent" and d:GetAttribute("State") == "Plugged" then
          local port = d:GetAttribute("Port")
          if type(port) == "string" then used[port] = d:GetAttribute("Uid") or d.Name end
        end
      end
    end
    return used
  end

end
-- Part 5a-2: order reconciliation, box detection, box-opened processing
do
  local NOW = function() return serverNow() end
  local RANK = State.STATUS_RANK

  function State.reconcileOrders(d, now)
    local orders = (d and d.Economy and d.Economy.Orders) or {}
    local live = {}
    for _, o in ipairs(orders) do
      if type(o) == "table" and o.Id then live[#live + 1] = o end
    end
    local seen = {}
    for _, o in ipairs(live) do
      local k = State.liveKeyOf(o)
      local line = State.trackedByLiveKey[k]
      if not line then
        local best, bestDiff = nil, math.huge
        for _, l in ipairs(State.tracked) do
          if (not l.live) and l.deliveredAt == nil and l.orderDeliveredAt == nil and (not l.liveKey) and l.source == "session" and l.productId == o.Id and l.qty == (tonumber(o.Count) or 1) then
            local diff = math.abs((tonumber(l.at) or 0) - (tonumber(o.At) or 0))
            if diff < bestDiff and diff <= 10 then best = l; bestDiff = diff end
          end
        end
        if best then
          line = best
        else
          local it = PRODUCT_BY_ID[o.Id]
          local qty = tonumber(o.Count) or 1
          local at = tonumber(o.At) or now
          line = State.newLine({
            source = "existing", productId = o.Id, name = shortName(o.Id),
            kind = it and it.Kind or nil, qty = qty,
            placedAt = tonumber(o.Placed) or (at - deliverySeconds(it, qty)),
            at = at, wait = o.Wait, status = "Ordered", live = false,
          })
          State.log(string.format("Active order detected: %s ×%d — tracking delivery.", tostring(line.name), qty), "info")
        end
        line.liveKey = k
        line.live = true
        State.trackedByLiveKey[k] = line
      end
      seen[k] = true
      line.live = true
      line.at = tonumber(o.At) or line.at
      line.placedAt = tonumber(o.Placed) or line.placedAt
      line.wait = o.Wait
      if o.OrderId ~= nil then line.orderId = tostring(o.OrderId) end
      if o.Order ~= nil then line.orderId = tostring(o.Order) end
      if o.Seq ~= nil then line.orderId = tostring(o.Seq) end
      local at = tonumber(line.at) or now
      if now < at then
        if line.status == "Ordered" then
          State.raiseLine(line, "In Transit")
          State.log(string.format("In transit: %s ×%d — ETA %s.", tostring(line.name), line.qty, fmtDuration(at - now)), "info")
        end
      else
        local w = line.wait
        if w == "Dock" or w == "Floor" or w == "Site" then
          -- still waiting for staging space / dock; stays In Transit
        elseif (RANK[line.status] or 0) < RANK["Ready to Unpack"] then
          State.raiseLine(line, "Ready to Unpack")
          State.log(string.format("Arriving at your lot: %s ×%d — locating delivered box...", tostring(line.name), line.qty), "deliver")
        end
      end
    end
    for _, line in ipairs(State.tracked) do
      if line.live and (not line.liveKey or not seen[line.liveKey]) then
        line.live = false
        if line.liveKey and State.trackedByLiveKey[line.liveKey] == line then
          State.trackedByLiveKey[line.liveKey] = nil
        end
        line.liveKey = nil
        if not line.orderDeliveredAt then
          line.orderDeliveredAt = now
          if (RANK[line.status] or 0) < RANK["Delivered"] then
            State.raiseLine(line, "Delivered")
            State.log(string.format("Delivered: %s ×%d — order left transit, scanning for box.", tostring(line.name), line.qty), "deliver")
          end
        end
      end
    end
  end

  function State.findLineForBox(box)
    local best, bestScore = nil, nil
    local now = NOW()
    for _, line in ipairs(State.tracked) do
      local r = RANK[line.status] or 1
      local boxCount = line.boxCount or 0
      local boxRoom = boxCount < (line.qty or 1)
      local room = (#line.itemUids < (line.qty or 1)) or ((line.qty or 1) > 1 and boxRoom)
      local compatible = boxRoom and ((r >= RANK["Delivered"] and r < RANK["Installed"] and room) or (r == RANK["In Transit"] and (tonumber(line.at) or now) <= now and boxRoom and room))
      if compatible then
        if true then
          local s = 0
          if boxCount == 0 then s = s + 100 end
          if r == RANK["Delivered"] or r == RANK["In Transit"] then s = s + 40 elseif r == RANK["Ready to Unpack"] then s = s + 30 else s = s + 5 end
          if box.productId and (line.productId == box.productId or line.productId == box.partId) then s = s + 60 end
          s = s - math.min(line.at or now, now) * 0.0000001
          if not bestScore or s > bestScore then best = line; bestScore = s end
        end
      end
    end
    if best and bestScore and bestScore >= 20 then return best end
    return nil
  end

  function State.scanBoxes(lot, now)
    if not lot then return end
    local found = {}
    for _, obj in ipairs(lot:GetDescendants()) do
      if obj:IsA("Model") or obj:IsA("BasePart") then
        if obj:GetAttribute("Kind") == "Box" and obj:GetAttribute("Open") ~= true then
          local owner = obj:GetAttribute("Owner")
          local uid = obj:GetAttribute("Uid") or obj.Name
          if owner == MY_UID and not State.knownBoxUids[uid] and not State.baseline.boxes[uid] then
            found[uid] = obj
          end
        end
      end
    end
    for uid, obj in pairs(found) do
      State.knownBoxUids[uid] = true
      local attrs = {}
      for k, v in pairs(obj:GetAttributes()) do
        if type(v) == "string" or type(v) == "number" or type(v) == "boolean" then attrs[k] = v end
      end
      local hint = nil
      for _, k in ipairs({ "Contains", "Content", "ItemId", "ProductId", "Sells", "PartId" }) do
        local v = attrs[k]
        if type(v) == "string" and PRODUCT_BY_ID[v] then hint = v; break end
      end
      local box = {
        uid = uid, obj = obj, firstSeen = now, status = "Ready to Unpack",
        productId = hint, qty = math.max(1, math.floor(tonumber(attrs.Count) or 1)),
        attrs = attrs, failCount = 0, nextTry = 0, lineKey = nil,
      }
      local line = State.findLineForBox(box)
      local label
      if line then
        box.lineKey = line.key
        box.productId = box.productId or line.productId
        local boxUnits = math.max(1, math.floor(tonumber(attrs.Count) or 1))
        box.qty = math.min(boxUnits, math.max(1, (line.qty or 1) - (line.boxCount or 0)))
        line.boxUid = line.boxUid or uid
        line.boxUids = line.boxUids or {}
        line.boxUids[#line.boxUids + 1] = uid
        line.boxCount = math.min((line.qty or 1), (line.boxCount or 0) + box.qty)
        line.orderDeliveredAt = line.orderDeliveredAt or now
        if (RANK[line.status] or 0) < RANK["Delivered"] then
          State.raiseLine(line, "Delivered")
          State.log(string.format("Delivered: %s ×%d.", tostring(line.name), line.qty), "deliver")
        end
        State.raiseLine(line, "Ready to Unpack")
        label = string.format("%s ×%d" , tostring(line.name), line.qty or 1)
      else
        local pid = box.productId or "Unknown"
        local it = PRODUCT_BY_ID[pid]
        line = State.newLine({ source = "box", productId = pid, name = shortName(pid), kind = it and it.Kind or nil, qty = box.qty, placedAt = now, at = now, status = "Ready to Unpack", deliveredAt = now, readyAt = now, boxUid = uid, boxUids = { uid }, boxCount = box.qty })
        box.lineKey = line.key
        label = string.format("%s ×%d", tostring(line.name), line.qty)
      end
      State.boxes[uid] = box
      State.boxList[#State.boxList + 1] = box
      State.log(string.format("Box detected on your lot: %s (%s) — %s. Ready to Unpack.", label, tostring(uid), "Contents: " .. tostring(attrs.Contains or attrs.Content or attrs.PartId or "?")), "deliver")
      State.pageDirty.Deliveries = true
      State.pageDirty.Inventory = true
      State.pageDirty.Assembly = true
    end
  end

  function State.onBoxOpened(box)
    if not box or box.processed then return end
    box.processed = true
    box.status = "Opened"
    box.openedAt = NOW()
    State.counts.boxesOpened = (State.counts.boxesOpened or 0) + 1
    local line = box.lineKey and State.trackedByKey[box.lineKey] or nil
    if line then
      line.deliveredAt = line.deliveredAt or box.openedAt
      line.orderDeliveredAt = line.orderDeliveredAt or box.openedAt
      State.raiseLine(line, "Delivered")
    end
    local nm = (line and line.name) or shortName(box.productId or "?")
    State.log(string.format("Box opened ✓ %s (%s) — verified Open=true. Identifying contents...", tostring(nm), tostring(box.uid)), "ok")
    State.pageDirty.Inventory = true
    State.pageDirty.Deliveries = true
    State.pageDirty.Assembly = true
    local lineKey = box.lineKey
    pcall(State.scanLoose, lineKey)
    for _, d in ipairs({ 0.35, 0.8, 1.4 }) do
      task.delay(d, function()
        if State.root and State.root.Parent then
          local ok, err = pcall(State.scanLoose, lineKey)
          if not ok then State.log("Post-open scan error: " .. tostring(err), "error") end
        end
      end)
    end
    task.delay(1.9, function()
      if line and #line.itemUids == 0 then
        State.log(string.format("Box %s is open, but no loose components were detected automatically yet. If items arrived as a container/pack, check the Inventory tab or open the box manually.", tostring(box.uid)), "warn")
      end
    end)
  end
end
-- Part 5a-3: loose item discovery, line progress, install marking, purchase registration
do
  local NOW = function() return serverNow() end
  local RANK = State.STATUS_RANK

  function State.findLineForLooseItem(item, preferLineKey, boxUid)
    local best, bestScore = nil, nil
    local curBoxUid = boxUid
    if not curBoxUid and preferLineKey and State.trackedByKey[preferLineKey] then
      curBoxUid = State.trackedByKey[preferLineKey].boxUid
    end
    for _, line in ipairs(State.tracked) do
      local r = RANK[line.status] or 1
      local room = #line.itemUids < (line.qty or 1)
      if room and r >= RANK["Delivered"] and r < RANK["Installed"] then
        local isPrefer = (line.key == preferLineKey)
        local isBoxMatch = curBoxUid ~= nil and line.boxUid == curBoxUid
        local pidMatch = (line.productId == item.productId) or (line.productId == item.partId)
        local unknownPid = (line.productId == nil) or (line.productId == "Unknown") or (PRODUCT_BY_ID[line.productId] == nil)
        if isPrefer or isBoxMatch or pidMatch or unknownPid then
          local s = 0
          if isPrefer then s = s + 100 end
          if isBoxMatch then s = s + 80 end
          if pidMatch then s = s + 60 end
          if unknownPid then s = s + 20 end
          if line.live then s = s - 5 end
          if not bestScore or s > bestScore then best = line; bestScore = s end
        end
      end
    end
    if best and bestScore and bestScore >= 15 then return best end
    return nil
  end

  function State.updateLineProgress(line)
    if not line then return end
    local now = NOW()
    local total = line.qty or 1
    local linked = #line.itemUids
    local installedN, storedN = 0, 0
    for _, uid in ipairs(line.itemUids) do
      local it = State.items[uid]
      if it then
        if it.status == "Installed" then installedN = installedN + 1
        elseif it.status == "Stored" then storedN = storedN + 1 end
      end
    end
    local changed = false
    if installedN > (line.installedUnits or 0) then line.installedUnits = installedN; changed = true end
    if linked > (line.unpackedUnits or 0) then line.unpackedUnits = linked; changed = true end
    if linked > 0 and (RANK[line.status] or 0) < RANK["Unpacked"] then
      State.raiseLine(line, "Unpacked")
      line.unpackedAt = line.unpackedAt or now
      changed = true
      State.log(string.format("Unpacked: %s ×%d — %d of %d component(s) identified.", tostring(line.name), total, linked, total), "ok")
    end
    if linked >= total and installedN + storedN >= total then
      line.complete = true
      if (RANK[line.status] or 0) < RANK["Installed"] then
        State.raiseLine(line, "Installed")
        line.installedAt = now
        changed = true
        if installedN > 0 then
          State.log(string.format("Complete ✓ %s ×%d installed and verified.", tostring(line.name), total), "ok")
        else
          State.log(string.format("Complete ✓ %s ×%d unpacked and stored in inventory.", tostring(line.name), total), "ok")
        end
      end
    end
    if changed then
      State.pageDirty.Deliveries = true
      State.pageDirty.Inventory = true
      State.pageDirty.Assembly = true
    end
  end

  function State.markInstalled(item, machine, path, how)
    if not item or item.status == "Installed" then return end
    local now = NOW()
    item.status = "Installed"
    item.installedAt = now
    item.installedHow = how or "verified"
    item.attempts = 0
    if machine then
      item.machineUid = machine.uid
      item.machineTitle = machine.title
    end
    if path then item.socketPath = path end
    State.counts.installed = (State.counts.installed or 0) + 1
    if item.kind == "Case" then
      State.log(string.format("Rig deployed ✓ %s (%s) — ready for components.", tostring(item.machineTitle or item.name), tostring(item.uid)), "ok")
    elseif item.kind == "Cable" then
      State.log(string.format("Cable installed ✓ %s (%s) — %s.", item.name, tostring(item.uid), tostring(how or "connected")), "ok")
    else
      State.log(string.format("Installed ✓ %s (%s) → %s%s — %s.", item.name, tostring(item.uid), tostring(machine and machine.title or "rig"), path and (" at " .. path) or "", tostring(how or "verified")), "ok")
    end
    local line = item.lineKey and State.trackedByKey[item.lineKey] or nil
    if line then State.updateLineProgress(line) end
    State.pageDirty.Inventory = true
    State.pageDirty.Deliveries = true
    State.pageDirty.Assembly = true
  end

  function State.scanLoose(preferLineKey)
    local lot = State.lot or getOwnLot()
    if not lot then return end
    local now = NOW()
    local machines = State.getMachines(lot)
    local seated = {}
    for _, m in ipairs(machines) do
      for uid, info in pairs(State.seatedMap(m)) do seated[uid] = info end
    end

    local function register(obj, uid, partId, kind, stateStr)
      if State.items[uid] then return State.items[uid] end
      local productId = partId
      local name = State.resolvePartName(partId, kind)
      local item = {
        uid = uid, partId = partId, kind = kind, name = name, productId = productId,
        obj = obj, state = stateStr, addedAt = now, status = "Unpacked", attempts = 0, nextTry = 0,
      }
      State.items[uid] = item
      State.itemOrder[#State.itemOrder + 1] = uid
      local line = State.findLineForLooseItem(item, preferLineKey, nil)
      if line then
        item.lineKey = line.key
        line.itemUids[#line.itemUids + 1] = uid
        line.deliveredAt = line.deliveredAt or now
        State.raiseLine(line, "Delivered")
        State.log(string.format("Identified from box: %s [%s] (%s) — Unpacked, State=%s.", name, tostring(partId), tostring(uid), tostring(stateStr)), "ok")
      else
        State.log(string.format("Component identified on lot: %s [%s] (%s) — Unpacked, State=%s.", name, tostring(partId), tostring(uid), tostring(stateStr)), "ok")
      end
      if kind == "Case" then
        local mj = obj:GetAttribute("MachineJson")
        if type(mj) == "string" and #mj > 2 then
          item.status = "Installed"
          item.installedAt = now
          item.installedHow = "new rig deployed on lot"
          item.machineUid = uid
          item.machineTitle = obj:GetAttribute("Title") or name
          State.counts.installed = (State.counts.installed or 0) + 1
          State.log(string.format("Rig deployed ✓ %s (%s) — ready for components.", tostring(item.machineTitle), tostring(uid)), "ok")
        end
      elseif not State.isInstallableKind(kind) then
        item.status = "Stored"
        item.storedAt = now
        State.log(string.format("Stored unpacked item: %s — no assembly step required.", name), "info")
      end
      if line then State.updateLineProgress(line) end
      State.pageDirty.Inventory = true
      State.pageDirty.Deliveries = true
      State.pageDirty.Assembly = true
      return item
    end

    -- 1) loose objects in lot.Objects
    local objs = lot:FindFirstChild("Objects")
    if objs then
      for _, obj in ipairs(objs:GetChildren()) do
        local kind = obj:GetAttribute("Kind")
        local owner = obj:GetAttribute("Owner")
        local uid = obj:GetAttribute("Uid") or obj.Name
        if owner == MY_UID and kind and kind ~= "Box" and kind ~= "Cable" then
          local st = obj:GetAttribute("State")
          if st ~= "Seated" and st ~= "Plugged" and not State.items[uid] and not seated[uid] and not State.baseline.objects[uid] then
            local partId = obj:GetAttribute("PartId") or obj:GetAttribute("Sells") or obj:GetAttribute("ProductId") or obj:GetAttribute("ItemId")
            if type(partId) == "string" then
              register(obj, uid, partId, kind, st)
            end
          end
        end
      end
    end

    -- 2) new cables under lot.Cables
    local cables = lot:FindFirstChild("Cables")
    if cables then
      for _, cable in ipairs(cables:GetChildren()) do
        if cable:IsA("Model") then
          local cuid = cable:GetAttribute("Uid") or cable.Name
          if not State.items[cuid] and not State.baseline.cables[cuid] then
            local ends = {}
            for _, d in ipairs(cable:GetDescendants()) do
              if d:GetAttribute("Intent") == "PowerIntent" then ends[#ends + 1] = d end
            end
            local plugged = 0
            for _, e in ipairs(ends) do if e:GetAttribute("State") == "Plugged" then plugged = plugged + 1 end end
            if #ends > 0 and plugged < #ends then
              local partId = cable:GetAttribute("CableId") or cable:GetAttribute("Sells") or (ends[1] and ends[1]:GetAttribute("Sells")) or "PowerLead"
              register(cable, cuid, partId, "Cable", "Loose")
            end
          end
        end
      end
    end

    -- 3) sync objects & auto-detect parts seated by other means
    for _, uid in ipairs(State.itemOrder) do
      local it = State.items[uid]
      if it and it.status ~= "Installed" and it.status ~= "Stored" then
        local obj = State.findPartByUid(uid)
        if obj then
          it.obj = obj
          it.state = obj:GetAttribute("State") or it.state
        end
        if seated[uid] then
          local info = seated[uid]
          local m = nil
          for _, mm in ipairs(machines) do if mm.uid == info.machineUid then m = mm; break end end
          State.markInstalled(it, m, info.path, "detected already seated in rig")
        end
      end
    end
  end

  function State.registerPurchaseLine(it, qty, result, newEntry, batchId, cashBefore, cashAfter)
    local now = NOW()
    local at = newEntry and tonumber(newEntry.At) or (type(result) == "table" and tonumber(result.At)) or (now + deliverySeconds(it, qty))
    local line = State.newLine({
      source = "session", productId = it.Id, name = it.Name, kind = it.Kind, qty = qty,
      placedAt = (newEntry and tonumber(newEntry.Placed)) or now, at = at,
      wait = newEntry and newEntry.Wait or nil, status = "Ordered",
      batchId = batchId, cashBefore = cashBefore, cashAfter = cashAfter, live = false,
    })
    if type(result) == "table" then
      for _, k in ipairs({ "OrderId", "Order", "Id", "Seq", "OrderSeq" }) do
        if result[k] ~= nil and tostring(result[k]) ~= tostring(it.Id) then line.orderId = tostring(result[k]); break end
      end
    end
    if newEntry then
      local k = State.liveKeyOf(newEntry)
      line.liveKey = k
      line.live = true
      State.trackedByLiveKey[k] = line
      if newEntry.OrderId ~= nil then line.orderId = tostring(newEntry.OrderId) end
    end
    State.pageDirty.Deliveries = true
    return line
  end

  function State.handleShopEvent(kind, a1, a2, a3, a4, a5, a6)
    if kind ~= "Delivered" then return end
    local now = NOW()
    local orderId, itemId, shape = a1, a2, a6
    local count = math.max(1, math.floor(tonumber(a3) or 1))
    local pid = type(itemId) == "string" and itemId or tostring(itemId)
    State.deliveryEvents[tostring(orderId)] = { itemId = pid, count = count, at = now, shape = shape }
    State.log(string.format("ShopEvent Delivered: %s ×%d (order %s%s).", shortName(pid), count, tostring(orderId), type(shape) == "string" and (", shape " .. shape) or ""), "deliver")
    local line = nil
    if orderId ~= nil then
      for _, l in ipairs(State.tracked) do
        if l.orderId ~= nil and tostring(l.orderId) == tostring(orderId) then line = l; break end
      end
    end
    if not line then
      for _, l in ipairs(State.tracked) do
        if l.productId == pid and l.orderDeliveredAt == nil and (RANK[l.status] or 0) < RANK["Delivered"] and (l.qty == count or not l.qty) then line = l; break end
      end
    end
    if not line then
      for _, l in ipairs(State.tracked) do
        if l.productId == pid and l.orderDeliveredAt == nil and l.source == "session" then line = l; break end
      end
    end
    if line then
      line.orderDeliveredAt = line.orderDeliveredAt or now
      line.deliveredAt = line.deliveredAt or now
      if (RANK[line.status] or 0) < RANK["Delivered"] then State.raiseLine(line, "Delivered") end
      line.deliveryShape = shape
    else
      local it = PRODUCT_BY_ID[pid]
      line = State.newLine({
        source = "event", productId = pid, name = shortName(pid), kind = it and it.Kind or nil,
        qty = count, placedAt = now, at = now, orderId = orderId ~= nil and tostring(orderId) or nil,
        status = "Delivered", deliveredAt = now, orderDeliveredAt = now, deliveryShape = shape,
      })
    end
    State.pageDirty.Deliveries = true
    if State.scanNow then task.defer(function() pcall(State.scanNow) end) end
  end
end
-- Part 5b-1: worker actions - move, open box, install component
do
  local NOW = function() return serverNow() end
  local RANK = State.STATUS_RANK

  function State.moveNear(pos, dist)
    local char = LP.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp or not pos then return false end
    dist = dist or 6
    local lot = State.lot or getOwnLot()
    local dirs = {}
    local anchor = nil
    if lot then
      local b = lot:FindFirstChild("Building")
      if b then
        local pad = b:FindFirstChild("DeliveryPad")
        if pad and pad:IsA("BasePart") then anchor = pad.Position end
      end
    end
    if anchor then dirs[#dirs + 1] = anchor - pos end
    dirs[#dirs + 1] = Vector3.new(1, 0, 0)
    dirs[#dirs + 1] = Vector3.new(-1, 0, 0)
    dirs[#dirs + 1] = Vector3.new(0, 0, 1)
    dirs[#dirs + 1] = Vector3.new(0, 0, -1)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { char }
    for _, d in ipairs(dirs) do
      local flat = Vector3.new(d.X, 0, d.Z)
      if flat.Magnitude > 0.01 then
        local spot = pos + flat.Unit * dist
        local ok, hit = pcall(function() return workspace:Raycast(spot + Vector3.new(0, 8, 0), Vector3.new(0, -18, 0), params) end)
        if ok and hit then
          local target = CFrame.new(hit.Position + Vector3.new(0, 3.2, 0), Vector3.new(pos.X, hit.Position.Y + 3.2, pos.Z))
          pcall(function() hrp.CFrame = target end)
          return true
        end
      end
    end
    pcall(function() hrp.CFrame = CFrame.new(pos + Vector3.new(0, 4, 6)) end)
    return true
  end

  function State.openBoxAction(box)
    local uid = box.uid
    box.attemptedOpen = true
    local line = box.lineKey and State.trackedByKey[box.lineKey] or nil
    local nm = (line and line.name) or shortName(box.productId or "?")
    local obj = State.findPartByUid(uid) or box.obj
    if not obj or not obj.Parent then
      box.status = "Gone"
      box.nextTry = NOW() + 2
      State.log(string.format("Box %s is no longer on the lot — will re-scan for contents.", tostring(uid)), "warn")
      return
    end
    box.obj = obj
    if obj:GetAttribute("Open") == true then
      State.onBoxOpened(box)
      return
    end
    State.log(string.format("Opening box %s (%s) with the in-game unpack action...", tostring(uid), tostring(nm)), "action")
    local pos = State.objectPosition(obj)
    local char = LP.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if pos and hrp then
      local dist = (hrp.Position - pos).Magnitude
      if dist > 9 then
        State.moveNear(pos, 6)
        task.wait(0.38)
      end
    end
    local ok, res, a, b = pcall(function() return PART_RF:InvokeServer("OpenBox", uid) end)
    task.wait(0.25)
    local reason = nil
    if not (ok and res == true) then
      if not ok then reason = "error: " .. tostring(res) else reason = (type(b) == "string" and b) or (type(a) == "string" and a) or tostring(a) end
    end
    if reason == "TooFar" and pos then
      State.moveNear(pos, 3.5)
      task.wait(0.45)
      ok, res, a, b = pcall(function() return PART_RF:InvokeServer("OpenBox", uid) end)
      task.wait(0.25)
      reason = nil
      if not (ok and res == true) then
        if not ok then reason = "error: " .. tostring(res) else reason = (type(b) == "string" and b) or (type(a) == "string" and a) or tostring(a) end
      end
    end
    if ok and res == true then
      local o2 = State.findPartByUid(uid) or box.obj
      box.obj = o2
      local opened = o2 and o2.Parent and o2:GetAttribute("Open") == true
      if not opened then
        task.wait(0.4)
        o2 = State.findPartByUid(uid) or box.obj
        box.obj = o2
        opened = o2 and o2.Parent and o2:GetAttribute("Open") == true
      end
      if opened or not (o2 and o2.Parent) then
        State.onBoxOpened(box)
      else
        box.failCount = (box.failCount or 0) + 1
        box.nextTry = NOW() + 2
        State.log(string.format("Box %s open request accepted but Open=true not confirmed yet (attempt %d). Re-checking shortly.", tostring(uid), box.failCount), "warn")
      end
    else
      box.failCount = (box.failCount or 0) + 1
      box.nextTry = NOW() + math.min(2 * box.failCount, 8)
      State.log(string.format("OpenBox failed for %s (attempt %d): %s. Will retry.", tostring(uid), box.failCount, tostring(reason)), "error")
      if box.failCount >= 4 then
        box.status = "Needs Manual Open"
        box.nextTry = NOW() + 30
        State.log(string.format("Box %s could not be opened automatically (last reason: %s). Open it manually in-game and the panel will detect it; or press Retry in the Inventory tab.", tostring(uid), tostring(reason)), "warn")
      end
    end
  end

  function State.installItemAction(item)
    if not item then return end
    local now = NOW()
    local lot = State.lot or getOwnLot()
    local machines = State.getMachines(lot)
    -- 1) already seated anywhere? never duplicate
    for _, m in ipairs(machines) do
      local sm = State.seatedMap(m)
      if sm[item.uid] then
        State.markInstalled(item, m, sm[item.uid].path, "detected already seated in rig")
        return
      end
    end
    -- 2) special kinds
    if item.kind == "Case" then
      local obj = item.obj or State.findPartByUid(item.uid)
      if obj and type(obj:GetAttribute("MachineJson")) == "string" and #obj:GetAttribute("MachineJson") > 2 then
        item.obj = obj
        State.markInstalled(item, { uid = item.uid, title = obj:GetAttribute("Title") or item.name }, nil, "new rig deployed on lot")
      else
        item.status = "Blocked"
        item.retryBlocked = true
        item.blockedReason = "Case is not placed on the lot yet"
        item.nextTry = now + 4
        if not item.blockedLogged then
          item.blockedLogged = true
          State.log(string.format("Awaiting placement: %s (%s) — the case must be placed on the lot before it becomes a rig.", item.name, tostring(item.uid)), "warn")
        end
      end
      return
    end
    if item.kind == "Cable" then
      if State.installCableAction then return State.installCableAction(item) end
      return
    end
    if not State.isInstallableKind(item.kind) then
      item.status = "Stored"
      item.storedAt = now
      return
    end
    -- 3) choose rig + socket (never remove or replace existing parts)
    local target, why = nil, nil
    local bestSeatReason = nil
    for _, m in ipairs(machines) do
      local path, r = State.findSeat(m.parsed, item.partId)
      if path then target = { machine = m, path = path }; break end
      if r then bestSeatReason = r end
    end
    if not target then
      item.status = "Blocked"
      item.retryBlocked = true
      item.blockedReason = "No free compatible socket"
      item.nextTry = now + 3
      if not item.blockedLogged then
        item.blockedLogged = true
        local extra = (#machines == 0) and "No rig found on your lot — unpack a case (Stanza Mini) to deploy one." or string.format("No free compatible socket on any rig (%s). Buy & unpack a case to add another rig, or free a socket manually.", tostring(bestSeatReason or why or "full"))
        State.log(string.format("Awaiting install: %s — %s", item.name, extra), "warn")
      end
      State.pageDirty.Inventory = true
      State.pageDirty.Assembly = true
      return
    end
    local machine = target.machine
    local path = target.path
    item.status = "Installing"
    item.machineUid = machine.uid
    item.machineTitle = machine.title
    item.socketPath = path
    item.blockedLogged = nil
    State.log(string.format("Installing %s into %s (%s) at %s...", item.name, tostring(machine.title), tostring(machine.uid), path), "action")
    State.pageDirty.Inventory = true
    State.pageDirty.Assembly = true

    local obj = State.findPartByUid(item.uid) or item.obj
    if obj then item.obj = obj end
    local stateAttr = obj and obj:GetAttribute("State") or nil
    local takeOk, takeReason = true, nil
    if stateAttr ~= "Held" then
      local okT, rT, aT, bT = pcall(function() return PART_RF:InvokeServer("Take", item.uid) end)
      task.wait(0.2)
      local o2 = State.findPartByUid(item.uid) or item.obj
      if o2 then item.obj = o2 end
      local nowState = o2 and o2:GetAttribute("State") or nil
      if not (okT and rT == true) and nowState ~= "Held" then
        takeOk = false
        takeReason = (not okT and tostring(rT)) or (type(bT) == "string" and bT) or (type(aT) == "string" and aT) or tostring(rT)
      end
    end
    local seatedAt, vm = nil, nil
    local seatOk, seatReason = false, nil
    if takeOk then
      local okS, rS, aS, bS = pcall(function() return PART_RF:InvokeServer("Seat", item.uid, machine.uid, path) end)
      for i = 1, 5 do
        task.wait(0.18)
        vm = State.getMachineByUid(machine.uid)
        if vm then
          local sm = State.seatedMap(vm)
          if sm[item.uid] then seatedAt = sm[item.uid]; break end
        end
      end
      if seatedAt then
        seatOk = true
      else
        if not okS then seatReason = "request error: " .. tostring(rS)
        elseif rS ~= true then seatReason = (type(bS) == "string" and bS) or (type(aS) == "string" and aS) or tostring(rS)
        else seatReason = "server accepted but part not found at " .. path .. " after verification" end
      end
    end
    if seatOk and seatedAt then
      State.markInstalled(item, vm or machine, seatedAt.path, "seated & verified")
    else
      item.attempts = (item.attempts or 0) + 1
      local reason = takeReason and ("Take failed: " .. tostring(takeReason)) or tostring(seatReason or "unknown")
      item.lastError = reason
      if item.attempts >= 4 then
        item.status = "Failed"
        item.blockedReason = reason
        item.nextTry = now + 30
        State.log(string.format("Install FAILED for %s after %d attempts at %s — %s. Press Retry in the Inventory tab to try again.", item.name, item.attempts, path, reason), "error")
      else
        item.status = "Retry"
        item.nextTry = now + math.min(1.5 + item.attempts * 0.8, 4)
        State.log(string.format("Install attempt %d failed for %s at %s — %s. Will retry.", item.attempts, item.name, path, reason), "warn")
      end
    end
    State.pageDirty.Inventory = true
    State.pageDirty.Assembly = true
  end
end
-- Part 5b-2: cable auto-wiring
do
  local NOW = function() return serverNow() end

  function State.findPortsOn(host, portType)
    local out = {}
    if not host then return out end
    for _, d in ipairs(host:GetDescendants()) do
      if d:IsA("Attachment") and d.Name:sub(1, 5) == "Port_" then
        local ptype = d:GetAttribute("PortType")
        local h = d.Parent
        while h and h ~= host and not h:HasTag("PortHost") do h = h.Parent end
        if not h or not h:HasTag("PortHost") then h = host end
        local pname = d.Name:sub(6)
        if portType == nil or ptype == nil or ptype == portType then
          out[#out + 1] = { attach = d, host = h, portName = pname, key = (h.Name .. "/" .. pname), role = d:GetAttribute("PortRole"), type = ptype }
        end
      end
    end
    return out
  end

  function State.findCableForItem(item)
    local lot = State.lot or getOwnLot()
    if not lot then return nil end
    local cables = lot:FindFirstChild("Cables")
    if not cables then return nil end
    for _, c in ipairs(cables:GetChildren()) do
      if c:IsA("Model") and (c:GetAttribute("Uid") == item.uid or c.Name == item.uid) then return c end
    end
    for _, c in ipairs(cables:GetChildren()) do
      if c:IsA("Model") and c:GetAttribute("CableId") == item.partId then
        local ends = 0
        local plugged = 0
        for _, d in ipairs(c:GetDescendants()) do
          if d:GetAttribute("Intent") == "PowerIntent" then
            ends = ends + 1
            if d:GetAttribute("State") == "Plugged" then plugged = plugged + 1 end
          end
        end
        if ends > 0 and plugged < ends then return c end
      end
    end
    return nil
  end

  function State.installCableAction(item)
    local now = NOW()
    local lot = State.lot or getOwnLot()
    if not lot then return end
    local used = State.usedPorts(lot)
    local cable = State.findCableForItem(item)
    if not cable then
      item.status = "Failed"
      item.blockedReason = "Cable model not found on lot"
      item.nextTry = now + 20
      State.log(string.format("Cable %s (%s) not found on the lot — marking failed; press Retry in Inventory if it appears.", item.name, tostring(item.uid)), "error")
      return
    end
    item.obj = cable
    local ends = {}
    for _, d in ipairs(cable:GetDescendants()) do
      if d:GetAttribute("Intent") == "PowerIntent" then ends[#ends + 1] = d end
    end
    table.sort(ends, function(a, b) return tostring(a:GetAttribute("End") or a.Name) < tostring(b:GetAttribute("End") or b.Name) end)
    if #ends < 2 then
      item.status = "Failed"
      item.blockedReason = "Cable ends missing"
      item.nextTry = now + 20
      return
    end
    local pluggedCount = 0
    for _, e in ipairs(ends) do if e:GetAttribute("State") == "Plugged" then pluggedCount = pluggedCount + 1 end end
    if pluggedCount >= 2 then
      State.markInstalled(item, nil, nil, "both ends Plugged & verified")
      return
    end
    local typeStr = cable:GetAttribute("PortType") or ends[1]:GetAttribute("PortType") or "Power"

    local machines = State.getMachines(lot)
    local targetMachine, targetPort = nil, nil
    for _, m in ipairs(machines) do
      if m.obj then
        for _, p in ipairs(State.findPortsOn(m.obj, typeStr)) do
          if (p.portName == typeStr or p.type == typeStr) and (p.role == nil or p.role ~= "Source") and not used[p.key] then
            targetMachine = m
            targetPort = p
            break
          end
        end
      end
      if targetMachine then break end
    end
    if not targetMachine or not targetPort then
      item.status = "Blocked"
      item.retryBlocked = true
      item.blockedReason = "All rig " .. typeStr .. " ports already wired"
      item.nextTry = now + 4
      if not item.blockedLogged then
        item.blockedLogged = true
        State.log(string.format("Spare cable stored: %s (%s) — every rig %s port is already wired or no rig needs one. It stays in Inventory.", item.name, tostring(item.uid), typeStr), "warn")
      end
      State.pageDirty.Inventory = true
      return
    end
    local source = nil
    if typeStr == "Power" then
      local folder = lot.Building:FindFirstChild("Outlets")
      for _, outlet in ipairs(folder and folder:GetChildren() or {}) do
        for _, p in ipairs(State.findPortsOn(outlet, "Power")) do
          if (p.role == nil or p.role ~= "Sink") and not used[p.key] then source = p; break end
        end
        if source then break end
      end
    else
      local router = lot.Building:FindFirstChild("Router")
      if router then
        for _, p in ipairs(State.findPortsOn(router, "Net")) do
          if (p.role == nil or p.role ~= "Sink") and not used[p.key] then source = p; break end
        end
      end
    end
    if not source then
      item.status = "Blocked"
      item.retryBlocked = true
      item.blockedReason = "No free " .. typeStr .. " source port"
      item.nextTry = now + 4
      if not item.blockedLogged then
        item.blockedLogged = true
        State.log(string.format("Spare cable stored: %s — no free %s source port (outlet/router) is available.", item.name, typeStr), "warn")
      end
      State.pageDirty.Inventory = true
      return
    end

    local function currentEnds()
      local c2 = State.findCableForItem(item) or cable
      local list = {}
      for _, d in ipairs(c2:GetDescendants()) do
        if d:GetAttribute("Intent") == "PowerIntent" then list[#list + 1] = d end
      end
      table.sort(list, function(a, b) return tostring(a:GetAttribute("End") or a.Name) < tostring(b:GetAttribute("End") or b.Name) end)
      return list, c2
    end
    local function verifyPlugs()
      local list = currentEnds()
      local n = 0
      for _, d in ipairs(list) do if d:GetAttribute("State") == "Plugged" then n = n + 1 end end
      return n, list
    end
    local function successMsg()
      return string.format("%s %s <-> %s.%s (both ends Plugged)", typeStr, source.key, targetMachine.title, targetPort.portName)
    end
    local function finish()
      State.markInstalled(item, targetMachine, targetPort.portName, successMsg())
      State.pageDirty.Inventory = true
      State.pageDirty.Assembly = true
    end

    -- finish a partially plugged cable (one end already plugged, other end held)
    local curList = currentEnds()
    local pEnd, fEnd = nil, nil
    for _, e in ipairs(curList) do
      if e:GetAttribute("State") == "Plugged" then pEnd = e else fEnd = e end
    end
    if pEnd and fEnd and fEnd:GetAttribute("State") == "Held" then
      local portAttr = tostring(pEnd:GetAttribute("Port") or "")
      local freeUid = fEnd:GetAttribute("Uid")
      local done = false
      if portAttr == source.key then
        local okP, rP = pcall(function() return POWER_RF:InvokeServer("Plug", freeUid, targetPort.host, targetPort.portName) end)
        task.wait(0.25)
        done = okP and rP == true
      elseif portAttr == targetPort.key then
        local okP, rP = pcall(function() return POWER_RF:InvokeServer("Plug", freeUid, source.host, source.portName) end)
        task.wait(0.25)
        done = okP and rP == true
      end
      local n2 = verifyPlugs()
      if n2 >= 2 then finish(); return end
    end

    -- fresh connection: pick end to source first
    local a, b = curList[1], curList[2]
    if (a:GetAttribute("Fits") == "Sink") and (b:GetAttribute("Fits") ~= "Sink") then a, b = b, a end
    if (b:GetAttribute("Fits") == "Source") and (a:GetAttribute("Fits") ~= "Source") then a, b = b, a end
    State.log(string.format("Wiring %s: %s.%s <-> %s.%s...", item.name, tostring(source.host.Name), tostring(source.portName), tostring(targetMachine.title), tostring(targetPort.portName)), "action")
    local function connect(endObj)
      local eu = endObj:GetAttribute("Uid")
      local st = endObj:GetAttribute("State")
      if st ~= "Held" and st ~= "Plugged" then
        local okT, rT, aT, bT = pcall(function() return POWER_RF:InvokeServer("Take", eu) end)
        task.wait(0.18)
        if not (okT and rT == true) then
          return false, "Take failed: " .. tostring((not okT and rT) or (type(bT) == "string" and bT) or (type(aT) == "string" and aT) or rT)
        end
      end
      if endObj:GetAttribute("State") ~= "Plugged" then
        local okP, rP, aP, bP = pcall(function() return POWER_RF:InvokeServer("Plug", eu, source.host, source.portName) end)
        task.wait(0.22)
        return okP and rP == true, (not okP and ("request error: " .. tostring(rP))) or (type(bP) == "string" and bP) or (type(aP) == "string" and aP) or tostring(rP)
      end
      return true, nil
    end
    local okA, errA = connect(a)
    if okA then b = curList[2]; if b == a then b = curList[1] end
    else
      local okB, errB = connect(b)
      if okB then a, b = b, a else
        item.attempts = (item.attempts or 0) + 1
        local reason = tostring(errA) .. " / " .. tostring(errB)
        item.status = item.attempts >= 3 and "Failed" or "Retry"
        item.blockedReason = reason
        item.lastError = reason
        item.nextTry = now + math.min(2 * item.attempts, 8)
        State.log(string.format("Cable connect failed for %s (attempt %d): %s.", item.name, item.attempts, reason), "error")
        return
      end
    end
    local srcEndUid = a:GetAttribute("Uid")
    local otherUid = b:GetAttribute("Uid")
    local ok2, r2, a2, b2 = pcall(function() return POWER_RF:InvokeServer("Plug", otherUid, targetPort.host, targetPort.portName) end)
    task.wait(0.28)
    local n2, list2 = verifyPlugs()
    if n2 >= 2 then finish(); return end
    -- if other end is not held, try Take then Plug once more
    local otherNow = nil
    for _, d in ipairs(list2) do if d:GetAttribute("Uid") == otherUid then otherNow = d end end
    local stOther = otherNow and otherNow:GetAttribute("State")
    if stOther and stOther ~= "Plugged" and stOther ~= "Held" then
      pcall(function() return POWER_RF:InvokeServer("Take", otherUid) end)
      task.wait(0.15)
      ok2, r2, a2, b2 = pcall(function() return POWER_RF:InvokeServer("Plug", otherUid, targetPort.host, targetPort.portName) end)
      task.wait(0.25)
      n2, list2 = verifyPlugs()
      if n2 >= 2 then finish(); return end
    end
    item.attempts = (item.attempts or 0) + 1
    local reason = (not ok2 and ("request error: " .. tostring(r2))) or (type(b2) == "string" and b2) or (type(a2) == "string" and a2) or ("verification failed (plugged " .. tostring(n2) .. "/2; source end " .. tostring(srcEndUid) .. ")")
    item.status = item.attempts >= 3 and "Failed" or "Retry"
    item.blockedReason = tostring(reason)
    item.lastError = tostring(reason)
    item.nextTry = now + math.min(2 * item.attempts, 8)
    State.log(string.format("Cable %s: first end plugged, second end failed (%s); will finish wiring (attempt %d).", item.name, tostring(reason), item.attempts), "warn")
    State.pageDirty.Inventory = true
    State.pageDirty.Assembly = true
  end
end
-- Part 5b-3: metrics, auto-power, scan pipeline, tick and worker loops
do
  local NOW = function() return serverNow() end
  local RANK = State.STATUS_RANK
  if State.autoPower == nil then State.autoPower = false end
  State.powerCooldown = State.powerCooldown or {}

  function State.computeAssembly()
    local totalW, totalU = 0, 0
    for _, line in ipairs(State.tracked) do
      local total = math.max(1, tonumber(line.qty) or 1)
      local st = line.status
      local r = RANK[st] or 1
      local linked = math.min(#line.itemUids, total)
      local inst = math.min(line.installedUnits or 0, total)
      local w
      if st == "Installed" then
        w = 100
      elseif r >= RANK["Unpacked"] then
        w = (inst * 100 + math.max(0, linked - inst) * 75 + math.max(0, total - linked) * 55) / total
      elseif st == "Ready to Unpack" then
        w = 55
      elseif st == "Delivered" then
        w = 40
      else
        w = 0
      end
      totalW = totalW + w * total
      totalU = totalU + total
    end
    if totalU == 0 then return 0, 0, 0 end
    return math.floor((totalW / totalU) + 0.5), totalU, 0
  end

  function State.refreshMetrics()
    local UI = State.UI
    if not UI then return end
    local cash = getCash()
    local selTotal = State.selectedTotal()
    local selCash = money(cash)
    if UI.cashPillLabel then
      UI.cashPillLabel.Text = selCash
      UI.cashPillLabel.TextColor3 = cash < 20 and COL.amber or COL.green
    end

    UI.metric("cash", selCash, cash < 20 and "Low balance" or "Available to spend", cash < 20 and COL.amber or COL.green)

    if selTotal > 0 then
      UI.metric("cost", money(selTotal), "Selected items", COL.accent)
    elseif (State.lastSpent or 0) > 0 then
      UI.metric("cost", money(State.lastSpent), "Last purchase", COL.accent)
    else
      UI.metric("cost", money(0), "Selected items", COL.accent)
    end

    local ordered, delivered, awaitingDelivery, awaitingInstall = 0, 0, 0, 0
    local activeCount = 0
    for _, line in ipairs(State.tracked) do
      local q = math.max(1, tonumber(line.qty) or 1)
      local r = RANK[line.status] or 1
      if line.source == "session" then ordered = ordered + q end
      if r >= RANK["Delivered"] then delivered = delivered + q end
      if r < RANK["Delivered"] then awaitingDelivery = awaitingDelivery + q end
      if r < RANK["Installed"] then activeCount = activeCount + 1 end
    end
    for _, uid in ipairs(State.itemOrder) do
      local it = State.items[uid]
      if it then
        local st = it.status
        if st == "Unpacked" or st == "Installing" or st == "Retry" or st == "Blocked" or st == "Failed" then
          awaitingInstall = awaitingInstall + 1
        end
      end
    end
    UI.metric("ordered", tostring(ordered), State.purchaseCount > 0 and (tostring(State.purchaseCount) .. " order(s) placed") or "This session", COL.text)
    UI.metric("delivered", tostring(delivered), activeCount > 0 and (tostring(activeCount) .. " line(s) in workflow") or "Reached your lot", COL.cyan)
    UI.metric("boxes", tostring(State.counts.boxesOpened or 0), "Verified open", COL.amber)
    UI.metric("installed", tostring(State.counts.installed or 0), "Verified seated / wired", COL.green)
    UI.metric("awaitingDelivery", tostring(awaitingDelivery), awaitingDelivery == 0 and "Nothing in transit" or "Ordered / in transit", awaitingDelivery > 0 and COL.amber or COL.dim)
    UI.metric("awaitingInstall", tostring(awaitingInstall), awaitingInstall == 0 and "All caught up" or "Unpacked, not seated", awaitingInstall > 0 and COL.purple or COL.dim)

    local lot = State.lot
    local machines = State.getMachines(lot)
    local running = nil
    for _, m in ipairs(machines) do if m.running then running = m; break end end
    local watts = 0
    if lot then
      local panel = lot:FindFirstChild("Building") and lot.Building:FindFirstChild("Panel")
      if panel then watts = tonumber(panel:GetAttribute("Breaker1Watts") or panel:GetAttribute("BreakerWatts")) or 0 end
    end
    if #machines == 0 then
      UI.metric("machine", "No rig", "No machine on your lot", COL.dim)
    elseif running then
      local sub = string.format("%s · %s TF · %s°C · %sW", tostring(running.title), fmtNum(running.compute or 0), tostring(running.temp ~= nil and running.temp or "?"), fmtNum(watts))
      UI.metric("machine", "Running", sub, COL.green)
    else
      local m = machines[1]
      local need = tostring(m.need or "")
      local label = (need ~= "") and ("Needs " .. need) or "Powered off"
      UI.metric("machine", label, string.format("%s · %d rig(s) on lot", tostring(m.title), #machines), COL.amber)
    end

    local pct, units = State.computeAssembly()
    UI.metric("assembly", tostring(pct) .. "%", units > 0 and (tostring(units) .. " unit(s) tracked") or "No items in workflow", COL.accent)
    local asm = State.metric and State.metric.assembly
    if asm and asm.bar then
      pcall(function() asm.bar.Size = UDim2.new(math.clamp(pct / 100, 0, 1), 0, 1, 0) end)
    end
  end

  function State.machineHasPower(m)
    local lot = State.lot
    if not lot or not lot:FindFirstChild("Cables") then return false end
    local want = tostring(m.uid) .. "/Power"
    for _, c in ipairs(lot.Cables:GetChildren()) do
      for _, d in ipairs(c:GetDescendants()) do
        if d:GetAttribute("Intent") == "PowerIntent" and d:GetAttribute("State") == "Plugged" and d:GetAttribute("Port") == want then
          return true
        end
      end
    end
    return false
  end

  function State.machineComplete(m)
    local p = m.parsed
    local case = p and p.Case
    if type(case) ~= "table" then return false end
    local sk = case.Sockets or {}
    local board = sk.Board
    if type(board) ~= "table" then return false end
    local bs = board.Sockets or {}
    local hasCpu = type(bs.Cpu) == "table"
    local hasCooler = type(bs.Cooler) == "table"
    local hasRam = type(bs.Ram1) == "table" or type(bs.Ram2) == "table"
    local hasPsu = type(sk.Psu) == "table"
    local hasDrive = type(sk.Drive1) == "table" or type(sk.Drive2) == "table"
    return hasCpu and hasCooler and hasRam and hasPsu and hasDrive
  end

  function State.powerOnMachine(m, silent)
    if not m then return false, "no machine" end
    local ok, res, a, b = pcall(function() return PART_RF:InvokeServer("Power", m.uid) end)
    task.wait(0.28)
    local vm = State.getMachineByUid(m.uid) or m
    if ok and res == true and vm and vm.running then
      State.log(string.format("Rig powered on ✓ %s (%s) — Running=true, %s TF.", tostring(vm.title), tostring(vm.uid), fmtNum(vm.compute or 0)), "ok")
      State.pageDirty.Assembly = true
      if State.scanNow then pcall(State.scanNow) end
      return true, nil
    end
    local reason = (not ok and ("request error: " .. tostring(res))) or (type(b) == "string" and b) or (type(a) == "string" and a) or tostring(res)
    if not silent then
      State.log(string.format("Power on failed for %s (%s): %s", tostring(m.title), tostring(m.uid), tostring(reason)), "warn")
      if State.UI and State.UI.toast then State.UI.toast("Power on failed: " .. tostring(reason), COL.amber) end
    end
    return false, tostring(reason)
  end

  function State.autoPowerTick(now)
    if not State.autoPower then return end
    local machines = State.getMachines()
    for _, m in ipairs(machines) do
      if not m.running and State.machineComplete(m) and State.machineHasPower(m) then
        local nextAt = State.powerCooldown[m.uid] or 0
        if now >= nextAt then
          State.powerCooldown[m.uid] = now + 8
          State.powerOnMachine(m, true)
        end
      end
    end
  end

  function State.scanNow()
    local lot = State.lot
    if not lot or not lot.Parent then lot = getOwnLot(); State.lot = lot end
    if not lot then return end
    local d = getData()
    local now = NOW()
    State.reconcileOrders(d, now)
    State.scanBoxes(lot, now)
    for _, box in ipairs(State.boxList) do
      if not box.processed then
        local obj = box.obj
        if (not obj) or (not obj.Parent) then obj = State.findPartByUid(box.uid) end
        if obj and obj.Parent then
          box.obj = obj
          box.missing = 0
          if obj:GetAttribute("Open") == true then
            State.onBoxOpened(box)
          end
        else
          box.missing = (box.missing or 0) + 1
          if box.missing >= 7 then
            State.log(string.format("Box %s is no longer on the lot — treating it as opened and scanning contents.", tostring(box.uid)), "warn")
            State.onBoxOpened(box)
          end
        end
      end
    end
    State.scanLoose(nil)
    for _, line in ipairs(State.tracked) do
      if #line.itemUids > 0 then State.updateLineProgress(line) end
    end
    State.lastScanAt = now
    local okP, errP = pcall(State.autoPowerTick, now)
    if not okP then State.log("Auto-power error: " .. tostring(errP), "error") end
    State.refreshMetrics()
    if State.refreshSelectedFooter then pcall(State.refreshSelectedFooter) end
    if State.activeTab == "Shop" then pcall(State.refreshShopRows) end
    State.tickCount = (State.tickCount or 0) + 1
  end

  function State.refreshActivePage()
    local UI = State.UI
    if not State.root or not State.root.Parent then return end
    pcall(UI.flushLog)
    local name = State.activeTab
    if name == "Deliveries" then
      local now = NOW()
      if State.pageDirty.Deliveries or (now - (State.lastDeliveriesDraw or 0) >= 1) then
        State.pageDirty.Deliveries = false
        State.lastDeliveriesDraw = now
        if State.drawDeliveries then pcall(State.drawDeliveries) end
      end
    elseif name == "Inventory" then
      if State.pageDirty.Inventory then
        State.pageDirty.Inventory = false
        if State.drawInventory then pcall(State.drawInventory) end
      end
    elseif name == "Assembly" then
      if State.pageDirty.Assembly then
        State.pageDirty.Assembly = false
        if State.drawAssembly then pcall(State.drawAssembly) end
      end
    elseif name == "Advisor" then
      local nowClock = os.clock()
      local sig = State.advisorSignature and State.advisorSignature() or nil
      local changed = sig ~= nil and sig ~= State.lastAdvisorSig
      if State.pageDirty.Advisor or (changed and (nowClock - (State.lastAdvisorDrawAt or 0) >= 0.75)) then
        State.pageDirty.Advisor = false
        if State.drawAdvisor then pcall(State.drawAdvisor) end
      end
    end
  end

  function State.startLoops()
    if State.tickLoop then pcall(task.cancel, State.tickLoop) end
    if State.workerLoop then pcall(task.cancel, State.workerLoop) end
    State.tickLoop = task.spawn(function()
      local lastErr, lastErrAt = nil, 0
      while State.gen == _G.__AIPanelGen do
        local ok, err = pcall(State.scanNow)
        if not ok then
          local msg = tostring(err)
          if msg ~= lastErr or (os.clock() - lastErrAt) > 6 then
            lastErr, lastErrAt = msg, os.clock()
            pcall(State.log, "Scan error: " .. msg, "error")
          end
        end
        pcall(State.refreshActivePage)
        task.wait(0.3)
      end
    end)
    State.workerLoop = task.spawn(function()
      local lastErr, lastErrAt = nil, 0
      while State.gen == _G.__AIPanelGen do
        local ok, err = pcall(function()
          if State.workerBusy then return end
          local now = NOW()
          if State.autoOpen then
            for _, box in ipairs(State.boxList) do
              if not box.processed and box.status ~= "Needs Manual Open" and (box.nextTry or 0) <= now then
                local obj = box.obj
                if (not obj) or (not obj.Parent) then obj = State.findPartByUid(box.uid) end
                if obj and obj.Parent then
                  if obj:GetAttribute("Open") == true then
                    State.onBoxOpened(box)
                  else
                    box.obj = obj
                    State.workerBusy = true
                    box.status = "Opening"
                    local okk, e = pcall(State.openBoxAction, box)
                    if not okk then
                      State.log("OpenBox task error: " .. tostring(e), "error")
                      box.status = "Ready to Unpack"
                      box.failCount = (box.failCount or 0) + 1
                      box.nextTry = NOW() + 3
                    end
                    if box.status == "Opening" then box.status = "Ready to Unpack" end
                    State.workerBusy = false
                    State.pageDirty.Inventory = true
                    State.pageDirty.Assembly = true
                    State.pageDirty.Deliveries = true
                    pcall(State.scanNow)
                    return
                  end
                end
              end
            end
          end
          if State.autoInstall then
            for _, uid in ipairs(State.itemOrder) do
              local item = State.items[uid]
              if item then
                local st = item.status
                local cableBlocked = (item.kind == "Cable") and (not State.autoWire)
                local ready = (not cableBlocked) and (st == "Unpacked" or st == "Retry" or (st == "Blocked" and item.retryBlocked)) and (item.nextTry or 0) <= now
                if ready then
                  State.workerBusy = true
                  local okk, e = pcall(State.installItemAction, item)
                  if not okk then
                    State.log("Install task error for " .. tostring(item.name) .. ": " .. tostring(e), "error")
                    item.status = "Retry"
                    item.nextTry = NOW() + 3
                  end
                  State.workerBusy = false
                  pcall(State.scanNow)
                  return
                end
              end
            end
          end
        end)
        if not ok then
          local msg = tostring(err)
          if msg ~= lastErr or (os.clock() - lastErrAt) > 6 then
            lastErr, lastErrAt = msg, os.clock()
            pcall(State.log, "Automation worker error: " .. msg, "error")
          end
        end
        task.wait(0.22)
      end
    end)
  end
end
-- Part 5c-1: shared page helpers and Delivery Status tab
do
  local UI = State.UI
  local F = UI.F
  local frame, button, label = UI.frame, UI.button, UI.label
  local NOW = function() return serverNow() end
  local RANK = State.STATUS_RANK

  State.STATUS_COLORS = {
    Ordered = COL.dim, ["In Transit"] = COL.accent, Delivered = COL.cyan,
    ["Ready to Unpack"] = COL.amber, Unpacked = COL.purple, Installed = COL.green,
  }
  State.ITEM_STATUS_COLORS = {
    Unpacked = COL.purple, Installing = COL.accent, Retry = COL.amber, Blocked = COL.amber,
    Failed = COL.red, Installed = COL.green, Stored = COL.dim,
  }
  function State.statusColor(st)
    return State.STATUS_COLORS[st] or COL.muted
  end
  function State.itemStatusColor(st)
    return State.ITEM_STATUS_COLORS[st] or COL.muted
  end

  local function clock(t)
    if not t or t <= 0 then return "—" end
    local ok, s = pcall(function() return os.date("%H:%M:%S", math.floor(t)) end)
    if ok and type(s) == "string" then return s end
    return "—"
  end
  State.clockText = clock

  function State.linePercent(line, now)
    local total = math.max(1, tonumber(line.qty) or 1)
    local st = line.status
    local r = RANK[st] or 1
    local linked = math.min(#line.itemUids, total)
    local inst = math.min(line.installedUnits or 0, total)
    if st == "Installed" then return 100 end
    if r >= RANK["Unpacked"] then
      return math.floor((inst * 100 + math.max(0, linked - inst) * 75 + math.max(0, total - linked) * 55) / total + 0.5)
    end
    if st == "Ready to Unpack" then return 55 end
    if st == "Delivered" then return 40 end
    if st == "In Transit" then
      local placed = tonumber(line.placedAt) or now
      local at = tonumber(line.at) or now
      if at > placed and now > placed then
        local f = math.clamp((now - placed) / (at - placed), 0, 1)
        return math.floor(f * 35 + 0.5)
      end
    end
    return 0
  end

  local function progressBar(parent, y, pct, color)
    local track = frame(parent, { Position = UDim2.new(0, 12, 0, y), Size = UDim2.new(1, -24, 0, 5), BackgroundColor3 = COL.card3, ZIndex = 8 })
    UI.corner(track, "pill")
    local fill = frame(track, { Position = UDim2.fromOffset(0, 0), Size = UDim2.new(math.clamp(pct / 100, 0, 1), 0, 1, 0), BackgroundColor3 = color, ZIndex = 9 })
    UI.corner(fill, "pill")
    if pct > 0 and pct < 8 then fill.Size = UDim2.new(0, 8, 1, 0) end
    return track, fill
  end
  State.progressBar = progressBar

  local function statusChip(parent, text, color, width)
    local w = width or 112
    local c = frame(parent, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 8), Size = UDim2.fromOffset(w, 20), BackgroundColor3 = color:Lerp(COL.ink, 0.8), ZIndex = 9 })
    UI.corner(c, "pill")
    UI.stroke(c, color, 1, 0.45)
    label(c, { Text = text, Font = F.bold, TextSize = 9.5, TextColor3 = color, Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 10 })
    return c
  end
  State.statusChip = statusChip

  -- ===================== DELIVERIES PAGE =====================
  local page = State.pages.Deliveries
  local summaryL = label(page, { Text = "", Font = F.med, TextSize = 11, TextColor3 = COL.muted, Position = UDim2.fromOffset(2, 4), Size = UDim2.new(1, -4, 0, 22), ZIndex = 6 })
  State.delivSummary = summaryL
  local list = UI.scroll(page, { Name = "DeliveryList", Position = UDim2.new(0, 0, 0, 32), Size = UDim2.new(1, 0, 1, -32), ZIndex = 5 })
  State.delivList = list

  local function lineDetail(line, now)
    local st = line.status
    local at = tonumber(line.at) or now
    if st == "Ordered" then
      if at > now then return string.format("Order placed — preparing shipment · ETA %s (%s)", fmtDuration(at - now), clock(at)) end
      return "Order placed — awaiting dispatch confirmation..."
    elseif st == "In Transit" then
      if line.wait == "Dock" then return "Waiting for a free dock: empty a container or free space" end
      if line.wait == "Floor" then return "Waiting for room on the staging floor" end
      if at > now then return string.format("In transit — ETA %s · arrives at %s", fmtDuration(at - now), clock(at)) end
      return "Arriving at your lot — waiting for the box to appear..."
    elseif st == "Delivered" then
      return "Delivered — scanning your lot for the box... (" .. clock(line.deliveredAt or line.orderDeliveredAt) .. ")"
    elseif st == "Ready to Unpack" then
      local box = line.boxUid and State.boxes[line.boxUid] or nil
      local bst = box and box.status or "Ready to Unpack"
      local suffix = ""
      if box then
        if box.status == "Opening" then suffix = " — opening box now..."
        elseif box.status == "Needs Manual Open" then suffix = " — needs manual open or Retry in Inventory"
        elseif box.failCount and box.failCount > 0 then suffix = " — retrying open (" .. tostring(box.failCount) .. ")" end
      end
      local delta = 0
      if line.boxUid then
        -- No separate readyAt difference needed; keep simple.
        delta = 0
      end
      return string.format("Box on lot (%s) — %s%s", tostring(line.boxUid or "?"), tostring(bst), suffix)
    elseif st == "Unpacked" then
      local linked = #line.itemUids
      return string.format("Unpacked — %d/%d component(s) identified, %d installed · waiting for assembly", linked, line.qty or 1, line.installedUnits or 0)
    elseif st == "Installed" then
      return string.format("Installed and verified ✓ — completed %s (%s)", clock(line.installedAt), tostring(line.name))
    end
    return ""
  end

  function State.drawDeliveries()
    local now = NOW()
    local liveOrders = 0
    for _, line in ipairs(State.tracked) do
      if line.live then liveOrders = liveOrders + 1 end
    end
    local active, done = 0, 0
    for _, line in ipairs(State.tracked) do
      if (RANK[line.status] or 0) >= RANK["Installed"] then done = done + 1 else active = active + 1 end
    end
    summaryL.Text = string.format("%d active · %d completed · %d tracked order(s) · %d live order(s) in game", active, done, #State.tracked, liveOrders)

    local prev = list.CanvasPosition
    list:ClearAllChildren()
    UI.list(list, "v", 6)
    UI.pad(list, 2, 5, 8, 0)

    if #State.tracked == 0 then
      local empty = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 118), LayoutOrder = 1, ZIndex = 6 })
      UI.corner(empty, 10)
      UI.stroke(empty, COL.border, 1, 0.25)
      label(empty, { Text = "No orders tracked yet", Font = F.bold, TextSize = 14, TextColor3 = COL.text, Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, 0, 0, 20), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 7 })
      label(empty, { Text = "Select components in the Shop tab and press Purchase Selected Items. Every order will be tracked here from Ordered → In Transit → Delivered → Ready to Unpack → Unpacked → Installed. Nothing is installed before its box has arrived and been opened.", Font = F.reg, TextSize = 11, TextColor3 = COL.muted, Position = UDim2.fromOffset(22, 46), Size = UDim2.new(1, -44, 0, 60), TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 7 })
      State.delivList.CanvasPosition = prev
      return
    end

    local sorted = {}
    for i, line in ipairs(State.tracked) do sorted[#sorted + 1] = { line = line, idx = i } end
    table.sort(sorted, function(a, b)
      local da = ((RANK[a.line.status] or 0) >= RANK["Installed"]) and 1 or 0
      local db = ((RANK[b.line.status] or 0) >= RANK["Installed"]) and 1 or 0
      if da ~= db then return da < db end
      local ta = tonumber(a.line.placedAt) or tonumber(a.line.at) or 0
      local tb = tonumber(b.line.placedAt) or tonumber(b.line.at) or 0
      if ta ~= tb then return ta > tb end
      return a.idx > b.idx
    end)

    for order, rec in ipairs(sorted) do
      local line = rec.line
      local color = State.statusColor(line.status)
      local card = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 90), LayoutOrder = order, ZIndex = 6 })
      UI.corner(card, 10)
      UI.stroke(card, (line.status == "Installed") and COL.green or COL.border, 1, (line.status == "Installed") and 0.6 or 0.25)
      frame(card, { Position = UDim2.fromOffset(0, 10), Size = UDim2.fromOffset(3, 70), BackgroundColor3 = color, ZIndex = 7 })

      label(card, { Text = string.format("%s  ×%d", tostring(line.name), line.qty or 1), Font = F.bold, TextSize = 14, TextColor3 = COL.text, Position = UDim2.fromOffset(12, 6), Size = UDim2.new(1, -142, 0, 20), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      local metaBits = {}
      metaBits[#metaBits + 1] = tostring(line.productId or "?")
      metaBits[#metaBits + 1] = line.source == "session" and "purchased this session" or (line.source == "existing" and "active order detected" or "detected on lot")
      if line.orderId then metaBits[#metaBits + 1] = "order #" .. tostring(line.orderId) end
      if line.boxUid then metaBits[#metaBits + 1] = "box " .. tostring(line.boxUid) end
      label(card, { Text = table.concat(metaBits, "  ·  "), Font = F.med, TextSize = 10, TextColor3 = COL.dim, Position = UDim2.fromOffset(12, 25), Size = UDim2.new(1, -142, 0, 14), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      label(card, { Text = lineDetail(line, now), Font = F.med, TextSize = 11, TextColor3 = (line.status == "Installed") and COL.green or ((line.status == "Ready to Unpack" or line.status == "Unpacked") and COL.text or COL.muted), Position = UDim2.fromOffset(12, 42), Size = UDim2.new(1, -24, 0, 16), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })

      local pct = State.linePercent(line, now)
      progressBar(card, 66, pct, color)
      local times = {}
      if line.placedAt then times[#times + 1] = "Placed " .. clock(line.placedAt) end
      if line.deliveredAt then times[#times + 1] = "Delivered " .. clock(line.deliveredAt) end
      if line.unpackedAt then times[#times + 1] = "Unpacked " .. clock(line.unpackedAt) end
      if line.installedAt then times[#times + 1] = "Installed " .. clock(line.installedAt) end
      times[#times + 1] = tostring(pct) .. "%"
      label(card, { Text = table.concat(times, "  ·  "), Font = F.med, TextSize = 9.5, TextColor3 = COL.dim, Position = UDim2.fromOffset(12, 72), Size = UDim2.new(1, -24, 0, 13), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      statusChip(card, line.status, color, 116)
    end
    list.CanvasPosition = prev
  end
end
-- Part 5c-2: Inventory tab (boxes to open, unpacked components, installed history)
do
  local UI = State.UI
  local F = UI.F
  local frame, button, label = UI.frame, UI.button, UI.label
  local NOW = function() return serverNow() end

  local list

  local function kindBadge(parent, kind, x, y)
    local col = rgb(148, 163, 184)
    local abbr = tostring(kind or "?"):sub(1, 4):upper()
    local chip = frame(parent, { Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(40, 40), BackgroundColor3 = col:Lerp(COL.ink, 0.78), ZIndex = 8 })
    UI.corner(chip, 9)
    UI.stroke(chip, col, 1, 0.55)
    label(chip, { Text = abbr, Font = F.black, TextSize = 10, TextColor3 = col, Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 9 })
    return chip
  end

  local function sectionHeader(order, title, sub)
    local h = frame(list, { BackgroundTransparency = 1, Size = UDim2.new(1, -8, 0, 24), LayoutOrder = order, ZIndex = 7 })
    label(h, { Text = title, Font = F.bold, TextSize = 11, TextColor3 = COL.muted, Position = UDim2.fromOffset(4, 4), Size = UDim2.fromOffset(300, 18), ZIndex = 8 })
    if sub then label(h, { Text = sub, Font = F.med, TextSize = 10, TextColor3 = COL.dim, Position = UDim2.new(1, -304, 0, 4), Size = UDim2.fromOffset(300, 18), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 8 }) end
    return h
  end
  local function emptyNote(order, text)
    local c = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 42), LayoutOrder = order, ZIndex = 6 })
    UI.corner(c, 9)
    UI.stroke(c, COL.border, 1, 0.35)
    label(c, { Text = text, Font = F.med, TextSize = 11, TextColor3 = COL.dim, Size = UDim2.new(1, -24, 1, 0), Position = UDim2.fromOffset(12, 0), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 7 })
    return c
  end

  -- Shared actions used by Inventory and Assembly buttons
  function State.manualOpenBox(box)
    if not box or State.workerBusy then return end
    State.workerBusy = true
    box.failCount = 0
    box.status = "Opening"
    box.nextTry = 0
    State.pageDirty.Inventory = true
    State.pageDirty.Assembly = true
    State.log(string.format("Manual open requested for box %s.", tostring(box.uid)), "action")
    task.spawn(function()
      local ok, err = pcall(State.openBoxAction, box)
      if not ok then
        State.log("OpenBox action error: " .. tostring(err), "error")
        box.status = "Ready to Unpack"
        box.nextTry = NOW() + 3
      end
      if box.status == "Opening" then box.status = "Ready to Unpack" end
      State.workerBusy = false
      State.pageDirty.Inventory = true
      State.pageDirty.Assembly = true
      pcall(State.scanNow)
    end)
  end

  function State.manualInstallItem(item)
    if not item or State.workerBusy then return end
    if item.status == "Installed" then return end
    if item.status == "Failed" then item.attempts = 0 end
    item.nextTry = 0
    item.blockedLogged = nil
    if item.status == "Blocked" then item.status = "Unpacked" end
    State.pageDirty.Inventory = true
    State.pageDirty.Assembly = true
    State.log(string.format("Manual install requested for %s (%s).", tostring(item.name), tostring(item.uid)), "action")
    task.spawn(function()
      State.workerBusy = true
      local ok, err = pcall(State.installItemAction, item)
      if not ok then
        State.log("Install action error: " .. tostring(err), "error")
        item.status = "Retry"
        item.nextTry = NOW() + 3
      end
      State.workerBusy = false
      State.pageDirty.Inventory = true
      State.pageDirty.Assembly = true
      pcall(State.scanNow)
    end)
  end

  local page = State.pages.Inventory
  local summaryL = label(page, { Text = "", Font = F.med, TextSize = 11, TextColor3 = COL.muted, Position = UDim2.fromOffset(2, 4), Size = UDim2.new(1, -4, 0, 22), ZIndex = 6 })
  list = UI.scroll(page, { Name = "InventoryList", Position = UDim2.new(0, 0, 0, 32), Size = UDim2.new(1, 0, 1, -32), ZIndex = 5 })
  State.invList = list

  function State.drawInventory()
    local now = NOW()
    local openBoxes, activeItems, installedItems, storedItems, stuckItems = 0, 0, 0, 0, 0
    for _, box in ipairs(State.boxList) do if not box.processed then openBoxes = openBoxes + 1 end end
    for _, uid in ipairs(State.itemOrder) do
      local it = State.items[uid]
      if it then
        if it.status == "Installed" then installedItems = installedItems + 1
        elseif it.status == "Stored" then storedItems = storedItems + 1
        else
          activeItems = activeItems + 1
          if it.status == "Blocked" or it.status == "Failed" or it.status == "Retry" then stuckItems = stuckItems + 1 end
        end
      end
    end
    summaryL.Text = string.format("%d box(es) waiting · %d component(s) unpacked & awaiting · %d installed · %d stored", openBoxes, activeItems, installedItems, storedItems)

    local prev = list.CanvasPosition
    list:ClearAllChildren()
    UI.list(list, "v", 6)
    UI.pad(list, 2, 5, 8, 0)
    local order = 0
    local function nextOrder() order = order + 1; return order end

    -- 1) Boxes
    sectionHeader(nextOrder(), "BOXES ON YOUR LOT — READY TO UNPACK", "Used only after delivery is confirmed")
    local anyBox = false
    for _, box in ipairs(State.boxList) do
      if not box.processed then
        anyBox = true
        local line = box.lineKey and State.trackedByKey[box.lineKey] or nil
        local title = box.productId and ((PRODUCT_BY_ID[box.productId] and PRODUCT_BY_ID[box.productId].Name) or State.resolvePartName(box.productId, nil) or box.productId) or "Delivered box"
        local statusColor = State.statusColor("Ready to Unpack")
        if box.status == "Needs Manual Open" then statusColor = COL.red elseif box.status == "Opening" then statusColor = COL.accent end
        local card = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 58), LayoutOrder = nextOrder(), ZIndex = 6 })
        UI.corner(card, 10)
        UI.stroke(card, statusColor, 1, 0.55)
        kindBadge(card, "Box", 10, 9)
        label(card, { Text = string.format("%s  ×%s", title, tostring(box.qty or 1)), Font = F.bold, TextSize = 13, TextColor3 = COL.text, Position = UDim2.fromOffset(58, 7), Size = UDim2.new(1, -58 - 104, 0, 18), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
        local sub = string.format("Box %s · contents id: %s · %s", tostring(box.uid), tostring((box.attrs and (box.attrs.Contains or box.attrs.Content or box.attrs.PartId)) or box.productId or "?"), tostring(box.status))
        label(card, { Text = sub, Font = F.med, TextSize = 10, TextColor3 = COL.muted, Position = UDim2.fromOffset(58, 25), Size = UDim2.new(1, -58 - 104, 0, 14), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
        local hint = (box.status == "Opening") and "Opening box with the game unpack mechanic..." or "Delivered in a sealed box. Open uses the real in-game unpack action."
        label(card, { Text = hint, Font = F.reg, TextSize = 10, TextColor3 = COL.dim, Position = UDim2.fromOffset(58, 39), Size = UDim2.new(1, -58 - 104, 0, 13), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
        local btxt = (box.status == "Opening") and "Opening..." or (box.status == "Needs Manual Open" and "Retry" or "Open")
        local ob = button(card, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(84, 28), BackgroundColor3 = (box.status == "Opening") and COL.card3 or COL.accentDark, Text = btxt, Font = F.bold, TextSize = 11.5, TextColor3 = COL.text, ZIndex = 9 }, btxt)
        ob.Activated:Connect(function()
          if State.workerBusy then UI.toast("Automation is busy — try again in a moment", COL.amber); return end
          State.manualOpenBox(box)
        end)
      end
    end
    if not anyBox then emptyNote(nextOrder(), "No sealed boxes waiting. Delivered boxes are detected automatically when an order reaches your lot.") end

    -- 2) Unpacked items awaiting assembly / storage
    sectionHeader(nextOrder(), "UNPACKED COMPONENTS — IDENTIFIED FROM OPENED BOXES", "Nothing is seated until verified")
    local anyActive = false
    for _, uid in ipairs(State.itemOrder) do
      local item = State.items[uid]
      if item and item.status ~= "Installed" and item.status ~= "Stored" then
        anyActive = true
        local sc = State.itemStatusColor(item.status)
        local card = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 66), LayoutOrder = nextOrder(), ZIndex = 6 })
        UI.corner(card, 10)
        UI.stroke(card, (item.status == "Failed") and COL.red or COL.border, 1, (item.status == "Failed") and 0.6 or 0.25)
        kindBadge(card, item.kind, 10, 12)
        label(card, { Text = item.name, Font = F.bold, TextSize = 13, TextColor3 = COL.text, Position = UDim2.fromOffset(58, 7), Size = UDim2.new(1, -58 - 98, 0, 18), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
        local meta = string.format("[%s]  uid %s  ·  part %s  ·  State=%s", tostring(item.kind or "?"), tostring(item.uid), tostring(item.partId or "?"), tostring(item.state or "?"))
        label(card, { Text = meta, Font = F.med, TextSize = 10, TextColor3 = COL.muted, Position = UDim2.fromOffset(58, 24), Size = UDim2.new(1, -58 - 98, 0, 14), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
        local detail
        if item.status == "Blocked" or item.status == "Failed" or item.status == "Retry" then
          detail = tostring(item.status) .. ": " .. tostring(item.blockedReason or item.lastError or "waiting for a free compatible socket")
        elseif item.status == "Installing" then
          detail = string.format("Installing into %s at %s...", tostring(item.machineTitle or "rig"), tostring(item.socketPath or "?"))
        elseif item.kind == "Cable" then
          detail = "Cable ready — will connect matching source and sink ports when a free port exists."
        else
          detail = string.format("Identified ✓ — queued for automatic seating into an empty compatible socket%s.", item.lineKey and " · delivered order" or "")
        end
        label(card, { Text = detail, Font = F.reg, TextSize = 10.5, TextColor3 = (item.status == "Blocked" or item.status == "Failed") and COL.amber or COL.muted, Position = UDim2.fromOffset(58, 40), Size = UDim2.new(1, -58 - 98, 0, 16), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
        local btxt = (item.status == "Installing") and "Installing" or ((item.status == "Blocked" or item.status == "Failed" or item.status == "Retry") and "Retry" or "Install")
        local ib = button(card, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(78, 28), BackgroundColor3 = (item.status == "Installing") and COL.card3 or COL.card2, Text = btxt, Font = F.bold, TextSize = 11.5, TextColor3 = COL.text, ZIndex = 9 }, btxt)
        UI.stroke(ib, COL.border2, 1, 0.25)
        ib.Activated:Connect(function()
          if State.workerBusy then UI.toast("Automation is busy — try again in a moment", COL.amber); return end
          if not State.autoInstall then UI.toast("Auto-install is OFF — manual install still works", COL.accent) end
          State.manualInstallItem(item)
        end)
      end
    end
    if not anyActive then emptyNote(nextOrder(), "No unpacked components waiting. Open a delivered box to identify and queue its contents.") end

    -- 3) Installed this session
    if installedItems > 0 then
      sectionHeader(nextOrder(), "INSTALLED & VERIFIED", "This session")
      for _, uid in ipairs(State.itemOrder) do
        local item = State.items[uid]
        if item and item.status == "Installed" then
          local row = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 28), LayoutOrder = nextOrder(), ZIndex = 6 })
          UI.corner(row, 8)
          local dot = frame(row, { Position = UDim2.fromOffset(10, 11), Size = UDim2.fromOffset(6, 6), BackgroundColor3 = COL.green, ZIndex = 8 })
          UI.corner(dot, "pill")
          local loc = item.kind == "Cable" and tostring(item.installedHow or "connected") or (tostring(item.machineTitle or "rig") .. (item.socketPath and (" / " .. tostring(item.socketPath)) or ""))
          label(row, { Text = item.name, Font = F.med, TextSize = 11.5, TextColor3 = COL.text, Position = UDim2.fromOffset(24, 0), Size = UDim2.new(0.45, -24, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
          label(row, { Text = loc, Font = F.med, TextSize = 10, TextColor3 = COL.green, Position = UDim2.new(0.45, 0, 0, 0), Size = UDim2.new(0.55, -10, 1, 0), TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
        end
      end
    end

    -- 4) Stored / other items
    if storedItems > 0 then
      sectionHeader(nextOrder(), "STORED ITEMS — NO RIG ASSEMBLY STEP", "Kept in inventory")
      for _, uid in ipairs(State.itemOrder) do
        local item = State.items[uid]
        if item and item.status == "Stored" then
          local row = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 28), LayoutOrder = nextOrder(), ZIndex = 6 })
          UI.corner(row, 8)
          label(row, { Text = string.format("%s  ·  [%s]  ·  uid %s", tostring(item.name), tostring(item.kind or "?"), tostring(item.uid)), Font = F.med, TextSize = 11, TextColor3 = COL.muted, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
        end
      end
    end

    if #State.itemOrder == 0 and not anyBox then
      local card = frame(list, { BackgroundColor3 = COL.panel, Size = UDim2.new(1, -8, 0, 90), LayoutOrder = nextOrder(), ZIndex = 6 })
      UI.corner(card, 10)
      UI.stroke(card, COL.border, 1, 0.2)
      label(card, { Text = "Inventory is empty", Font = F.bold, TextSize = 13, TextColor3 = COL.text, Position = UDim2.fromOffset(0, 18), Size = UDim2.new(1, 0, 0, 20), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 7 })
      label(card, { Text = "Delivered boxes appear here first. After opening, the released components appear as Unpacked and are queued for assembly.", Font = F.reg, TextSize = 11, TextColor3 = COL.muted, Position = UDim2.fromOffset(20, 42), Size = UDim2.new(1, -40, 0, 34), TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 7 })
    end
    list.CanvasPosition = prev
  end
end
-- Part 5c-3: Automatic Assembly tab (controls, rig inspection, socket map, queue/blocked)
do
  local UI = State.UI
  local F = UI.F
  local frame, button, label = UI.frame, UI.button, UI.label
  local NOW = function() return serverNow() end

  local page = State.pages.Assembly
  local list = UI.scroll(page, { Name = "AssemblyList", Position = UDim2.new(0, 0, 0, 0), Size = UDim2.new(1, 0, 1, 0), ZIndex = 5 })
  State.asmList = list

  local function toggleBtn(parent, y, xPos, xSize, title, on, onClick)
    local b = button(parent, { Position = UDim2.new(xPos, 0, 0, y), Size = UDim2.new(xSize, -12, 0, 26), BackgroundColor3 = on and rgb(20, 60, 42) or COL.card2, Text = title .. ": " .. (on and "ON" or "OFF"), Font = F.bold, TextSize = 11, TextColor3 = on and COL.green or COL.muted, ZIndex = 8 }, title)
    UI.stroke(b, on and COL.green or COL.border, 1, on and 0.25 or 0.4)
    b.Activated:Connect(onClick)
    return b
  end

  function State.drawAssembly()
    local now = NOW()
    local prev = list.CanvasPosition
    list:ClearAllChildren()
    UI.list(list, "v", 6)
    UI.pad(list, 2, 5, 8, 0)
    local order = 0
    local function nextOrder() order = order + 1; return order end
    local function section(title, sub)
      local h = frame(list, { BackgroundTransparency = 1, Size = UDim2.new(1, -8, 0, 24), LayoutOrder = nextOrder(), ZIndex = 7 })
      label(h, { Text = title, Font = F.bold, TextSize = 11, TextColor3 = COL.muted, Position = UDim2.fromOffset(4, 4), Size = UDim2.fromOffset(320, 18), ZIndex = 8 })
      if sub then label(h, { Text = sub, Font = F.med, TextSize = 10, TextColor3 = COL.dim, Position = UDim2.new(1, -324, 0, 4), Size = UDim2.fromOffset(320, 18), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 8 }) end
    end

    -- Controls card
    local ctrl = frame(list, { BackgroundColor3 = COL.panel, Size = UDim2.new(1, -8, 0, 150), LayoutOrder = nextOrder(), ZIndex = 6 })
    UI.corner(ctrl, 10)
    UI.stroke(ctrl, COL.border, 1, 0.2)
    label(ctrl, { Text = "AUTOMATION CONTROLS", Font = F.bold, TextSize = 11, TextColor3 = COL.muted, Position = UDim2.fromOffset(12, 7), Size = UDim2.fromOffset(260, 14), ZIndex = 8 })
    label(ctrl, { Text = "Installs use the game's real Take + Seat actions and verify MachineJson after every step.", Font = F.reg, TextSize = 10, TextColor3 = COL.dim, Position = UDim2.fromOffset(12, 22), Size = UDim2.new(1, -24, 0, 14), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })

    toggleBtn(ctrl, 42, 0, 0.5, "Auto-open delivered boxes", State.autoOpen, function()
      State.autoOpen = not State.autoOpen
      State.log("Auto-open boxes " .. (State.autoOpen and "ENABLED" or "disabled") .. ".", "info")
      State.pageDirty.Assembly = true
      State.drawAssembly()
    end)
    toggleBtn(ctrl, 42, 0.5, 0.5, "Auto-install unpacked components", State.autoInstall, function()
      State.autoInstall = not State.autoInstall
      State.log("Auto-install " .. (State.autoInstall and "ENABLED" or "disabled") .. ".", "info")
      State.pageDirty.Assembly = true
      State.drawAssembly()
    end)
    toggleBtn(ctrl, 72, 0, 0.5, "Auto-wire spare cables", State.autoWire, function()
      State.autoWire = not State.autoWire
      State.log("Auto-wire cables " .. (State.autoWire and "ENABLED" or "disabled") .. ".", "info")
      State.pageDirty.Assembly = true
      State.drawAssembly()
    end)
    toggleBtn(ctrl, 72, 0.5, 0.5, "Auto-power completed rigs", State.autoPower, function()
      State.autoPower = not State.autoPower
      State.log("Auto-power completed & wired rigs " .. (State.autoPower and "ENABLED" or "disabled") .. ".", "info")
      State.pageDirty.Assembly = true
      State.drawAssembly()
    end)

    local bw = 0.3333
    local b1 = button(ctrl, { Position = UDim2.new(0, 12, 0, 104), Size = UDim2.new(bw, -14, 0, 26), BackgroundColor3 = COL.accentDark, Text = "Scan Now", Font = F.bold, TextSize = 11, TextColor3 = COL.text, ZIndex = 8 }, "Scan Now")
    local b2 = button(ctrl, { Position = UDim2.new(bw, 4, 0, 104), Size = UDim2.new(bw, -14, 0, 26), BackgroundColor3 = COL.card2, Text = "Open Ready Boxes", Font = F.bold, TextSize = 11, TextColor3 = COL.text, ZIndex = 8 }, "Open Ready Boxes")
    local b3 = button(ctrl, { Position = UDim2.new(bw * 2, -4, 0, 104), Size = UDim2.new(bw, -14, 0, 26), BackgroundColor3 = COL.card2, Text = "Retry Blocked / Failed", Font = F.bold, TextSize = 11, TextColor3 = COL.text, ZIndex = 8 }, "Retry Blocked / Failed")
    UI.stroke(b2, COL.border2, 1, 0.3); UI.stroke(b3, COL.border2, 1, 0.3)
    label(ctrl, { Text = "Safety: existing seated parts are never removed or replaced. New parts only go into empty sockets that pass Machine.FindSocket + CanSeat.", Font = F.med, TextSize = 9.5, TextColor3 = COL.dim, Position = UDim2.fromOffset(12, 133), Size = UDim2.new(1, -24, 0, 12), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })

    b1.Activated:Connect(function()
      task.spawn(function()
        pcall(State.scanNow)
        pcall(State.refreshActivePage)
        UI.toast("Scan complete — state refreshed from the game", COL.accent)
      end)
    end)
    b2.Activated:Connect(function()
      local n = 0
      for _, box in ipairs(State.boxList) do
        if not box.processed then
          if box.status == "Needs Manual Open" or box.status == "Opening" then box.status = "Ready to Unpack" end
          box.failCount = 0
          box.nextTry = 0
          n = n + 1
        end
      end
      State.log(string.format("Queued %d delivered box(es) for opening with the in-game unpack action.", n), "action")
      State.pageDirty.Assembly = true
      State.pageDirty.Inventory = true
      State.drawAssembly()
    end)
    b3.Activated:Connect(function()
      local n = 0
      for _, uid in ipairs(State.itemOrder) do
        local it = State.items[uid]
        if it and (it.status == "Failed" or it.status == "Retry" or it.status == "Blocked") then
          it.attempts = 0
          it.nextTry = 0
          it.blockedLogged = nil
          it.status = "Unpacked"
          n = n + 1
        end
      end
      for _, box in ipairs(State.boxList) do
        if not box.processed and box.status == "Needs Manual Open" then
          box.status = "Ready to Unpack"; box.failCount = 0; box.nextTry = 0; n = n + 1
        end
      end
      State.log(string.format("Retrying %d blocked/failed item(s) and box(es).", n), "action")
      State.pageDirty.Assembly = true
      State.pageDirty.Inventory = true
      State.drawAssembly()
    end)

    -- Rigs
    section("YOUR RIGS — LIVE INSPECTION", "Own lot only · " .. tostring(State.lot and State.lot.Name or "Lot"))
    local machines = State.getMachines()
    if #machines == 0 then
      local c = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 46), LayoutOrder = nextOrder(), ZIndex = 6 })
      UI.corner(c, 9)
      label(c, { Text = "No rig found on your lot. Unpack a computer case (for example Stanza Mini) to deploy a new rig, then parts will seat themselves in it.", Font = F.med, TextSize = 11, TextColor3 = COL.muted, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 7 })
    end
    for _, m in ipairs(machines) do
      local okS, socks = pcall(Machine.Sockets, m.parsed)
      if not okS or type(socks) ~= "table" then socks = {} end
      local cardH = 64 + #socks * 16 + 10
      local card = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, cardH), LayoutOrder = nextOrder(), ZIndex = 6 })
      UI.corner(card, 10)
      local running = m.running
      local accent = running and COL.green or COL.amber
      UI.stroke(card, accent, 1, 0.5)
      frame(card, { Position = UDim2.fromOffset(0, 10), Size = UDim2.fromOffset(3, cardH - 20), BackgroundColor3 = accent, ZIndex = 7 })
      label(card, { Text = string.format("%s  (%s)", tostring(m.title), tostring(m.uid)), Font = F.bold, TextSize = 14, TextColor3 = COL.text, Position = UDim2.fromOffset(12, 6), Size = UDim2.new(1, -140, 0, 20), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      local freeCount = 0
      for _, s in ipairs(socks) do if s.Part == nil then freeCount = freeCount + 1 end end
      label(card, { Text = string.format("%s · %d/%d sockets filled · %d free · seated parts are never removed", tostring(m.class or "?"), m.seatedCount or 0, #socks, freeCount), Font = F.med, TextSize = 10, TextColor3 = COL.dim, Position = UDim2.fromOffset(12, 25), Size = UDim2.new(1, -140, 0, 14), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      local stTxt = running and "Running" or ((m.need and tostring(m.need) ~= "") and ("Needs " .. tostring(m.need)) or "Powered off")
      local sc = UI.frame(card, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 8), Size = UDim2.fromOffset(116, 20), BackgroundColor3 = accent:Lerp(COL.ink, 0.8), ZIndex = 9 })
      UI.corner(sc, "pill"); UI.stroke(sc, accent, 1, 0.45)
      label(sc, { Text = stTxt, Font = F.bold, TextSize = 9.5, TextColor3 = accent, Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 10 })
      local metrics = string.format("Compute %s TF · Temp %s°C · Heat %s · Throttle %s · Blink %s", fmtNum(m.compute or 0), tostring(m.temp ~= nil and m.temp or "?"), tostring(m.heat or "?"), tostring(m.throttle or "?"), tostring(m.blink or "?"))
      label(card, { Text = metrics, Font = F.med, TextSize = 10.5, TextColor3 = running and COL.green or COL.muted, Position = UDim2.fromOffset(12, 42), Size = UDim2.new(1, running and -24 or -136, 0, 16), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      if not running then
        local pb = button(card, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 36), Size = UDim2.fromOffset(116, 24), BackgroundColor3 = COL.accentDark, Text = "Power On", Font = F.bold, TextSize = 11, TextColor3 = COL.text, ZIndex = 9 }, "Power On")
        pb.Activated:Connect(function()
          task.spawn(function()
            State.log(string.format("Requesting power on for %s (%s)...", tostring(m.title), tostring(m.uid)), "action")
            State.powerOnMachine(m, false)
            State.pageDirty.Assembly = true
            task.wait(0.3)
            pcall(State.scanNow)
          end)
        end)
      end
      local sy = 64
      for _, s in ipairs(socks) do
        local occupied = type(s.Part) == "table"
        local dot = frame(card, { Position = UDim2.fromOffset(14, sy + 5), Size = UDim2.fromOffset(6, 6), BackgroundColor3 = occupied and COL.green or COL.border2, ZIndex = 8 })
        UI.corner(dot, "pill")
        label(card, { Text = tostring(s.Path), Font = F.mono, TextSize = 10, TextColor3 = occupied and COL.text or COL.muted, Position = UDim2.fromOffset(26, sy), Size = UDim2.fromOffset(112, 16), ZIndex = 8 })
        local occText
        if occupied then
          local pid = s.Part.Id or s.Part.PartId
          occText = string.format("%s  [%s]", State.resolvePartName(pid, s.Kind), tostring(s.Part.Uid or "?"))
        else
          occText = "empty" .. ((s.Kind and s.Kind ~= "") and (" — accepts " .. tostring(s.Kind)) or "")
        end
        label(card, { Text = occText, Font = F.med, TextSize = 10, TextColor3 = occupied and COL.green or COL.dim, Position = UDim2.fromOffset(142, sy), Size = UDim2.new(1, -154, 0, 16), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
        sy = sy + 16
      end
    end

    -- Queue and blocked reasons
    section("ASSEMBLY QUEUE & BLOCKED ITEMS", "Auto-install " .. (State.autoInstall and "ON" or "OFF") .. " · worker " .. (State.workerBusy and "busy" or "idle"))
    local anyQ = false
    for _, uid in ipairs(State.itemOrder) do
      local it = State.items[uid]
      if it and (it.status == "Unpacked" or it.status == "Installing" or it.status == "Retry" or it.status == "Blocked" or it.status == "Failed") then
        anyQ = true
        local col = State.itemStatusColor(it.status)
        local row = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 40), LayoutOrder = nextOrder(), ZIndex = 6 })
        UI.corner(row, 9)
        UI.stroke(row, col, 1, 0.55)
        local ch = frame(row, { Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(86, 20), BackgroundColor3 = col:Lerp(COL.ink, 0.8), ZIndex = 8 })
        UI.corner(ch, "pill")
        label(ch, { Text = it.status, Font = F.bold, TextSize = 9.5, TextColor3 = col, Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 9 })
        label(row, { Text = it.name, Font = F.bold, TextSize = 11.5, TextColor3 = COL.text, Position = UDim2.fromOffset(104, 4), Size = UDim2.new(1, -116, 0, 16), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
        local why
        if it.status == "Unpacked" then why = "Queued — will seat in the next empty compatible socket (retry in progress)."
        elseif it.status == "Installing" then why = "Seating now into " .. tostring(it.machineTitle or "rig") .. " at " .. tostring(it.socketPath or "?") .. "..."
        else why = tostring(it.blockedReason or it.lastError or "waiting") end
        label(row, { Text = why, Font = F.med, TextSize = 10, TextColor3 = (it.status == "Failed") and COL.red or (it.status == "Blocked" and COL.amber or COL.muted), Position = UDim2.fromOffset(104, 21), Size = UDim2.new(1, -116, 0, 14), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      end
    end
    for _, box in ipairs(State.boxList) do
      if not box.processed and box.status == "Needs Manual Open" then
        anyQ = true
        local row = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 40), LayoutOrder = nextOrder(), ZIndex = 6 })
        UI.corner(row, 9); UI.stroke(row, COL.red, 1, 0.5)
        label(row, { Text = string.format("Box %s needs manual open — use Open in Inventory (or the game's interact key) and the panel will detect the contents.", tostring(box.uid)), Font = F.med, TextSize = 10.5, TextColor3 = COL.amber, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      end
    end
    if not anyQ then
      local c = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 42), LayoutOrder = nextOrder(), ZIndex = 6 })
      UI.corner(c, 9); UI.stroke(c, COL.border, 1, 0.35)
      label(c, { Text = "Nothing queued or blocked. Delivered boxes open automatically; released components install into free compatible sockets and are verified after each step.", Font = F.med, TextSize = 10.5, TextColor3 = COL.dim, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 7 })
    end

    list.CanvasPosition = prev
  end
end
-- Part 5d-1: Smart Build Advisor engine (premises helpers, socket enumeration, compatibility plans)
do
  local Advisor = State.advisor or {}
  State.advisor = Advisor
  Advisor._modelCache = Advisor._modelCache or {}
  Advisor._allModelCache = Advisor._allModelCache or {}

  local function safeRequire(path, fallback)
    local ok, mod = pcall(require, path)
    if ok and type(mod) == "table" then return mod end
    return fallback or {}
  end
  local BShop = safeRequire(RS.Balancing.Core.Shop, {})
  local BMoving = safeRequire(RS.Balancing.Core.Moving, {})
  local BBuild = safeRequire(RS.Balancing.Core.Build, {})
  local BEconomy = safeRequire(RS.Balancing.Core.Economy, {})
  -- MaxPending is the authoritative cap on simultaneous delivery orders; each product line is one order.
  Advisor.MaxPending = (type(BEconomy.Delivery) == "table" and tonumber(BEconomy.Delivery.MaxPending)) or 12

  local ORDER_FALLBACK = { "Garage", "Apartment", "SmallWarehouse", "BigWarehouse", "DesertHall" }
  local NAMES_FALLBACK = { Garage = "the garage", Apartment = "the apartment", SmallWarehouse = "the small warehouse", BigWarehouse = "the big warehouse", DesertHall = "the desert hall" }
  local DISPLAY = { Garage = "Garage", Apartment = "Apartment", SmallWarehouse = "Small Warehouse", BigWarehouse = "Big Warehouse", DesertHall = "Desert Hall" }

  Advisor.PremisesOrder = (type(BShop.PremisesOrder) == "table" and #BShop.PremisesOrder > 0) and table.clone(BShop.PremisesOrder) or table.clone(ORDER_FALLBACK)
  Advisor.PremisesNames = (type(BShop.PremisesNames) == "table" and next(BShop.PremisesNames)) and BShop.PremisesNames or NAMES_FALLBACK
  Advisor.MovingOrder = (type(BMoving.Order) == "table" and #BMoving.Order > 0) and table.clone(BMoving.Order) or { "Garage", "Apartment", "SmallWarehouse", "BigWarehouse" }
  Advisor.MovingPrices = (type(BMoving.Prices) == "table" and next(BMoving.Prices)) and BMoving.Prices or { Apartment = 25000, SmallWarehouse = 750000, BigWarehouse = 200000000 }
  Advisor.Land = (type(BBuild.Land) == "table" and next(BBuild.Land)) and BBuild.Land or { Price = 10000000000, NeedsGen = 7, NeedsPremises = "BigWarehouse" }

  Advisor.KIND_ORDER = { "Case", "Motherboard", "Cpu", "Cooler", "Ram", "Gpu", "Psu", "Storage", "Fan" }
  local KIND_SET = {}
  for _, k in ipairs(Advisor.KIND_ORDER) do KIND_SET[k] = true end
  Advisor.KIND_SET = KIND_SET

  function Advisor.displayPremises(tier)
    return DISPLAY[tier] or tostring(tier)
  end

  function Advisor.premisesRank(tier)
    for i, t in ipairs(Advisor.PremisesOrder) do
      if t == tier then return i end
    end
    return 0
  end

  function Advisor.ownedPremises(current, extraOwned)
    local owned = {}
    local r = Advisor.premisesRank(current)
    for i, t in ipairs(Advisor.PremisesOrder) do
      if (r > 0 and i <= r) or (type(extraOwned) == "table" and extraOwned[t]) then owned[t] = true end
    end
    return owned
  end

  function Advisor.premisesLockReason(tier, current, env)
    local r = Advisor.premisesRank(current)
    local tr = Advisor.premisesRank(tier)
    if tr > 0 and r >= tr then return "" end
    if type(env) == "table" and type(env.ExtraOwned) == "table" and env.ExtraOwned[tier] then return "" end
    local land = Advisor.Land or {}
    if tier == "DesertHall" then
      local needPrem = land.NeedsPremises or "BigWarehouse"
      local needGen = tonumber(land.NeedsGen) or 7
      local price = tonumber(land.Price) or 0
      local bits = {}
      if r < Advisor.premisesRank(needPrem) then bits[#bits + 1] = "reach " .. Advisor.displayPremises(needPrem) end
      bits[#bits + 1] = "buy desert land " .. money(price)
      bits[#bits + 1] = "Gen " .. tostring(needGen)
      bits[#bits + 1] = "complete site build phases"
      return "Locked — " .. table.concat(bits, "; ")
    end
    local prev = Advisor.PremisesOrder[math.max(1, tr - 1)]
    local price = tonumber(Advisor.MovingPrices[tier]) or 0
    if tr == r + 1 then
      return "Locked — move from " .. Advisor.displayPremises(current) .. " to " .. Advisor.displayPremises(tier) .. " for " .. money(price)
    end
    return "Locked — first reach " .. Advisor.displayPremises(prev) .. "; moving to " .. Advisor.displayPremises(tier) .. " costs " .. money(price)
  end

  function Advisor.rawHardware()
    if Advisor._rawHardware then return Advisor._rawHardware end
    local out = {}
    for _, it in ipairs(ALL_ITEMS or {}) do
      if type(it) == "table" and it.Id and KIND_SET[it.Kind] and it.Source == "Part" and not it.Exclusive and type(it.Row) == "table" then
        out[#out + 1] = it
      end
    end
    table.sort(out, function(a, b)
      local pa, pb = State.livePrice(a), State.livePrice(b)
      if pa ~= pb then return pa < pb end
      return tostring(a.Id) < tostring(b.Id)
    end)
    Advisor._rawHardware = out
    return out
  end

  function Advisor.priceToken()
    local bits = {}
    for _, it in ipairs(Advisor.rawHardware()) do
      bits[#bits + 1] = tostring(it.Id) .. "=" .. string.format("%.4f", State.livePrice(it))
    end
    return table.concat(bits, ";")
  end

  function Advisor.lineCost(price, qty)
    return State.roundMoney((tonumber(price) or 0) * math.max(0, math.floor(tonumber(qty) or 0)))
  end

  function Advisor.configCost(counts, byId)
    local total = 0
    for id, q in pairs(counts or {}) do
      local w = byId[id]
      if w then total = total + Advisor.lineCost(w.price, q) end
    end
    return State.roundMoney(total)
  end

  function Advisor.wrappersForModel(premises, gen, handBuilt, ignoreUnlock)
    local ctx = { Premises = premises, Gen = gen, HandBuilt = handBuilt or {} }
    local byKind = {}
    for _, k in ipairs(Advisor.KIND_ORDER) do byKind[k] = {} end
    for _, it in ipairs(Advisor.rawHardware()) do
      local unlocked = true
      if not ignoreUnlock then
        local ok, u = pcall(Economy.Unlocked, it, ctx)
        unlocked = ok and u == true
      end
      if unlocked then
        local w = { item = it, Id = it.Id, Name = it.Name, Kind = it.Kind, Row = it.Row, price = State.livePrice(it) }
        local list = byKind[it.Kind]
        list[#list + 1] = w
      end
    end
    for _, k in ipairs(Advisor.KIND_ORDER) do
      table.sort(byKind[k], function(a, b)
        if a.price ~= b.price then return a.price < b.price end
        return tostring(a.Id) < tostring(b.Id)
      end)
    end
    local byId = {}
    for _, k in ipairs(Advisor.KIND_ORDER) do
      for _, w in ipairs(byKind[k]) do byId[w.Id] = w end
    end
    local okM, maxQ = pcall(Economy.MaxQuantity, premises)
    local maxQty = (okM and tonumber(maxQ)) and math.max(1, math.floor(tonumber(maxQ))) or 10
    return byKind, byId, ctx, maxQty
  end

  function Advisor.freeSockets(model)
    local out = { Case = {}, Motherboard = {}, Cpu = {}, Cooler = {}, Ram = {}, Gpu = {}, Psu = {}, Storage = {}, Fan = {} }
    local ok, socks = pcall(Machine.Sockets, model)
    if not ok or type(socks) ~= "table" then return out, {} end
    for _, s in ipairs(socks) do
      if s.Part == nil and out[s.Kind] then
        local list = out[s.Kind]
        list[#list + 1] = s
      end
    end
    return out, socks
  end

  function Advisor.eligibleInfos(model, sockets, modules)
    local out = {}
    for _, s in ipairs(sockets or {}) do
      local list = {}
      for _, m in ipairs(modules or {}) do
        local ok, can = pcall(Machine.CanSeat, model, s.Path, m.Id)
        if ok and can == true then list[#list + 1] = m end
      end
      out[#out + 1] = { path = s.Path, sock = s, eligible = list }
    end
    return out
  end

  local function allEmpty(infos)
    for _, i in ipairs(infos) do if #i.eligible > 0 then return false end end
    return true
  end

  -- Enumerates every distinct multiset of modules seatable across sockets (empty sockets allowed).
  function Advisor.enumAssignments(infos, maxQty, minSize, maxSize)
    local use = {}
    for _, info in ipairs(infos) do
      if #info.eligible > 0 then use[#use + 1] = info end
    end
    if #use == 0 then return {} end
    local seen, results = {}, {}
    local counts, stack = {}, {}
    local size = 0
    local n = #use
    local function finish()
      if size < (minSize or 0) then return end
      if maxSize and size > maxSize then return end
      local keys = {}
      for id, c in pairs(counts) do keys[#keys + 1] = tostring(id) .. "=" .. tostring(c) end
      table.sort(keys)
      local key = table.concat(keys, "|")
      if seen[key] then return end
      seen[key] = true
      local assign, cc = {}, {}
      for i = 1, size do assign[i] = { path = stack[i][1], id = stack[i][2] } end
      for id, c in pairs(counts) do cc[id] = c end
      results[#results + 1] = { assign = assign, counts = cc, size = size, key = key }
    end
    local function rec(i)
      if i > n then finish(); return end
      rec(i + 1)
      local info = use[i]
      for _, m in ipairs(info.eligible) do
        local c = counts[m.Id] or 0
        if c < maxQty then
          counts[m.Id] = c + 1
          size = size + 1
          stack[size] = { info.path, m.Id }
          rec(i + 1)
          stack[size] = nil
          size = size - 1
          counts[m.Id] = c
        end
      end
    end
    rec(1)
    return results
  end

  local function chooseCheapest(list)
    local best
    for _, w in ipairs(list or {}) do
      if not best or w.price < best.price or (w.price == best.price and tostring(w.Id) < tostring(best.Id)) then best = w end
    end
    return best
  end

  local function seatOne(model, path, id)
    local ok, nm = pcall(Machine.Seat, model, path, id)
    if ok and type(nm) == "table" then return nm end
    return nil
  end

  function Advisor.seatBoardPair(caseW, boardW)
    local okN, m = pcall(Machine.New, caseW.Id)
    if not okN or type(m) ~= "table" then return nil end
    local free = Advisor.freeSockets(m)
    local boardSock = free.Motherboard and free.Motherboard[1]
    if not boardSock then return nil end
    local nm = seatOne(m, boardSock.Path, boardW.Id)
    if not nm then return nil end
    local free2, socks2 = Advisor.freeSockets(nm)
    local okS, summary = pcall(Machine.Summary, nm)
    summary = (okS and type(summary) == "table") and summary or {}
    local row = caseW.Row or {}
    local passive = summary.Passive == true or row.Passive == true
    local liquid = summary.Liquid == true or row.Liquid == true
    local openAir = summary.OpenAir == true or row.OpenAir == true
    local fanless = summary.Fanless == true
    if summary.Fanless == nil then fanless = row.Fanless == true or liquid or openAir end
    return {
      model = nm, sockets = socks2, free = free2, summary = summary,
      passive = passive, fanless = fanless, liquid = liquid, openAir = openAir,
      redundant = summary.Redundant == true or row.Redundant == true,
    }
  end

  local function aggregateGpuMetrics(cfg, byId)
    local compute, watts, ramNeed = 0, 0, 0
    for id, q in pairs(cfg.counts) do
      local w = byId[id]
      if w then
        compute = compute + (tonumber(w.Row.Compute) or 0) * q
        watts = watts + (tonumber(w.Row.Watts) or 0) * q
        ramNeed = ramNeed + (tonumber(w.Row.RamNeedGB) or 0) * q
      end
    end
    cfg.compute, cfg.watts, cfg.ramNeed = compute, watts, ramNeed
    cfg.cost = Advisor.configCost(cfg.counts, byId)
  end

  local function aggregateRamMetrics(cfg, byId)
    local gb, watts = 0, 0
    for id, q in pairs(cfg.counts) do
      local w = byId[id]
      if w then
        gb = gb + (tonumber(w.Row.RamGB) or 0) * q
        watts = watts + (tonumber(w.Row.Watts) or 0) * q
      end
    end
    cfg.gb, cfg.watts = gb, watts
    cfg.cost = Advisor.configCost(cfg.counts, byId)
  end

  local function aggregateFanMetrics(cfg, byId)
    local airflow, watts = 0, 0
    for id, q in pairs(cfg.counts) do
      local w = byId[id]
      if w then
        airflow = airflow + (tonumber(w.Row.Airflow) or 0) * q
        watts = watts + (tonumber(w.Row.Watts) or 0) * q
      end
    end
    cfg.airflow, cfg.watts = airflow, watts
    cfg.cost = Advisor.configCost(cfg.counts, byId)
  end

  local function aggregatePsuMetrics(cfg, byId)
    local capacity = 0
    for id, q in pairs(cfg.counts) do
      local w = byId[id]
      if w then capacity = capacity + (tonumber(w.Row.CapacityWatts) or 0) * q end
    end
    cfg.capacity, cfg.watts = capacity, 0
    cfg.cost = Advisor.configCost(cfg.counts, byId)
  end

  local function aggregateStorageMetrics(cfg, byId)
    local gb, watts = 0, 0
    for id, q in pairs(cfg.counts) do
      local w = byId[id]
      if w then
        gb = gb + (tonumber(w.Row.StorageGB) or 0) * q
        watts = watts + (tonumber(w.Row.Watts) or 0) * q
      end
    end
    cfg.gb, cfg.watts = gb, watts
    cfg.cost = Advisor.configCost(cfg.counts, byId)
  end

  function Advisor.partsFromAssignments(asg)
    local parts = {}
    local function add(id, n)
      if id then parts[id] = (parts[id] or 0) + (n or 1) end
    end
    add(asg.caseId, 1)
    add(asg.boardId, 1)
    for _, key in ipairs({ "cpu", "cooler", "gpu", "ram", "fan", "psu", "storage" }) do
      for _, a in ipairs(asg[key] or {}) do add(a.id, 1) end
    end
    return parts
  end

  function Advisor.assignmentsCost(asg, byId)
    return Advisor.configCost(Advisor.partsFromAssignments(asg), byId)
  end

  function Advisor.choosePsu(draw, psuConfigs)
    local best
    for _, p in ipairs(psuConfigs or {}) do
      if p.capacity >= draw then
        if not best or p.cost < best.cost or (p.cost == best.cost and p.capacity > best.capacity) then best = p end
      end
    end
    return best
  end

  -- Builds all compatible completion plans for one case + motherboard pair.
  function Advisor.buildPair(caseW, boardW, byKind, byId, maxQty)
    local base = Advisor.seatBoardPair(caseW, boardW)
    if not base then return nil end
    local info = {
      pairId = caseW.Id .. "|" .. boardW.Id,
      caseId = caseW.Id, boardId = boardW.Id,
      caseW = caseW, boardW = boardW, base = base,
      passive = base.passive, fanless = base.fanless, liquid = base.liquid, openAir = base.openAir, redundant = base.redundant,
      rawByPerf = {},
    }

    -- CPU plans: fill every required CPU socket (and at least one CPU). Every eligible CPU choice is
    -- enumerated because a lower-watt CPU can keep airflow or PSU capacity sufficient for more GPUs.
    local cpuInfos = Advisor.eligibleInfos(base.model, base.free.Cpu, byKind.Cpu)
    if #cpuInfos == 0 or allEmpty(cpuInfos) then return nil end
    local neededCpu = {}
    for _, inf in ipairs(cpuInfos) do
      if inf.sock.Need == true then
        if #inf.eligible == 0 then return nil end
        neededCpu[inf.path] = true
      end
    end
    local cpuConfigs = Advisor.enumAssignments(cpuInfos, maxQty, 1, nil)
    local cpuPlans = {}
    for _, cpuCfg in ipairs(cpuConfigs) do
      local filled = {}
      for _, a in ipairs(cpuCfg.assign) do filled[a.path] = true end
      local complete = true
      for p in pairs(neededCpu) do
        if not filled[p] then complete = false; break end
      end
      if complete then
        local stage = base.model
        for _, a in ipairs(cpuCfg.assign) do
          stage = seatOne(stage, a.path, a.id)
          if not stage then break end
        end
        if stage then
          local watts = 0
          for id, q in pairs(cpuCfg.counts) do
            local w = byId[id]
            if w then watts = watts + (tonumber(w.Row.Watts) or 0) * q end
          end
          cpuPlans[#cpuPlans + 1] = {
            assign = cpuCfg.assign, counts = cpuCfg.counts, stage = stage,
            cost = Advisor.configCost(cpuCfg.counts, byId), watts = watts,
          }
        end
      end
    end
    if #cpuPlans == 0 then return nil end
    table.sort(cpuPlans, function(a, b)
      if a.cost ~= b.cost then return a.cost < b.cost end
      if a.watts ~= b.watts then return a.watts < b.watts end
      local aid = a.assign[1] and a.assign[1].id or ""
      local bid = b.assign[1] and b.assign[1].id or ""
      if aid ~= bid then return tostring(aid) < tostring(bid) end
      return #a.assign < #b.assign
    end)

    local configured = false
    for _, cpuPlan in ipairs(cpuPlans) do
      local stage = cpuPlan.stage
      local sfree = Advisor.freeSockets(stage)

      -- Cooler (required unless case is Passive / liquid cooled); cheapest eligible, then lowest watts.
      local coolerAssign, coolerCounts, coolerWatts, coolerCost = {}, {}, 0, 0
      local coolerOk = true
      if not base.passive then
        local coolerInfos = Advisor.eligibleInfos(stage, sfree.Cooler, byKind.Cooler)
        local best
        for _, inf in ipairs(coolerInfos) do
          for _, w in ipairs(inf.eligible) do
            local watts = tonumber(w.Row.Watts) or 0
            if not best or w.price < best.w.price or (w.price == best.w.price and watts < best.watts) then
              best = { w = w, path = inf.path, watts = watts }
            end
          end
        end
        if not best then
          coolerOk = false
        else
          coolerAssign[1] = { path = best.path, id = best.w.Id }
          coolerCounts[best.w.Id] = 1
          coolerWatts = best.watts
          coolerCost = Advisor.configCost(coolerCounts, byId)
        end
      end

      if coolerOk then
        -- GPUs (at least one), RAM (at least one), PSUs, storage (at least one), fans.
        local gpuInfos = Advisor.eligibleInfos(stage, sfree.Gpu, byKind.Gpu)
        local gpuConfigs = Advisor.enumAssignments(gpuInfos, maxQty, 1, nil)
        local ramInfos = Advisor.eligibleInfos(stage, sfree.Ram, byKind.Ram)
        local ramConfigs = Advisor.enumAssignments(ramInfos, maxQty, 1, nil)
        local psuSockets = sfree.Psu or {}
        local psuInfos = Advisor.eligibleInfos(stage, psuSockets, byKind.Psu)
        local psuConfigs = Advisor.enumAssignments(psuInfos, maxQty, 1, nil)
        if base.redundant then
          local filtered = {}
          for _, c in ipairs(psuConfigs) do
            -- Redundant cases must have zero free PSU sockets at start.
            if c.size == #psuSockets then filtered[#filtered + 1] = c end
          end
          psuConfigs = filtered
        end
        local storageInfos = Advisor.eligibleInfos(stage, sfree.Storage, byKind.Storage)
        local storageConfigs = Advisor.enumAssignments(storageInfos, maxQty, 1, nil)
        local fanConfigs
        if base.fanless then
          fanConfigs = { { assign = {}, counts = {}, size = 0, key = "(fanless)", airflow = 0, watts = 0, cost = 0 } }
        else
          local fanInfos = Advisor.eligibleInfos(stage, sfree.Fan, byKind.Fan)
          fanConfigs = Advisor.enumAssignments(fanInfos, maxQty, 1, nil)
        end

        if #gpuConfigs > 0 and #ramConfigs > 0 and #psuConfigs > 0 and #storageConfigs > 0 and #fanConfigs > 0 then
          configured = true
          for _, c in ipairs(gpuConfigs) do aggregateGpuMetrics(c, byId) end
          table.sort(gpuConfigs, function(a, b)
            if a.compute ~= b.compute then return a.compute > b.compute end
            if a.cost ~= b.cost then return a.cost < b.cost end
            return a.key < b.key
          end)

          for _, c in ipairs(ramConfigs) do aggregateRamMetrics(c, byId) end
          table.sort(ramConfigs, function(a, b)
            if a.cost ~= b.cost then return a.cost < b.cost end
            if a.watts ~= b.watts then return a.watts < b.watts end
            if a.gb ~= b.gb then return a.gb > b.gb end
            return a.key < b.key
          end)

          for _, c in ipairs(psuConfigs) do aggregatePsuMetrics(c, byId) end
          table.sort(psuConfigs, function(a, b)
            if a.cost ~= b.cost then return a.cost < b.cost end
            if a.capacity ~= b.capacity then return a.capacity > b.capacity end
            return a.key < b.key
          end)

          for _, c in ipairs(storageConfigs) do aggregateStorageMetrics(c, byId) end
          table.sort(storageConfigs, function(a, b)
            if a.gb ~= b.gb then return a.gb > b.gb end
            if a.cost ~= b.cost then return a.cost < b.cost end
            return a.key < b.key
          end)
          local storageCore
          for _, c in ipairs(storageConfigs) do
            if c.size == 1 and (not storageCore or c.cost < storageCore.cost or (c.cost == storageCore.cost and c.watts < storageCore.watts)) then storageCore = c end
          end
          storageCore = storageCore or storageConfigs[1]

          for _, c in ipairs(fanConfigs) do aggregateFanMetrics(c, byId) end
          table.sort(fanConfigs, function(a, b)
            if a.airflow ~= b.airflow then return a.airflow > b.airflow end
            if a.cost ~= b.cost then return a.cost < b.cost end
            return a.key < b.key
          end)

          if not info.gpuConfigs then
            -- Analysis data (sockets / limits) does not depend on CPU choice; keep the first viable plan's sets.
            info.cpuAssign, info.cpuCounts, info.cpuWatts, info.cpuCost = cpuPlan.assign, cpuPlan.counts, cpuPlan.watts, cpuPlan.cost
            info.coolerAssign, info.coolerCounts, info.coolerWatts, info.coolerCost = coolerAssign, coolerCounts, coolerWatts, coolerCost
            info.gpuConfigs, info.ramConfigs, info.psuConfigs = gpuConfigs, ramConfigs, psuConfigs
            info.storageConfigs, info.storageCore, info.fanConfigs = storageConfigs, storageCore, fanConfigs
          end

          local fixedCost = State.roundMoney(caseW.price + boardW.price + cpuPlan.cost + coolerCost)
          local fixedWatts = (tonumber(caseW.Row.Watts) or 0) + (tonumber(boardW.Row.Watts) or 0) + cpuPlan.watts + coolerWatts

          local function planRamFor(needGB)
            -- Cost/watt Pareto frontier separately for RAM sets that meet and miss the needed capacity,
            -- so the cheapest full-performance option is never dropped by a same-watt partial option.
            local plans, seen = {}, {}
            local function add(c)
              if c and not seen[c.key] then seen[c.key] = true; plans[#plans + 1] = c end
            end
            local function frontier(met)
              local minWatts
              for _, c in ipairs(ramConfigs) do
                if (c.gb >= needGB) == met then
                  if not minWatts or c.watts < minWatts then add(c); minWatts = c.watts end
                end
              end
            end
            frontier(true)
            frontier(false)
            return plans
          end

          local function consider(gpuCfg, ramCfg, fanCfg, psuCfg, draw, perf)
            if perf <= 0 or not psuCfg then return end
            local cost = State.roundMoney(fixedCost + gpuCfg.cost + ramCfg.cost + fanCfg.cost + psuCfg.cost + storageCore.cost)
            local prev = info.rawByPerf[perf]
            if prev and prev.cost <= cost then return end
            info.rawByPerf[perf] = {
              pairId = info.pairId,
              assignments = {
                caseId = caseW.Id, boardId = boardW.Id,
                cpu = cpuPlan.assign, cooler = coolerAssign,
                gpu = gpuCfg.assign, ram = ramCfg.assign, fan = fanCfg.assign, psu = psuCfg.assign,
                storage = storageCore.assign,
              },
              cfg = { gpu = gpuCfg, ram = ramCfg, fan = fanCfg, psu = psuCfg, storage = storageCore },
              cost = cost, formulaPerf = perf, draw = draw,
            }
          end

          for _, gpuCfg in ipairs(gpuConfigs) do
            local ramPlans = planRamFor(gpuCfg.ramNeed or 0)
            for _, ramCfg in ipairs(ramPlans) do
              local ramFactor = (ramCfg.gb >= (gpuCfg.ramNeed or 0)) and 1 or 0.5
              local preFanDraw = fixedWatts + gpuCfg.watts + storageCore.watts + ramCfg.watts
              if base.fanless then
                local fc = fanConfigs[1]
                local draw = preFanDraw + fc.watts
                local psu = Advisor.choosePsu(draw, psuConfigs)
                consider(gpuCfg, ramCfg, fc, psu, draw, gpuCfg.compute * ramFactor)
              else
                for _, fc in ipairs(fanConfigs) do
                  local draw = preFanDraw + fc.watts
                  local airflowFactor = (fc.airflow >= draw) and 1 or 0.5
                  local psu = Advisor.choosePsu(draw, psuConfigs)
                  consider(gpuCfg, ramCfg, fc, psu, draw, gpuCfg.compute * ramFactor * airflowFactor)
                end
              end
            end
          end
        end
      end
    end

    if not configured then return nil end
    return info
  end
end
-- Part 5d-2: Smart Build Advisor engine (build validation, model cache, budget polish)
do
  local Advisor = State.advisor
  local ASSIGN_KEYS = { "cpu", "cooler", "gpu", "ram", "fan", "psu", "storage" }

  function Advisor.materialize(asg)
    if type(asg) ~= "table" or not asg.caseId or not asg.boardId then return nil, "bad assignments" end
    local okN, model = pcall(Machine.New, asg.caseId)
    if not okN or type(model) ~= "table" then return nil, "invalid case" end
    local function seat(path, id)
      if not path or not id then return false end
      local ok, nm = pcall(Machine.Seat, model, path, id)
      if not ok or type(nm) ~= "table" then return false end
      model = nm
      return true
    end
    local free = Advisor.freeSockets(model)
    local boardSock = free.Motherboard and free.Motherboard[1]
    if not boardSock or not seat(boardSock.Path, asg.boardId) then return nil, "board does not fit case" end
    for _, key in ipairs(ASSIGN_KEYS) do
      for _, a in ipairs(asg[key] or {}) do
        if not seat(a.path, a.id) then return nil, "cannot seat " .. tostring(key) .. " " .. tostring(a.id) end
      end
    end
    local ctx = { Power = true, Network = true, Coolant = true }
    local okBS, bsStart, needStart = pcall(Machine.BootCheck, model, ctx, true)
    if not okBS or bsStart ~= true then
      local id = type(needStart) == "table" and (needStart.Id or needStart.Reason) or needStart
      return nil, "start check failed: " .. tostring(id)
    end
    local okBR, bsRun, needRun = pcall(Machine.BootCheck, model, ctx, false)
    if not okBR or bsRun ~= true then
      local id = type(needRun) == "table" and (needRun.Id or needRun.Reason) or needRun
      return nil, "runtime check failed: " .. tostring(id)
    end
    local okSum, summary = pcall(Machine.Summary, model)
    if not okSum or type(summary) ~= "table" then return nil, "summary unavailable" end
    local okC, comp, breakdown = pcall(Machine.Compute, model, 1)
    if not okC or type(comp) ~= "number" then return nil, "compute unavailable" end
    return { model = model, summary = summary, compute = comp, breakdown = breakdown }
  end

  function Advisor.hbKey(hb)
    if type(hb) ~= "table" then return "" end
    local keys = {}
    for k, v in pairs(hb) do if v then keys[#keys + 1] = tostring(k) end end
    table.sort(keys)
    return table.concat(keys, ",")
  end

  local function addUnique(list, value)
    for _, v in ipairs(list) do if v == value then return end end
    list[#list + 1] = value
  end

  local function mergeAnalysis(model, caseW, boardW, info)
    local a = model.analysis
    addUnique(a.cases, caseW.Id)
    local b = a.boards[boardW.Id]
    if not b then
      local row = boardW.Row or {}
      local cpuSlots, ramSlots, gpuSlots = 0, 0, 0
      for _, s in ipairs(row.Sockets or {}) do
        if s.Kind == "Cpu" then cpuSlots = cpuSlots + 1
        elseif s.Kind == "Ram" then ramSlots = ramSlots + 1
        elseif s.Kind == "Gpu" then gpuSlots = gpuSlots + 1 end
      end
      b = { Id = boardW.Id, Name = boardW.Name, price = boardW.price, watts = tonumber(row.Watts) or 0, cpuSlots = cpuSlots, ramSlots = ramSlots, gpuSlots = gpuSlots, cases = {} }
      a.boards[boardW.Id] = b
    end
    addUnique(b.cases, caseW.Id)
    a.maxGpuSlots = math.max(a.maxGpuSlots, info.gpuSlots or 0)
    a.maxRamSlots = math.max(a.maxRamSlots, info.ramSlots or 0)
    a.maxRamGB = math.max(a.maxRamGB, info.maxRamGB or 0)
    a.maxCpuSockets = math.max(a.maxCpuSockets, info.cpuSlots or 0)
    a.maxPsuSlots = math.max(a.maxPsuSlots, info.psuSlots or 0)
    a.maxPsuCapacity = math.max(a.maxPsuCapacity, info.maxPsuCapacity or 0)
    a.maxStorageSlots = math.max(a.maxStorageSlots, info.storageSlots or 0)
    a.maxStorageGB = math.max(a.maxStorageGB, info.maxStorageGB or 0)
    a.maxFanSlots = math.max(a.maxFanSlots, info.fanSlots or 0)
    a.maxAirflow = math.max(a.maxAirflow, info.maxAirflow or 0)
    a.caseCount = #a.cases
    if caseW.Row.Liquid then a.hasLiquid = true end
    if caseW.Row.OpenAir then a.hasOpenAir = true end
    if caseW.Row.Passive then a.hasPassive = true end
    if caseW.Row.Redundant then a.hasRedundant = true end
    if caseW.Row.Form == "Server" or boardW.Row.Form == "Server" then a.hasServer = true end
  end

  local function maxField(configs, field)
    local m = 0
    for _, c in ipairs(configs or {}) do
      local v = tonumber(c[field]) or 0
      if v > m then m = v end
    end
    return m
  end

  local function analyzeFromPair(model, pair)
    local info = {
      cpuSlots = 0, gpuSlots = maxField(pair.gpuConfigs, "size"),
      ramSlots = maxField(pair.ramConfigs, "size"), maxRamGB = maxField(pair.ramConfigs, "gb"),
      psuSlots = maxField(pair.psuConfigs, "size"), maxPsuCapacity = maxField(pair.psuConfigs, "capacity"),
      storageSlots = maxField(pair.storageConfigs, "size"), maxStorageGB = maxField(pair.storageConfigs, "gb"),
      fanSlots = pair.fanless and 0 or maxField(pair.fanConfigs, "size"), maxAirflow = pair.fanless and 0 or maxField(pair.fanConfigs, "airflow"),
    }
    for _, a in ipairs(pair.cpuAssign or {}) do info.cpuSlots = info.cpuSlots + 1 end
    -- Use board/case sockets for the CPU socket count (required sockets may be fewer than total).
    local free = pair.base and pair.base.free or { Cpu = {} }
    info.cpuSlots = #(free.Cpu or {})
    mergeAnalysis(model, pair.caseW, pair.boardW, info)
  end

  local function analyzeStructural(model, caseW, boardW, base)
    local free = base.free or {}
    local function collect(socks, modules, field)
      local slots, maxSum, maxOne = 0, 0, 0
      for _, s in ipairs(socks or {}) do
        local best = 0
        for _, m in ipairs(modules or {}) do
          local ok, can = pcall(Machine.CanSeat, base.model, s.Path, m.Id)
          if ok and can == true then
            local v = tonumber(m.Row and m.Row[field]) or 0
            if v > best then best = v end
          end
        end
        if best > 0 or field == "none" then
          slots = slots + 1
          maxSum = maxSum + best
          if best > maxOne then maxOne = best end
        end
      end
      return slots, maxSum, maxOne
    end
    local cpuSlots = collect(free.Cpu, model.byKind.Cpu, "none")
    local gpuSlots = collect(free.Gpu, model.byKind.Gpu, "Compute")
    local ramSlots, maxRamGB = collect(free.Ram, model.byKind.Ram, "RamGB")
    local psuSlots, maxPsuCapacity = collect(free.Psu, model.byKind.Psu, "CapacityWatts")
    local storageSlots, maxStorageGB = collect(free.Storage, model.byKind.Storage, "StorageGB")
    local fanSlots, maxAirflow = 0, 0
    if not base.fanless then fanSlots, maxAirflow = collect(free.Fan, model.byKind.Fan, "Airflow") end
    mergeAnalysis(model, caseW, boardW, {
      cpuSlots = cpuSlots, gpuSlots = gpuSlots, ramSlots = ramSlots, maxRamGB = maxRamGB,
      psuSlots = psuSlots, maxPsuCapacity = maxPsuCapacity, storageSlots = storageSlots,
      maxStorageGB = maxStorageGB, fanSlots = fanSlots, maxAirflow = maxAirflow,
    })
  end

  local totalQty
  local function buildModel(premises, gen, handBuilt, token, ignoreUnlock)
    local byKind, byId, ctx, maxQty = Advisor.wrappersForModel(premises, gen, handBuilt, ignoreUnlock)
    local model = {
      premises = premises, gen = gen, handBuilt = handBuilt, token = token, ignoreUnlock = ignoreUnlock == true,
      byKind = byKind, byId = byId, ctx = ctx, maxQty = maxQty,
      pairsById = {}, entries = {},
      analysis = {
        boards = {}, boardList = {}, cases = {},
        maxGpuSlots = 0, maxRamSlots = 0, maxRamGB = 0, maxCpuSockets = 0,
        maxPsuSlots = 0, maxPsuCapacity = 0, maxStorageSlots = 0, maxStorageGB = 0,
        maxFanSlots = 0, maxAirflow = 0, caseCount = 0,
      },
    }
    local bestByPerf = {}
    for _, caseW in ipairs(byKind.Case) do
      for _, boardW in ipairs(byKind.Motherboard) do
        local pair = Advisor.buildPair(caseW, boardW, byKind, byId, maxQty)
        if pair then
          model.pairsById[pair.pairId] = pair
          analyzeFromPair(model, pair)
          for _, cand in pairs(pair.rawByPerf) do
            local val = Advisor.materialize(cand.assignments)
            if val then
              local actualPerf = val.compute
              local cost = Advisor.assignmentsCost(cand.assignments, byId)
              local prev = bestByPerf[actualPerf]
              if not prev or cost < prev.cost then
                cand.perf = actualPerf
                cand.cost = cost
                cand.summary = val.summary
                cand.parts = Advisor.partsFromAssignments(cand.assignments)
                local units, lines = totalQty(cand.parts)
                cand.componentCount, cand.lineCount = units, lines
                bestByPerf[actualPerf] = cand
              end
            end
          end
        else
          local base = Advisor.seatBoardPair(caseW, boardW)
          if base then analyzeStructural(model, caseW, boardW, base) end
        end
      end
    end
    for _, b in pairs(model.analysis.boards) do model.analysis.boardList[#model.analysis.boardList + 1] = b end
    table.sort(model.analysis.boardList, function(a, b)
      if a.price ~= b.price then return a.price < b.price end
      return tostring(a.Id) < tostring(b.Id)
    end)
    table.sort(model.analysis.cases)
    for _, cand in pairs(bestByPerf) do model.entries[#model.entries + 1] = cand end
    table.sort(model.entries, function(a, b)
      if a.perf ~= b.perf then return a.perf > b.perf end
      if a.cost ~= b.cost then return a.cost < b.cost end
      return tostring(a.pairId) < tostring(b.pairId)
    end)
    return model
  end

  function Advisor.getModel(premises, gen, handBuilt, token, ignoreUnlock)
    local cache = ignoreUnlock and Advisor._allModelCache or Advisor._modelCache
    local key = tostring(premises) .. "|" .. tostring(gen) .. "|" .. Advisor.hbKey(handBuilt) .. "|" .. tostring(token)
    local model = cache[key]
    if not model then
      model = buildModel(premises, gen, handBuilt, token, ignoreUnlock == true)
      cache[key] = model
    end
    return model
  end

  function Advisor.copyAssignments(asg)
    local out = { caseId = asg.caseId, boardId = asg.boardId }
    for _, key in ipairs(ASSIGN_KEYS) do
      local dst = {}
      for i, a in ipairs(asg[key] or {}) do dst[i] = { path = a.path, id = a.id } end
      out[key] = dst
    end
    return out
  end

  local function replacedAssignments(asg, key, newList)
    local out = { caseId = asg.caseId, boardId = asg.boardId }
    for _, k in ipairs(ASSIGN_KEYS) do
      local dst = {}
      local src = (k == key) and newList or asg[k] or {}
      for i, a in ipairs(src) do dst[i] = { path = a.path, id = a.id } end
      out[k] = dst
    end
    return out
  end

  totalQty = function(parts)
    local units, lines = 0, 0
    for _, q in pairs(parts) do units = units + q; lines = lines + 1 end
    return units, lines
  end

  function Advisor.resultFromAssignments(asg, model, cash, val, core)
    local parts = Advisor.partsFromAssignments(asg)
    local cost = Advisor.assignmentsCost(asg, model.byId)
    local units, lines = totalQty(parts)
    local summary = val.summary
    return {
      pairId = asg.caseId .. "|" .. asg.boardId,
      caseId = asg.caseId, boardId = asg.boardId,
      assignments = asg, parts = parts,
      cost = cost, perf = val.compute, summary = summary,
      remaining = math.max(0, State.roundMoney((cash or 0) - cost)),
      utilization = (cash and cash > 0) and (cost / cash * 100) or 0,
      componentCount = units, lineCount = lines,
      polished = true, coreCost = core and core.cost or cost,
      corePerf = core and core.perf or val.compute,
    }
  end

  function Advisor.polish(core, model, cash, maxLines)
    if not core then return nil end
    if maxLines and (core.lineCount or 0) > maxLines then return nil end
    local pair = model.pairsById[core.pairId]
    if not pair then return nil end
    local asg = Advisor.copyAssignments(core.assignments)
    local cfg = { gpu = core.cfg.gpu, ram = core.cfg.ram, fan = core.cfg.fan, psu = core.cfg.psu, storage = core.cfg.storage }
    local current = { val = Advisor.materialize(asg), cost = core.cost, perf = core.perf }
    if not current.val then return nil end
    local bestPerf = core.perf
    local function tryAssign(newAsg)
      local val = Advisor.materialize(newAsg)
      if not val then return nil end
      if val.compute + 0.000001 < bestPerf then return nil end
      local cost = Advisor.assignmentsCost(newAsg, model.byId)
      if cost > cash + 0.000001 then return nil end
      if maxLines then
        local _, lines = totalQty(Advisor.partsFromAssignments(newAsg))
        if lines > maxLines then return nil end
      end
      return val, cost
    end

    -- 1. PSU headroom target: at least 15% above live draw.
    do
      local draw = (current.val.summary and tonumber(current.val.summary.Draw)) or 0
      local target = draw * 1.15
      if (cfg.psu.capacity or 0) < target then
        local cands = {}
        for _, p in ipairs(pair.psuConfigs or {}) do
          if p.capacity >= target and p.capacity > (cfg.psu.capacity or 0) then cands[#cands + 1] = p end
        end
        table.sort(cands, function(a, b)
          if a.cost ~= b.cost then return a.cost < b.cost end
          if a.capacity ~= b.capacity then return a.capacity < b.capacity end
          return a.key < b.key
        end)
        for _, p in ipairs(cands) do
          local newAsg = replacedAssignments(asg, "psu", p.assign)
          local val, cost = tryAssign(newAsg)
          if val then
            asg, cfg.psu, current = newAsg, p, { val = val, cost = cost, perf = val.compute }
            bestPerf = math.max(bestPerf, val.compute)
            break
          end
        end
      end
    end

    -- 2. Max RAM capacity affordable without losing performance.
    do
      local cands = {}
      for _, r in ipairs(pair.ramConfigs or {}) do
        if r.gb > (cfg.ram.gb or 0) then cands[#cands + 1] = r end
      end
      table.sort(cands, function(a, b)
        if a.gb ~= b.gb then return a.gb > b.gb end
        if a.cost ~= b.cost then return a.cost < b.cost end
        if a.watts ~= b.watts then return a.watts < b.watts end
        return a.key < b.key
      end)
      for _, r in ipairs(cands) do
        local newAsg = replacedAssignments(asg, "ram", r.assign)
        local val, cost = tryAssign(newAsg)
        if val then
          asg, cfg.ram, current = newAsg, r, { val = val, cost = cost, perf = val.compute }
          bestPerf = math.max(bestPerf, val.compute)
          break
        end
      end
    end

    -- 3. Best storage capacity affordable without losing performance.
    do
      local cands = {}
      for _, s in ipairs(pair.storageConfigs or {}) do
        if s.gb > (cfg.storage.gb or 0) then cands[#cands + 1] = s end
      end
      table.sort(cands, function(a, b)
        if a.gb ~= b.gb then return a.gb > b.gb end
        if a.cost ~= b.cost then return a.cost < b.cost end
        return a.key < b.key
      end)
      for _, s in ipairs(cands) do
        local newAsg = replacedAssignments(asg, "storage", s.assign)
        local val, cost = tryAssign(newAsg)
        if val then
          asg, cfg.storage, current = newAsg, s, { val = val, cost = cost, perf = val.compute }
          bestPerf = math.max(bestPerf, val.compute)
          break
        end
      end
    end

    -- 4. Optimal airflow / fan fill for non-fanless cases.
    if not pair.fanless then
      local cands = {}
      for _, f in ipairs(pair.fanConfigs or {}) do
        if (f.airflow or 0) > (cfg.fan.airflow or 0) then cands[#cands + 1] = f end
      end
      table.sort(cands, function(a, b)
        if a.airflow ~= b.airflow then return a.airflow > b.airflow end
        if a.cost ~= b.cost then return a.cost < b.cost end
        return a.key < b.key
      end)
      for _, f in ipairs(cands) do
        local newAsg = replacedAssignments(asg, "fan", f.assign)
        local val, cost = tryAssign(newAsg)
        if val then
          asg, cfg.fan, current = newAsg, f, { val = val, cost = cost, perf = val.compute }
          bestPerf = math.max(bestPerf, val.compute)
          break
        end
      end
    end

    local res = Advisor.resultFromAssignments(asg, model, cash, current.val, core)
    res.cfg = cfg
    return res
  end
end
-- Part 5d-3: Smart Build Advisor engine (query, alternatives, selection apply)
do
  local Advisor = State.advisor

  local function copyMap(src)
    local out = {}
    for k, v in pairs(src or {}) do out[k] = v end
    return out
  end
  Advisor.copyMap = copyMap

  local KIND_RANK = {}
  for i, k in ipairs(Advisor.KIND_ORDER) do KIND_RANK[k] = i end

  function Advisor.partsList(parts, byId)
    local list = {}
    for id, qty in pairs(parts or {}) do
      local w = byId and byId[id]
      if w then
        list[#list + 1] = {
          id = id, name = w.Name, kind = w.Kind, qty = qty, unitPrice = w.price,
          lineCost = Advisor.lineCost(w.price, qty), row = w.Row,
        }
      end
    end
    table.sort(list, function(a, b)
      local ra, rb = KIND_RANK[a.kind] or 99, KIND_RANK[b.kind] or 99
      if ra ~= rb then return ra < rb end
      if a.lineCost ~= b.lineCost then return a.lineCost > b.lineCost end
      return tostring(a.id) < tostring(b.id)
    end)
    return list
  end

  function Advisor.shortText(parts, byId, limit)
    local list = Advisor.partsList(parts, byId)
    local bits = {}
    for i, it in ipairs(list) do
      if limit and i > limit then bits[#bits + 1] = "+" .. tostring(#list - limit) .. " more"; break end
      bits[#bits + 1] = tostring(it.qty) .. "x " .. tostring(it.name)
    end
    return table.concat(bits, " · ")
  end

  local function livePending()
    local d = getData()
    local orders = (d and d.Economy and d.Economy.Orders) or {}
    return #orders
  end

  function Advisor.liveEnv()
    local ctx = unlockContext()
    return {
      Cash = getCash(), Gen = tonumber(ctx.Gen) or 0, HandBuilt = ctx.HandBuilt or {},
      CurrentPremises = ctx.Premises, Pending = livePending(),
    }
  end

  local function fitsLines(e, maxLines)
    return e ~= nil and (not maxLines or (e.lineCount or 0) <= maxLines)
  end

  function Advisor.selectBestCore(entries, cash, maxLines)
    for _, entry in ipairs(entries or {}) do
      if fitsLines(entry, maxLines) and entry.cost <= cash + 0.000001 then return entry end
    end
    return nil
  end

  local function entryBrief(entry, model, cash, label)
    if not entry then return nil end
    local remaining = math.max(0, State.roundMoney(cash - entry.cost))
    local shortfall = math.max(0, State.roundMoney(entry.cost - cash))
    return {
      label = label, perf = entry.perf, cost = entry.cost, remaining = remaining, shortfall = shortfall,
      utilization = (cash and cash > 0) and (entry.cost / cash * 100) or 0,
      parts = copyMap(entry.parts), partsList = Advisor.partsList(entry.parts, model.byId),
      pairId = entry.pairId, caseId = entry.caseId, boardId = entry.boardId,
      summary = entry.summary, shortText = Advisor.shortText(entry.parts, model.byId, 5),
    }
  end

  local function annotateUnlocks(brief, model, target, gen, handBuilt)
    if not brief then return nil end
    local ctx = { Premises = target, Gen = gen, HandBuilt = handBuilt or {} }
    local issues, seen = {}, {}
    for id in pairs(brief.parts or {}) do
      local w = model.byId[id]
      if w then
        local ok, unlocked, code, msg = pcall(Economy.Unlocked, w.item, ctx)
        if not (ok and unlocked == true) then
          local text = (type(msg) == "string" and msg ~= "" and msg) or tostring(code or "Locked")
          if not seen[text] then seen[text] = true; issues[#issues + 1] = text end
        end
      end
    end
    brief.unlockIssues = issues
    brief.needsUnlock = #issues > 0
    brief.unlockText = #issues > 0 and table.concat(issues, "; ") or ""
    return brief
  end

  local function altByPerf(entries, cash, recommendedPerf, maxLines)
    local bestRatio, bestEntry
    for _, e in ipairs(entries or {}) do
      if fitsLines(e, maxLines) and e.cost <= cash + 0.000001 and e.perf > 0 and e.cost > 0 then
        local ratio = e.perf / e.cost
        if not bestRatio or ratio > bestRatio + 0.0000001 or (math.abs(ratio - bestRatio) <= 0.0000001 and e.perf > (bestEntry and bestEntry.perf or 0)) then
          bestRatio, bestEntry = ratio, e
        end
      end
    end
    return bestEntry, bestRatio
  end

  local function findAlternative(entries, cash, recommendedPerf, maxLines)
    for _, e in ipairs(entries or {}) do
      if fitsLines(e, maxLines) and e.cost <= cash + 0.000001 and e.perf < (recommendedPerf or math.huge) - 0.000001 then return e end
    end
    return nil
  end

  local function cheapestEntry(entries, predicate)
    local best
    for _, e in ipairs(entries or {}) do
      if (not predicate or predicate(e)) and (not best or e.cost < best.cost or (e.cost == best.cost and e.perf > best.perf)) then best = e end
    end
    return best
  end

  local function bestWithin(entries, cap, excludePerf, maxLines)
    for _, e in ipairs(entries or {}) do
      if fitsLines(e, maxLines) and e.cost <= cap + 0.000001 and (not excludePerf or e.perf < excludePerf - 0.000001) then return e end
    end
    return nil
  end

  function Advisor.query(opts)
    opts = type(opts) == "table" and opts or {}
    local live = Advisor.liveEnv()
    local cash = tonumber(opts.Cash) or live.Cash
    local gen = tonumber(opts.Gen) or live.Gen
    local hand = opts.HandBuilt ~= nil and opts.HandBuilt or live.HandBuilt
    local current = opts.CurrentPremises or live.CurrentPremises
    local target = opts.TargetPremises or opts.Premises or current
    if Advisor.premisesRank(target) == 0 then target = current end
    local pending = tonumber(opts.Pending) or live.Pending
    -- Each product line is one delivery order; only configurations that fit the remaining pending-order slots can be selected as-is.
    local maxPending = tonumber(Advisor.MaxPending) or 12
    local maxLines = math.max(0, maxPending - (tonumber(pending) or 0))
    local token = Advisor.priceToken()
    local owned = Advisor.ownedPremises(current, opts.ExtraOwned)
    local simulated = false
    if opts.Cash ~= nil and math.abs((tonumber(opts.Cash) or 0) - live.Cash) > 0.005 then simulated = true end
    if opts.Gen ~= nil and tonumber(opts.Gen) ~= live.Gen then simulated = true end
    if opts.CurrentPremises ~= nil and opts.CurrentPremises ~= live.CurrentPremises then simulated = true end
    if opts.HandBuilt ~= nil and Advisor.hbKey(opts.HandBuilt) ~= Advisor.hbKey(live.HandBuilt) then simulated = true end
    if opts.Pending ~= nil and tonumber(opts.Pending) ~= live.Pending then simulated = true end
    if opts.Simulated == true then simulated = true end

    local premisesRows = {}
    local targetModel
    for _, tier in ipairs(Advisor.PremisesOrder) do
      local model = Advisor.getModel(tier, gen, hand, token, opts.IgnoreUnlock == true)
      if tier == target then targetModel = model end
      local tierOwned = owned[tier] == true
      local lockReason = tierOwned and "" or Advisor.premisesLockReason(tier, current, opts)
      local bestCoreRow = Advisor.selectBestCore(model.entries, cash, maxLines)
      local best = bestCoreRow and (Advisor.polish(bestCoreRow, model, cash, maxLines) or bestCoreRow) or nil
      local a = model.analysis
      premisesRows[#premisesRows + 1] = {
        tier = tier, name = Advisor.displayPremises(tier), owned = tierOwned, current = (tier == current),
        selected = (tier == target), locked = not tierOwned, lockReason = lockReason,
        bestPerf = best and best.perf or 0, bestCost = best and best.cost or 0,
        hasBest = best ~= nil,
        limits = {
          boards = a.boardList, cases = a.cases, caseCount = a.caseCount,
          maxGpuSlots = a.maxGpuSlots, maxRamSlots = a.maxRamSlots, maxRamGB = a.maxRamGB,
          maxCpuSockets = a.maxCpuSockets, maxPsuSlots = a.maxPsuSlots, maxPsuCapacity = a.maxPsuCapacity,
          maxStorageSlots = a.maxStorageSlots, maxStorageGB = a.maxStorageGB,
          maxFanSlots = a.maxFanSlots, maxAirflow = a.maxAirflow,
          hasLiquid = a.hasLiquid == true, hasOpenAir = a.hasOpenAir == true, hasServer = a.hasServer == true,
          hasPassive = a.hasPassive == true, hasRedundant = a.hasRedundant == true,
        },
      }
    end
    if not targetModel then targetModel = Advisor.getModel(current, gen, hand, token, opts.IgnoreUnlock == true) end

    local bestCore = Advisor.selectBestCore(targetModel.entries, cash, maxLines)
    local recommended = bestCore and Advisor.polish(bestCore, targetModel, cash, maxLines) or nil
    if recommended and maxLines and (recommended.lineCount or 0) > maxLines then recommended = nil end
    if recommended then
      recommended.partsList = Advisor.partsList(recommended.parts, targetModel.byId)
      recommended.shortText = Advisor.shortText(recommended.parts, targetModel.byId, 6)
      recommended.cost = State.roundMoney(recommended.cost)
      recommended.remaining = math.max(0, State.roundMoney(cash - recommended.cost))
      recommended.utilization = cash > 0 and (recommended.cost / cash * 100) or 0
    end
    local recPerf = recommended and recommended.perf or 0

    local bestValue, valueRatio = altByPerf(targetModel.entries, cash, recPerf, maxLines)
    local strongestAlt = findAlternative(targetModel.entries, cash, recPerf, maxLines)
    local midCap = cash * 0.6
    local midEntry = bestWithin(targetModel.entries, midCap, nil, maxLines)
    if midEntry and recommended and math.abs(midEntry.cost - recommended.cost) < 0.000001 then
      midEntry = bestWithin(targetModel.entries, midCap, recommended.perf, maxLines)
    elseif midEntry and midEntry.perf == recPerf and recommended then
      midEntry = bestWithin(targetModel.entries, midCap, recommended.perf, maxLines)
    end
    if not midEntry then midEntry = bestWithin(targetModel.entries, midCap, nil, maxLines) end
    local cheapest = cheapestEntry(targetModel.entries, function(e) return fitsLines(e, maxLines) end)

    -- Next higher-performance configuration: try unlocked first, then annotate catalogue-wide preview.
    local nextEntry = cheapestEntry(targetModel.entries, function(e) return fitsLines(e, maxLines) and e.perf > recPerf + 0.000001 end)
    local nextBrief
    if nextEntry then
      nextBrief = entryBrief(nextEntry, targetModel, cash, "Next upgrade")
      nextBrief.needsUnlock = false
      nextBrief.unlockIssues = {}
      nextBrief.unlockText = ""
    else
      local allModel = Advisor.getModel(target, gen, hand, token, true)
      local upEntry = cheapestEntry(allModel.entries, function(e) return fitsLines(e, maxLines) and e.perf > recPerf + 0.000001 end)
      if upEntry then
        nextBrief = entryBrief(upEntry, allModel, cash, "Next upgrade")
        annotateUnlocks(nextBrief, allModel, target, gen, hand)
        if not owned[target] then
          local lr = Advisor.premisesLockReason(target, current, opts)
          nextBrief.needsUnlock = true
          nextBrief.unlockIssues[#nextBrief.unlockIssues + 1] = lr
          nextBrief.unlockText = (#nextBrief.unlockIssues > 0) and table.concat(nextBrief.unlockIssues, "; ") or lr
        end
      end
    end
    if nextBrief then
      nextBrief.extraCost = math.max(0, State.roundMoney(nextBrief.cost - cash))
      nextBrief.cheaper = nextBrief.cost <= cash + 0.000001
    end

    local alternatives = {
      bestOverall = recommended and {
        label = "Best overall performance · Recommended", perf = recommended.perf, cost = recommended.cost,
        remaining = recommended.remaining, shortfall = 0, parts = copyMap(recommended.parts),
        partsList = recommended.partsList, shortText = recommended.shortText, caseId = recommended.caseId,
        boardId = recommended.boardId, pairId = recommended.pairId, summary = recommended.summary, isRecommended = true,
      } or nil,
      bestPerDollar = bestValue and entryBrief(bestValue, targetModel, cash, "Best performance per dollar") or nil,
      bestPerDollarRatio = valueRatio,
      strongestAlternative = strongestAlt and entryBrief(strongestAlt, targetModel, cash, "Strongest affordable alternative") or nil,
      bestAffordable = midEntry and entryBrief(midEntry, targetModel, cash, "Best affordable configuration (60% budget)") or nil,
      cheapestComplete = cheapest and entryBrief(cheapest, targetModel, cash, "Lowest-cost complete build") or nil,
      nextUpgrade = nextBrief,
    }

    local targetOwned = owned[target] == true
    local canSelect, selectBlockReason = false, ""
    if not recommended then
      if maxLines <= 0 then
        selectBlockReason = string.format("Pending order limit reached (%d of %d) — wait for deliveries before ordering", tonumber(pending) or 0, maxPending)
      elseif not cheapest then
        selectBlockReason = string.format("No complete build fits in the %d remaining order slot(s)", maxLines)
      else
        selectBlockReason = "No complete compatible build fits the current budget"
      end
    elseif not targetOwned then
      selectBlockReason = "Preview only — " .. (Advisor.premisesLockReason(target, current, opts) ~= "" and Advisor.premisesLockReason(target, current, opts) or "premises is locked")
    elseif State.busyPurchase then
      selectBlockReason = "Purchase in progress — please wait"
    elseif simulated then
      selectBlockReason = "Preview only — simulated environment differs from live game state"
    else
      local okPre, total, units, ids, reason = State.preflightSelected(copyMap(recommended.parts), live.Cash)
      if okPre then
        canSelect = true
      else
        selectBlockReason = "Live eligibility check failed: " .. tostring(reason or "not available")
      end
    end

    local summary = {
      cash = cash, totalCost = recommended and recommended.cost or 0,
      remaining = recommended and recommended.remaining or cash,
      utilization = recommended and recommended.utilization or 0,
      componentCount = recommended and recommended.componentCount or 0,
      lineCount = recommended and recommended.lineCount or 0,
      performance = recPerf,
      deliveryNote = "No delivery fee, shipping, tax or handling charge applies: Economy.CanBuy charges only Round(price × qty); delivery only takes time.",
      purchaseNote = "Select Recommended Build only fills Selected Items. Nothing is purchased until you press Purchase Selected Items.",
    }

    return {
      target = target, currentPremises = current, owned = owned, simulated = simulated,
      live = live, pending = pending, priceToken = token,
      maxLines = maxLines, maxPending = maxPending,
      premises = premisesRows, selectedPremises = premisesRows[tonumber(Advisor.premisesRank(target)) or 1],
      recommended = recommended, alternatives = alternatives, summary = summary,
      canSelect = canSelect, selectBlockReason = selectBlockReason,
      nextUpgrade = nextBrief,
    }
  end

  function Advisor.selectRecommendedBuild(targetPremises)
    if State.busyPurchase then
      if State.UI and State.UI.toast then State.UI.toast("Purchase in progress — please wait", COL.amber) end
      return false, "busy"
    end
    local live = Advisor.liveEnv()
    local target = targetPremises or Advisor.selectedTier or live.CurrentPremises
    if Advisor.premisesRank(target) == 0 then target = live.CurrentPremises end
    local res = Advisor.query({ TargetPremises = target })
    local rec = res and res.recommended
    if not rec then
      local msg = res and res.selectBlockReason or "No complete compatible build fits the current budget"
      if State.UI and State.UI.toast then State.UI.toast(msg, COL.red) end
      if State.log then State.log("Advisor: cannot select build — " .. msg, "warn") end
      return false, msg
    end
    if not res.canSelect then
      local msg = res.selectBlockReason ~= "" and res.selectBlockReason or "Build is not selectable right now"
      if State.UI and State.UI.toast then State.UI.toast(msg, COL.amber) end
      if State.log then State.log("Advisor: " .. msg, "warn") end
      return false, msg
    end
    -- Re-check real compatibility on a freshly seated model.
    local val, err = Advisor.materialize(rec.assignments)
    if not val then
      local msg = "Compatibility re-check failed: " .. tostring(err)
      if State.UI and State.UI.toast then State.UI.toast(msg, COL.red) end
      if State.log then State.log("Advisor: " .. msg, "error") end
      return false, msg
    end
    -- Fresh authoritative preflight (live cash, live unlocks, live prices, pending orders, max qty).
    local parts = copyMap(rec.parts)
    local okPre, total, units, ids, reason, cash = State.preflightSelected(parts)
    if not okPre then
      local msg = "Live preflight blocked recommended build: " .. tostring(reason)
      if State.UI and State.UI.toast then State.UI.toast(msg, COL.red) end
      if State.log then State.log("Advisor: " .. msg, "error") end
      return false, msg
    end
    local oldCount, newCount = 0, 0
    for _ in pairs(State.selected or {}) do oldCount = oldCount + 1 end
    State.selected = {}
    for id, qty in pairs(parts) do
      State.selected[id] = qty
      newCount = newCount + 1
    end
    if State.onSelectionChanged then State.onSelectionChanged() end
    local msg = string.format("Recommended build added to Selected Items: %d line(s), %d unit(s), total %s. Previous selection (%d line(s)) replaced. Nothing was purchased.", newCount, units or 0, money(total or rec.cost), oldCount)
    if State.log then State.log(msg, "ok") end
    if State.UI and State.UI.toast then State.UI.toast("Recommended build added to Selected Items — press Purchase Selected Items to buy. Nothing purchased yet.", COL.green) end
    return true, total or rec.cost, rec
  end
end
-- Part 5d-4: Smart Build Advisor UI page (premises selector, recommended hardware, budget, alternatives)
do
  local UI = State.UI
  local F = UI.F
  local Advisor = State.advisor
  local frame, button, label = UI.frame, UI.button, UI.label
  local page = State.pages.Advisor

  local list = UI.scroll(page, { Name = "AdvisorList", Position = UDim2.new(0, 0, 0, 0), Size = UDim2.new(1, 0, 1, -64), ZIndex = 5 })
  State.advisorList = list

  local footer = frame(page, { Name = "AdvisorFooter", AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), Size = UDim2.new(1, 0, 0, 60), BackgroundColor3 = COL.panel, ZIndex = 6 })
  UI.corner(footer, 10)
  UI.stroke(footer, COL.border, 1, 0.2)

  local selectBtn = button(footer, { Name = "SelectRecommendedBuild", Position = UDim2.fromOffset(10, 7), Size = UDim2.new(1, -20, 0, 28), BackgroundColor3 = COL.card2, Text = "Select Recommended Build", Font = F.bold, TextSize = 12, TextColor3 = COL.muted, ZIndex = 7 }, "Select Recommended Build")
  local selectStroke = UI.stroke(selectBtn, COL.border2, 1, 0.25)
  local selectNote = label(footer, { Text = "Nothing is purchased automatically.", Font = F.med, TextSize = 9.5, TextColor3 = COL.dim, Position = UDim2.fromOffset(12, 39), Size = UDim2.new(1, -24, 0, 14), TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 7 })
  State.advisorSelectBtn = selectBtn

  local KIND_LABEL = {
    Case = "CASE", Motherboard = "MOTHERBOARD", Cpu = "CPU", Cooler = "CPU COOLER",
    Ram = "RAM", Gpu = "GPU", Psu = "PSU", Storage = "STORAGE", Fan = "FANS",
  }
  local HARDWARE_ORDER = { "Case", "Motherboard", "Cpu", "Cooler", "Ram", "Gpu", "Psu", "Storage", "Fan" }
  local KIND_COLOR = {
    Case = COL.muted, Motherboard = COL.accent, Cpu = COL.cyan, Cooler = COL.amber,
    Ram = COL.purple, Gpu = COL.green, Psu = COL.amber, Storage = COL.accent, Fan = COL.muted,
  }

  local function specText(w)
    local r = w.Row or {}
    local kind = w.Kind
    local bits = {}
    local function push(s) if type(s) == "string" and s ~= "" then bits[#bits + 1] = s end end
    if kind == "Case" then
      if type(r.Form) == "string" and r.Form ~= "" then push(r.Form .. " form") end
      if r.OpenAir then push("open-air frame") end
      if r.Liquid then push("liquid cooling") end
      if r.Passive then push("passive cooling") end
      if r.Redundant then push("redundant PSUs") end
      if r.Fanless then push("fanless") end
    elseif kind == "Motherboard" then
      if type(r.Form) == "string" and r.Form ~= "" then push(r.Form .. " form") end
      local cpu, ram, gpu = 0, 0, 0
      for _, s in ipairs(r.Sockets or {}) do
        if s.Kind == "Cpu" then cpu = cpu + 1
        elseif s.Kind == "Ram" then ram = ram + 1
        elseif s.Kind == "Gpu" then gpu = gpu + 1 end
      end
      push(tostring(cpu) .. " CPU socket" .. (cpu == 1 and "" or "s"))
      push(tostring(ram) .. " RAM slot" .. (ram == 1 and "" or "s"))
      if gpu > 0 then push(tostring(gpu) .. " GPU slot" .. (gpu == 1 and "" or "s")) else push("no onboard GPU slots") end
      if tonumber(r.Watts) then push(fmtNum(r.Watts) .. " W") end
    elseif kind == "Cpu" then
      if type(r.Form) == "string" and r.Form ~= "" then push(r.Form .. " form") end
      push(fmtNum(r.Watts or 0) .. " W")
    elseif kind == "Cooler" then
      push("CPU air cooler")
      push(fmtNum(r.Watts or 0) .. " W")
    elseif kind == "Ram" then
      push(fmtNum(r.RamGB or 0) .. " GB")
      if type(r.Type) == "string" and r.Type ~= "" then push(r.Type) end
      if type(r.Form) == "string" and r.Form ~= "" then push(r.Form .. " form") end
      push(fmtNum(r.Watts or 0) .. " W")
    elseif kind == "Gpu" then
      push("Compute " .. fmtNum(r.Compute or 0) .. " TF")
      push("needs " .. fmtNum(r.RamNeedGB or 0) .. " GB RAM")
      push(fmtNum(r.Watts or 0) .. " W")
      if type(r.Form) == "string" and r.Form ~= "" then push(r.Form .. " form") end
    elseif kind == "Psu" then
      push("Capacity " .. fmtNum(r.CapacityWatts or 0) .. " W")
      if type(r.Form) == "string" and r.Form ~= "" then push(r.Form .. " form") end
    elseif kind == "Storage" then
      push(fmtNum(r.StorageGB or 0) .. " GB storage")
      push(fmtNum(r.Watts or 0) .. " W")
      if type(r.Form) == "string" and r.Form ~= "" then push(r.Form .. " form") end
    elseif kind == "Fan" then
      push("Airflow " .. fmtNum(r.Airflow or 0))
      push(fmtNum(r.Watts or 0) .. " W")
      if type(r.Form) == "string" and r.Form ~= "" then push(r.Form .. " form") end
    end
    return table.concat(bits, " · ")
  end

  local function chip(parent, text, color, x, y, w)
    local c = frame(parent, { Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, 17), BackgroundColor3 = color:Lerp(COL.ink, 0.8), ZIndex = 9 })
    UI.corner(c, "pill")
    UI.stroke(c, color, 1, 0.45)
    label(c, { Text = text, Font = F.bold, TextSize = 9, TextColor3 = color, Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 10 })
    return c
  end

  local function currentSelectionMatches(parts)
    local n, any = 0, false
    for _ in pairs(State.selected or {}) do n = n + 1 end
    for id, qty in pairs(parts or {}) do
      any = true
      if (State.selected or {})[id] ~= qty then return false end
    end
    return any and n == (function()
      local c = 0
      for _ in pairs(parts or {}) do c = c + 1 end
      return c
    end)()
  end

  State.advisorSelectionMatches = currentSelectionMatches

  State.selectAdvisorTier = function(tier)
    if Advisor.premisesRank(tier) == 0 then return false end
    Advisor.selectedTier = tier
    State.pageDirty.Advisor = true
    pcall(State.drawAdvisor)
    return true
  end

  State.selectAdvisorBuild = function()
    if State.busyPurchase then
      UI.toast("Purchase in progress — please wait", COL.amber)
      return false
    end
    local tier = Advisor.selectedTier or Advisor.liveEnv().CurrentPremises
    local ok, total, rec = Advisor.selectRecommendedBuild(tier)
    State.pageDirty.Advisor = true
    pcall(State.drawAdvisor)
    return ok, total, rec
  end
  selectBtn.Activated:Connect(function()
    State.selectAdvisorBuild()
  end)

  function State.advisorSignature()
    local live = Advisor.liveEnv()
    return table.concat({
      tostring(live.Gen), tostring(live.CurrentPremises), tostring(Advisor.selectedTier or ""),
      Advisor.hbKey(live.HandBuilt), tostring(live.Pending),
      string.format("%.2f", live.Cash), tostring(State.busyPurchase == true),
      Advisor.priceToken(),
    }, "|")
  end

  function State.drawAdvisor()
    if not list or not list.Parent then return end
    local prev = list.CanvasPosition
    list:ClearAllChildren()
    UI.list(list, "v", 6)
    UI.pad(list, 2, 5, 10, 0)

    local live = Advisor.liveEnv()
    if not Advisor.selectedTier or Advisor.premisesRank(Advisor.selectedTier) == 0 then
      Advisor.selectedTier = live.CurrentPremises
    end
    local res = Advisor.query({ TargetPremises = Advisor.selectedTier })
    Advisor.lastResult = res
    local rec = res.recommended
    local summary = res.summary
    local alternatives = res.alternatives or {}
    local order = 0
    local function nextOrder() order = order + 1; return order end
    local function section(title, sub)
      local h = frame(list, { BackgroundTransparency = 1, Size = UDim2.new(1, -8, 0, 22), LayoutOrder = nextOrder(), ZIndex = 6 })
      label(h, { Text = title, Font = F.bold, TextSize = 11, TextColor3 = COL.muted, Position = UDim2.fromOffset(4, 2), Size = UDim2.new(0.55, 0, 0, 18), ZIndex = 7 })
      if sub then
        label(h, { Text = sub, Font = F.med, TextSize = 9.5, TextColor3 = COL.dim, Position = UDim2.new(0.55, -4, 0, 2), Size = UDim2.new(0.45, 4, 0, 18), TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 7 })
      end
      return h
    end

    -- ===== Header card =====
    local head = frame(list, { BackgroundColor3 = COL.panel, Size = UDim2.new(1, -8, 0, 52), LayoutOrder = nextOrder(), ZIndex = 6 })
    UI.corner(head, 10)
    UI.stroke(head, COL.accent, 1, 0.45)
    frame(head, { Position = UDim2.fromOffset(0, 9), Size = UDim2.fromOffset(3, 34), BackgroundColor3 = COL.accent, ZIndex = 7 })
    label(head, { Text = "SMART BUILD ADVISOR", Font = F.black, TextSize = 13, TextColor3 = COL.text, Position = UDim2.fromOffset(12, 6), Size = UDim2.new(1, -24, 0, 18), ZIndex = 8 })
    label(head, { Text = "Enumerates unlocked cases, motherboards and compatible sockets with the game's own Machine rules, then picks the highest estimated Compute within your cash. Never buys or installs anything.", Font = F.med, TextSize = 9.5, TextColor3 = COL.muted, Position = UDim2.fromOffset(12, 23), Size = UDim2.new(1, -24, 0, 24), TextWrapped = true, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
    chip(head, "LIVE", COL.green, 0, 0, 0).Visible = false
    label(head, { Text = string.format("Cash %s · Gen %s · Current %s · %d unlocked premises", money(live.Cash), tostring(live.Gen), Advisor.displayPremises(live.CurrentPremises), (function()
      local c = 0
      for _, v in pairs(res.owned or {}) do if v then c = c + 1 end end
      return c
    end)()), Font = F.bold, TextSize = 9, TextColor3 = COL.accent, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 7), Size = UDim2.fromOffset(330, 14), TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })

    -- ===== Premises selector =====
    section("PREMISES SELECTOR", "All premises · click View / Preview to compare")
    for _, row in ipairs(res.premises or {}) do
      local selected = (row.tier == res.target)
      local accent = row.locked and COL.amber or (row.current and COL.green or COL.accent)
      local card = frame(list, { BackgroundColor3 = selected and COL.card2 or COL.card, Size = UDim2.new(1, -8, 0, 70), LayoutOrder = nextOrder(), ZIndex = 6 })
      UI.corner(card, 9)
      UI.stroke(card, selected and COL.accent or COL.border, selected and 1.5 or 1, selected and 0.15 or 0.35)
      frame(card, { Position = UDim2.fromOffset(0, 8), Size = UDim2.fromOffset(3, 54), BackgroundColor3 = accent, ZIndex = 7 })
      label(card, { Text = row.name, Font = F.bold, TextSize = 12.5, TextColor3 = selected and COL.text or (row.locked and COL.muted or COL.text), Position = UDim2.fromOffset(12, 4), Size = UDim2.new(0.5, -12, 0, 17), ZIndex = 8 })
      local tags = {}
      if row.current then tags[#tags + 1] = "current" end
      if row.selected then tags[#tags + 1] = "viewing" end
      local statusText, statusCol = row.locked and "LOCKED" or (row.current and "CURRENT" or "UNLOCKED"), (row.locked and COL.amber or (row.current and COL.green or COL.accent))
      chip(card, statusText, statusCol, 146, 5, 76)
      if row.selected then chip(card, "SELECTED", COL.accent, 228, 5, 66) end
      local lim = row.limits or {}
      local limBits = {
        "GPU " .. tostring(lim.maxGpuSlots or 0),
        "RAM " .. tostring(lim.maxRamSlots or 0) .. " slots / " .. fmtNum(lim.maxRamGB or 0) .. " GB",
        "CPU " .. tostring(lim.maxCpuSockets or 0),
        "PSU " .. tostring(lim.maxPsuSlots or 0) .. " / " .. fmtNum(lim.maxPsuCapacity or 0) .. " W",
        "Storage " .. tostring(lim.maxStorageSlots or 0) .. " / " .. fmtNum(lim.maxStorageGB or 0) .. " GB",
        "Fans " .. tostring(lim.maxFanSlots or 0) .. " / " .. fmtNum(lim.maxAirflow or 0) .. " airflow",
        "Boards " .. tostring(#(lim.boards or {})) .. " · Cases " .. tostring(lim.caseCount or 0),
      }
      label(card, { Text = table.concat(limBits, " · "), Font = F.med, TextSize = 9, TextColor3 = COL.muted, Position = UDim2.fromOffset(12, 22), Size = UDim2.new(1, -116, 0, 13), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      local bestText
      if row.hasBest then
        bestText = "Best affordable here: " .. fmtNum(row.bestPerf) .. " TF at " .. money(row.bestCost)
      else
        bestText = "No complete compatible build fits current cash at this premises."
      end
      label(card, { Text = bestText, Font = F.bold, TextSize = 9.5, TextColor3 = row.hasBest and COL.green or COL.amber, Position = UDim2.fromOffset(12, 36), Size = UDim2.new(1, -116, 0, 13), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      if row.locked and row.lockReason ~= "" then
        label(card, { Text = row.lockReason, Font = F.med, TextSize = 9, TextColor3 = COL.amber, Position = UDim2.fromOffset(12, 50), Size = UDim2.new(1, -116, 0, 16), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      else
        label(card, { Text = "Fully unlocked for this tier · actual prices and compatibility checked live", Font = F.med, TextSize = 9, TextColor3 = COL.dim, Position = UDim2.fromOffset(12, 50), Size = UDim2.new(1, -116, 0, 16), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      end
      local viewBtn = button(card, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 22), Size = UDim2.fromOffset(72, 26), BackgroundColor3 = selected and COL.accentDark or COL.card, Text = selected and (row.locked and "Preview" or "Viewing") or (row.locked and "Preview" or "View"), Font = F.bold, TextSize = 10, TextColor3 = selected and COL.text or COL.muted, ZIndex = 9 }, "View")
      UI.stroke(viewBtn, selected and COL.accent or COL.border2, 1, selected and 0.2 or 0.35)
      local tierName = row.tier
      viewBtn.Activated:Connect(function()
        if State.selectAdvisorTier then State.selectAdvisorTier(tierName) end
      end)
    end

    -- ===== Recommended hardware =====
    section("RECOMMENDED HARDWARE", rec and (Advisor.displayPremises(res.target) .. " · " .. fmtNum(rec.perf) .. " TF · " .. money(rec.cost)) or Advisor.displayPremises(res.target))
    if not rec then
      local empty = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 64), LayoutOrder = nextOrder(), ZIndex = 6 })
      UI.corner(empty, 9)
      UI.stroke(empty, COL.amber, 1, 0.45)
      label(empty, { Text = "No complete compatible build fits Cash " .. money(live.Cash) .. " at " .. Advisor.displayPremises(res.target) .. ".", Font = F.bold, TextSize = 11.5, TextColor3 = COL.amber, Position = UDim2.fromOffset(12, 8), Size = UDim2.new(1, -24, 0, 17), ZIndex = 7 })
      local low = alternatives.cheapestComplete
      local tip
      if low then
        tip = string.format("Lowest-cost complete compatible build here: %s at %s (short %s). Select another unlocked premises or wait for more cash.", fmtNum(low.perf) .. " TF", money(low.cost), money(low.shortfall))
      else
        tip = "No compatible complete build exists for this tier with the current unlocks."
      end
      label(empty, { Text = tip, Font = F.med, TextSize = 10, TextColor3 = COL.muted, Position = UDim2.fromOffset(12, 27), Size = UDim2.new(1, -24, 0, 30), TextWrapped = true, ZIndex = 7 })
    else
      local byKind = {}
      for _, line in ipairs(rec.partsList or {}) do
        local k = line.kind
        byKind[k] = byKind[k] or {}
        table.insert(byKind[k], line)
      end
      local statusText = res.canSelect and "Compatible · verified" or "Compatible · preview only"
      local statusCol = res.canSelect and COL.green or COL.amber
      for _, kind in ipairs(HARDWARE_ORDER) do
        local lines = byKind[kind]
        if not lines or #lines == 0 then
          if kind == "Cooler" or kind == "Fan" then
            local why = kind == "Cooler" and "Not required — passive-cooled case needs no CPU cooler." or "Not required — fanless / open-air / liquid-cooled case needs no fans."
            local ph = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 32), LayoutOrder = nextOrder(), ZIndex = 6 })
            UI.corner(ph, 9)
            UI.stroke(ph, COL.border, 1, 0.35)
            frame(ph, { Position = UDim2.fromOffset(0, 6), Size = UDim2.fromOffset(3, 20), BackgroundColor3 = COL.dim, ZIndex = 7 })
            label(ph, { Text = KIND_LABEL[kind] or kind, Font = F.bold, TextSize = 9, TextColor3 = COL.dim, Position = UDim2.fromOffset(12, 0), Size = UDim2.fromOffset(96, 32), ZIndex = 8 })
            label(ph, { Text = why, Font = F.med, TextSize = 10, TextColor3 = COL.dim, Position = UDim2.fromOffset(112, 0), Size = UDim2.new(1, -124, 0, 32), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
          end
        else
          for _, line in ipairs(lines) do
            local w = { Id = line.id, Name = line.name, Kind = line.kind, Row = line.row, price = line.unitPrice }
            local card = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 48), LayoutOrder = nextOrder(), ZIndex = 6 })
            UI.corner(card, 9)
            UI.stroke(card, COL.border, 1, 0.25)
            frame(card, { Position = UDim2.fromOffset(0, 7), Size = UDim2.fromOffset(3, 34), BackgroundColor3 = KIND_COLOR[line.kind] or COL.accent, ZIndex = 7 })
            label(card, { Text = KIND_LABEL[line.kind] or tostring(line.kind), Font = F.bold, TextSize = 9, TextColor3 = COL.dim, Position = UDim2.fromOffset(12, 4), Size = UDim2.new(0.5, -12, 0, 12), ZIndex = 8 })
            label(card, { Text = line.name, Font = F.bold, TextSize = 12, TextColor3 = COL.text, Position = UDim2.fromOffset(12, 16), Size = UDim2.new(1, -200, 0, 16), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
            label(card, { Text = specText(w), Font = F.med, TextSize = 9.5, TextColor3 = COL.muted, Position = UDim2.fromOffset(12, 32), Size = UDim2.new(1, -200, 0, 13), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
            local qtyChip = chip(card, "×" .. tostring(line.qty), COL.accent, 0, 0, 0)
            qtyChip.Position = UDim2.new(1, -186, 0, 5)
            qtyChip.Size = UDim2.fromOffset(40, 18)
            label(card, { Text = money(line.lineCost), Font = F.bold, TextSize = 12, TextColor3 = COL.green, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 4), Size = UDim2.fromOffset(130, 17), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 8 })
            label(card, { Text = money(line.unitPrice) .. " each", Font = F.med, TextSize = 9, TextColor3 = COL.dim, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 21), Size = UDim2.fromOffset(130, 12), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 8 })
            label(card, { Text = statusText, Font = F.bold, TextSize = 9, TextColor3 = statusCol, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 34), Size = UDim2.fromOffset(150, 12), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 8 })
          end
        end
      end
      -- Build-level compatibility note
      local note = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 34), LayoutOrder = nextOrder(), ZIndex = 6 })
      UI.corner(note, 9)
      UI.stroke(note, statusCol, 1, 0.5)
      local sum = rec.summary or {}
      label(note, { Text = string.format("Validated with Machine.Seat / BootCheck: %d parts · %s W draw · %s W PSU · %s GB RAM (needs %s GB) · Airflow %s · %d storage %s GB", rec.componentCount or 0, fmtNum(sum.Draw or 0), fmtNum(sum.PsuCapacity or 0), fmtNum(sum.RamGB or 0), fmtNum(sum.RamNeedGB or 0), fmtNum(sum.Airflow or 0), (function()
        local c = 0
        for _ in pairs(byKind.Storage or {}) do c = c + 1 end
        return c
      end)(), fmtNum(sum.StorageGB or 0)), Font = F.med, TextSize = 9.5, TextColor3 = COL.muted, Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -20, 0, 34), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 7 })
    end

    -- ===== Budget summary =====
    section("BUDGET SUMMARY", rec and ("Recommended total " .. money(summary.totalCost) .. " of " .. money(summary.cash)) or ("Cash " .. money(summary.cash)))
    local bs = frame(list, { BackgroundColor3 = COL.panel, Size = UDim2.new(1, -8, 0, 100), LayoutOrder = nextOrder(), ZIndex = 6 })
    UI.corner(bs, 10)
    UI.stroke(bs, COL.border, 1, 0.2)
    local function tile(col, row, title, value, color, sub)
      local tw = 1 / 3
      local x = col * tw
      local y = 6 + row * 44
      label(bs, { Text = title, Font = F.bold, TextSize = 8.5, TextColor3 = COL.dim, Position = UDim2.new(x, 12, 0, y), Size = UDim2.new(tw, -20, 0, 12), ZIndex = 8 })
      label(bs, { Text = value, Font = F.black, TextSize = 15, TextColor3 = color, Position = UDim2.new(x, 12, 0, y + 12), Size = UDim2.new(tw, -20, 0, 18), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      if sub then label(bs, { Text = sub, Font = F.med, TextSize = 8.5, TextColor3 = COL.muted, Position = UDim2.new(x, 12, 0, y + 29), Size = UDim2.new(tw, -20, 0, 11), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 }) end
    end
    tile(0, 0, "CURRENT CASH", money(summary.cash), COL.green, "Live Replica balance")
    tile(1, 0, "TOTAL COST", money(summary.totalCost), rec and COL.accent or COL.dim, "Sum of Round(price × qty)")
    tile(2, 0, "REMAINING CASH", money(summary.remaining), COL.cyan, rec and "After buying this build" or "No build selected")
    tile(0, 1, "COMPONENT COUNT", tostring(summary.componentCount or 0) .. " unit(s)", COL.text, tostring(summary.lineCount or 0) .. " product line(s)")
    tile(1, 1, "ESTIMATED PERFORMANCE", fmtNum(summary.performance or 0) .. " TF", COL.accent, "Machine.Compute at full throttle")
    tile(2, 1, "BUDGET UTILIZATION", string.format("%.1f%%", summary.utilization or 0), (summary.utilization or 0) > 100 and COL.red or COL.green, "Share of available cash used")
    local utilBar = frame(bs, { Position = UDim2.new(2 / 3, 12, 1, -8), Size = UDim2.new(1 / 3, -24, 0, 4), BackgroundColor3 = COL.card3, ZIndex = 8 })
    UI.corner(utilBar, "pill")
    local utilFill = frame(utilBar, { Position = UDim2.fromOffset(0, 0), Size = UDim2.new(math.clamp((summary.utilization or 0) / 100, 0, 1), 0, 1, 0), BackgroundColor3 = COL.green, ZIndex = 9 })
    UI.corner(utilFill, "pill")

    local fees = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 52), LayoutOrder = nextOrder(), ZIndex = 6 })
    UI.corner(fees, 9)
    UI.stroke(fees, COL.border, 1, 0.3)
    label(fees, { Text = "COST & SAFETY", Font = F.bold, TextSize = 9, TextColor3 = COL.dim, Position = UDim2.fromOffset(12, 5), Size = UDim2.new(1, -24, 0, 12), ZIndex = 7 })
    label(fees, { Text = summary.deliveryNote, Font = F.med, TextSize = 9.5, TextColor3 = COL.muted, Position = UDim2.fromOffset(12, 18), Size = UDim2.new(1, -24, 0, 14), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 7 })
    label(fees, { Text = summary.purchaseNote, Font = F.med, TextSize = 9.5, TextColor3 = COL.cyan, Position = UDim2.fromOffset(12, 33), Size = UDim2.new(1, -24, 0, 14), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 7 })

    -- ===== Alternatives =====
    section("ALTERNATIVE CONFIGURATIONS", "Best overall · best value · affordable · next upgrade")
    local function drawAlt(title, brief, accent, extraLine, unlockText)
      if not brief then return end
      local hasUnlock = type(unlockText) == "string" and unlockText ~= ""
      local h = hasUnlock and 76 or 52
      local card = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, h), LayoutOrder = nextOrder(), ZIndex = 6 })
      UI.corner(card, 9)
      UI.stroke(card, accent or COL.border, 1, 0.5)
      frame(card, { Position = UDim2.fromOffset(0, 7), Size = UDim2.fromOffset(3, h - 14), BackgroundColor3 = accent or COL.border2, ZIndex = 7 })
      label(card, { Text = title or brief.label or "Configuration", Font = F.bold, TextSize = 10.5, TextColor3 = COL.text, Position = UDim2.fromOffset(12, 5), Size = UDim2.new(1, -210, 0, 15), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      label(card, { Text = string.format("%s TF · %s", fmtNum(brief.perf or 0), money(brief.cost or 0)), Font = F.bold, TextSize = 11.5, TextColor3 = accent or COL.accent, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 4), Size = UDim2.fromOffset(192, 16), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 8 })
      label(card, { Text = brief.shortText or "", Font = F.med, TextSize = 9.5, TextColor3 = COL.muted, Position = UDim2.fromOffset(12, 21), Size = UDim2.new(1, -24, 0, 14), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      label(card, { Text = extraLine or "", Font = F.med, TextSize = 9, TextColor3 = COL.dim, Position = UDim2.fromOffset(12, 35), Size = UDim2.new(1, -24, 0, 13), TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      if hasUnlock then
        label(card, { Text = "Unlock needed: " .. unlockText, Font = F.med, TextSize = 9, TextColor3 = COL.amber, Position = UDim2.fromOffset(12, 50), Size = UDim2.new(1, -24, 0, 22), TextWrapped = true, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 8 })
      end
    end

    drawAlt("Best overall performance · Recommended", alternatives.bestOverall, COL.green,
      rec and string.format("Remaining %s · %d components · %.1f%% of cash", money(rec.remaining), rec.componentCount or 0, rec.utilization or 0) or "")
    drawAlt("Best performance per dollar", alternatives.bestPerDollar, COL.accent,
      alternatives.bestPerDollar and string.format("%.4f TF per $ · Remaining %s · %.1f%% of cash", alternatives.bestPerDollarRatio or 0, money(alternatives.bestPerDollar.remaining or 0), alternatives.bestPerDollar.utilization or 0) or "")
    drawAlt("Best affordable configuration (60% budget)", alternatives.bestAffordable, COL.cyan,
      alternatives.bestAffordable and string.format("Uses %s · Remaining %s · Lowest-cost complete build %s", money(alternatives.bestAffordable.cost or 0), money(alternatives.bestAffordable.remaining or 0), alternatives.cheapestComplete and money(alternatives.cheapestComplete.cost) or "n/a") or "")
    drawAlt("Strongest affordable alternative", alternatives.strongestAlternative, COL.purple,
      alternatives.strongestAlternative and string.format("Remaining %s · %.1f%% of cash", money(alternatives.strongestAlternative.remaining or 0), alternatives.strongestAlternative.utilization or 0) or "No other affordable configuration with lower performance.")
    drawAlt("Lowest-cost complete build", alternatives.cheapestComplete, COL.muted,
      alternatives.cheapestComplete and string.format("Remaining %s · budget utilization %.1f%%", money(alternatives.cheapestComplete.remaining or 0), alternatives.cheapestComplete.utilization or 0) or "")

    local up = alternatives.nextUpgrade
    if up then
      local line
      if up.extraCost and up.extraCost > 0 then
        line = string.format("Short %s at current cash · costs %s", money(up.extraCost), money(up.cost))
      else
        line = string.format("Affordable now · costs %s · remaining %s", money(up.cost), money(up.remaining or 0))
      end
      drawAlt("Next upgrade worth saving for", up, COL.amber, line, up.unlockText)
    else
      local card = frame(list, { BackgroundColor3 = COL.card, Size = UDim2.new(1, -8, 0, 46), LayoutOrder = nextOrder(), ZIndex = 6 })
      UI.corner(card, 9)
      UI.stroke(card, COL.border, 1, 0.35)
      label(card, { Text = "Next upgrade worth saving for", Font = F.bold, TextSize = 10.5, TextColor3 = COL.muted, Position = UDim2.fromOffset(12, 5), Size = UDim2.new(1, -24, 0, 15), ZIndex = 8 })
      label(card, { Text = "No higher-performance complete build exists in the catalogue for this premises.", Font = F.med, TextSize = 9.5, TextColor3 = COL.dim, Position = UDim2.fromOffset(12, 22), Size = UDim2.new(1, -24, 0, 14), ZIndex = 8 })
    end

    -- ===== Footer action state =====
    if res.canSelect and rec then
      selectBtn.Text = "Select Recommended Build  ·  " .. money(rec.cost)
      selectBtn.BackgroundColor3 = COL.greenDark
      selectBtn.TextColor3 = COL.text
      selectStroke.Color = COL.green
      selectStroke.Transparency = 0.15
      if State.advisorSelectionMatches and currentSelectionMatches(rec.parts) then
        selectNote.Text = "Recommended build is already in Selected Items · press Purchase Selected Items in the Shop tab to buy it."
        selectNote.TextColor3 = COL.green
      else
        selectNote.Text = string.format("Adds %d units (%d lines) to Selected Items · NOT purchased until you press Purchase Selected Items", rec.componentCount or 0, rec.lineCount or 0)
        selectNote.TextColor3 = COL.cyan
      end
    else
      selectBtn.Text = "Select Recommended Build"
      selectBtn.BackgroundColor3 = COL.card2
      selectBtn.TextColor3 = COL.dim
      selectStroke.Color = COL.border2
      selectStroke.Transparency = 0.3
      selectNote.Text = tostring(res.selectBlockReason or "No selectable recommended build")
      selectNote.TextColor3 = COL.amber
    end

    Advisor.lastQueryAt = os.clock()
    State.lastAdvisorSig = State.advisorSignature()
    State.lastAdvisorDrawAt = os.clock()
    State.pageDirty.Advisor = false
    list.CanvasPosition = prev
  end

  -- Initialise the selector to the current live premises without drawing until the tab is shown.
  local liveCtx = unlockContext()
  Advisor.selectedTier = Advisor.selectedTier or liveCtx.Premises
end
-- Part 6: initialisation, event hooks, loops, debug handles
do
  local UI = State.UI
  State.gen = (_G.__AIPanelGen or 0) + 1
  _G.__AIPanelGen = State.gen
  if _G.__AIPanelPrevShopConn then
    pcall(function() _G.__AIPanelPrevShopConn:Disconnect() end)
    _G.__AIPanelPrevShopConn = nil
  end

  -- Baseline snapshot of own lot BEFORE watching for new arrivals.
  local lot = getOwnLot()
  State.lot = lot
  State.baseline = { objects = {}, cables = {}, boxes = {} }
  if lot then
    local objs = lot:FindFirstChild("Objects")
    if objs then
      for _, o in ipairs(objs:GetChildren()) do
        local u = o:GetAttribute("Uid") or o.Name
        if u then State.baseline.objects[u] = true end
      end
    end
    local cables = lot:FindFirstChild("Cables")
    if cables then
      for _, c in ipairs(cables:GetChildren()) do
        local u = c:GetAttribute("Uid") or c.Name
        if u then State.baseline.cables[u] = true end
      end
    end
  end

  -- Real server ShopEvent for deliveries
  local okE, ShopRE = pcall(function() return Net:RemoteEvent("ShopEvent") end)
  if okE and ShopRE then
    State.shopEventConn = ShopRE.OnClientEvent:Connect(function(kind, ...)
      if State.gen ~= _G.__AIPanelGen then return end
      local ok, err = pcall(State.handleShopEvent, kind, ...)
      if not ok then pcall(State.log, "ShopEvent handler error: " .. tostring(err), "error") end
    end)
    _G.__AIPanelPrevShopConn = State.shopEventConn
  end

  -- Tab drawing hooks
  State.onTabShown = function(name)
    if name == "Shop" then
      pcall(State.refreshSelectedFooter)
      pcall(State.refreshShopRows)
    elseif name == "Deliveries" then
      pcall(State.drawDeliveries)
      State.pageDirty.Deliveries = false
      State.lastDeliveriesDraw = serverNow()
    elseif name == "Inventory" then
      pcall(State.drawInventory)
      State.pageDirty.Inventory = false
    elseif name == "Assembly" then
      pcall(State.drawAssembly)
      State.pageDirty.Assembly = false
    elseif name == "Advisor" then
      if State.drawAdvisor then pcall(State.drawAdvisor) end
      State.pageDirty.Advisor = false
    end
  end

  -- Header rescan button
  if UI.btnScan then
    UI.btnScan.Activated:Connect(function()
      pcall(State.scanNow)
      pcall(State.refreshActivePage)
      pcall(State.refreshSelectedFooter)
      UI.toast("Rescanned orders, boxes and rig state", COL.accent)
    end)
  end

  State.log("Automation engine ready. Own-lot baseline captured; watching orders, boxes and sockets.", "info")
  local okInit, errInit = pcall(State.scanNow)
  if not okInit then State.log("Initial scan error: " .. tostring(errInit), "error") end
  State.setTab("Shop")
  State.startLoops()
  State.log("Live monitoring started — orders, boxes and rig state refresh automatically.", "ok")
  pcall(State.refreshActivePage)

  _G.AIPanel = {
    State = State,
    UI = UI,
    scan = function() pcall(State.scanNow) end,
    buy = function() State.purchaseSelected() end,
    stats = function() return State.refreshMetrics() end,
  }
  print("[AI-PANEL] loaded gen=" .. tostring(State.gen) .. " tracked=" .. tostring(#State.tracked) .. " items=" .. tostring(#State.itemOrder) .. " boxes=" .. tostring(#State.boxList) .. " lot=" .. tostring(lot and lot.Name))
end
