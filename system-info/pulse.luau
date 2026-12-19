--!nonstrict
-- The Pulse tab: live CPU, memory, disk, network, GPU and power monitors
-- with graphs, plus a System page. A sidebar of device cards (sparkline, name,
-- current value) picks the device whose detail view fills the rest.
--
-- Adapted from SystemPulse's panel (arrifat346afs/systempulse, MIT, see
-- NOTICE); the monitors in monitors/ are SystemPulse's own. Its empty
-- per-app list and background-opacity setting are left out.

local cpu = require("./monitors/cpu.luau")
local ram = require("./monitors/ram.luau")
local disk = require("./monitors/disk.luau")
local network = require("./monitors/network.luau")
local gpu = require("./monitors/gpu.luau")
local gpu1 = require("./monitors/gpu1.luau")
local power = require("./monitors/power.luau") -- this plugin's own, not SystemPulse's
local system = require("./monitors/system.luau")

local monitors = {
  cpu = cpu,
  ram = ram,
  disk = disk,
  network = network,
  gpu = gpu,
  gpu1 = gpu1,
  power = power,
  system = system,
}

-- Theme colour role for each device's card, graph and value.
local deviceColors = {
  cpu = "primary",
  ram = "tertiary",
  disk = "secondary",
  network = "error",
  gpu = "secondary",
  gpu1 = "secondary",
  power = "error",
  system = "on_surface_variant",
}

local M = {}

M.system = system -- the panel sets system.ipVisible / system.onToggleIp

local selected = "cpu"
local rerender = function() end

function M.attach(fn)
  rerender = fn
  for _, m in pairs(monitors) do
    if m.attach then m.attach(fn) end
  end
end

function M.detach()
  for _, m in pairs(monitors) do
    if m.detach then m.detach() end
  end
end

function M.tick()
  for _, m in pairs(monitors) do
    if m.tick then m.tick() end
  end
end

local function call(module, fnName, fallback)
  local f = module and module[fnName]
  if f then
    return f()
  end
  return fallback
end

local function sidebarItem(id, label, subtitle, value, module)
  local color = deviceColors[id] or "primary"
  local preview = call(module, "getPreview", nil)
  local isSelected = selected == id

  local graph
  if preview and #preview.values > 0 then
    graph = ui.column({ height = 50, border = "outline_variant/0.3", radius = 4 }, {
      ui.graph({ values = preview.values, color = color, height = 50, lineWidth = 1.5, flexGrow = 1 }),
    })
  else
    graph = ui.column({ height = 50, border = "outline_variant/0.3", radius = 4 })
  end

  return ui.column({
    key = id,
    opacity = isSelected and 1.0 or 0.65,
    fill = isSelected and "primary/0.25" or "surface_container/0.4",
    radius = 10,
    border = "outline_variant/0.25",
    borderWidth = 1,
    padding = { left = 8, right = 2, top = 6, bottom = 6 },
    gap = 0,
    onClick = function()
      selected = id
      rerender()
    end,
  }, {
    ui.row({ gap = 8, align = "center" }, {
      ui.column({ width = 55 }, { graph }),
      ui.column({ width = 110, gap = 2 }, {
        ui.label({ text = label, fontSize = 13, fontWeight = "bold", width = 110, maxWidth = 110, maxLines = 1 }),
        ui.label({ text = subtitle, fontSize = 10, color = "on_surface_variant", width = 110, maxWidth = 110, maxLines = 1 }),
        ui.label({ text = value, fontSize = 11, color = color, width = 110, maxWidth = 110, maxLines = 1 }),
      }),
    }),
  })
end

local function buildSidebar()
  -- Two GPUs get "GPU (integrated)" and "GPU (discrete)" cards (nvtop's
  -- list, integrated first); one GPU keeps a plain "GPU".
  local dualGpu = call(gpu1, "hasSecondGpu", false)
  local items = {
    sidebarItem("cpu", "CPU", call(cpu, "getSubtitle", ""), call(cpu, "getValue", "—"), cpu),
    sidebarItem("ram", "Memory", call(ram, "getSubtitle", ""), call(ram, "getValue", "—"), ram),
    sidebarItem("disk", "Disk", call(disk, "getSubtitle", ""), call(disk, "getValue", "—"), disk),
    sidebarItem("network", "Network", call(network, "getSubtitle", ""), call(network, "getValue", "—"), network),
    sidebarItem("gpu", noctalia.tr(dualGpu and "pulse.gpu_integrated" or "pulse.gpu"), call(gpu, "getSubtitle", ""), call(gpu, "getValue", "—"), gpu),
  }
  if dualGpu then
    table.insert(items, sidebarItem("gpu1", noctalia.tr("pulse.gpu_discrete"), call(gpu1, "getSubtitle", ""), call(gpu1, "getValue", "—"), gpu1))
  end
  table.insert(items, sidebarItem("power", noctalia.tr("pulse.power"), call(power, "getSubtitle", ""), call(power, "getValue", "—"), power))
  table.insert(items, sidebarItem("system", "System", noctalia.tr("pulse.system_subtitle"), "", system))

  return ui.column({ width = 180, gap = 6, fill = "surface_container/0.4", radius = 10, padding = 5 }, items)
end

function M.build()
  if selected == "gpu1" and not call(gpu1, "hasSecondGpu", false) then
    selected = "gpu"
  end
  return ui.row({ flexGrow = 1, gap = 12, align = "stretch" }, {
    buildSidebar(),
    ui.column({ flexGrow = 1, gap = 0, align = "stretch" }, {
      monitors[selected].build(),
    }),
  })
end

return M
