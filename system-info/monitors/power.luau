--!nonstrict
-- Power draw: the CPU package (RAPL, from sysfs) and every GPU nvtop lists
-- (gpu.luau shares nvtop's sample as the "gpu_nvtop" state), plus their sum.
-- The sum is what these sensors see, not the whole machine at the wall:
-- drives, fans, RAM and the power supply's own losses are not in it.
--
-- The CPU's watts come from /run/rapl-watts/package if a system service
-- writes them there (watts averaged over a second, e.g. "54.3"); otherwise
-- from RAPL's energy counter directly. That counter is readable by root only
-- on most distributions (CVE-2020-8694, "PLATYPUS": read many times a second
-- it leaks something of what the CPU computes elsewhere); without either
-- source the CPU row shows "—" and a hint.

local MAX_SAMPLES = 60
local NVTOP_MAX_AGE_MS = 5000
local POWERCAP = "/sys/class/powercap"
local AVERAGED = "/run/rapl-watts/package"

local history = {}
local cpuWatts = nil
local cpuState = "searching" -- "searching" | "averaged" | "ok" | "no_access" | "none"
local raplPath = nil
local raplRange = nil
local lastEnergy = nil
local lastEnergyMs = nil
local gpuWatts = {} -- { { label = ..., watts = ... } ... }, integrated first
local totalWatts = nil
local peakWatts = 1
local M = {}

local function readNumber(path)
  local raw = noctalia.readFile(path)
  if raw == nil then return nil end
  return tonumber((raw:gsub("%s+", "")))
end

-- The package domain is the top-level zone named "package-N" (AMD and Intel
-- both register theirs as intel-rapl:N).
local function findRapl()
  local entries = noctalia.listDir(POWERCAP)
  if entries == nil then
    cpuState = "none"
    return
  end
  table.sort(entries)
  for _, entry in ipairs(entries) do
    if entry:match("^intel%-rapl:%d+$") then
      local name = noctalia.readFile(`{POWERCAP}/{entry}/name`)
      if name ~= nil and name:match("^package") then
        raplPath = `{POWERCAP}/{entry}`
        raplRange = readNumber(`{raplPath}/max_energy_range_uj`)
        if readNumber(`{raplPath}/energy_uj`) == nil then
          cpuState = "no_access"
        else
          cpuState = "ok"
        end
        return
      end
    end
  end
  cpuState = "none"
end

local function sampleCpu()
  -- A service's one-second average wins, and is looked for on every tick,
  -- so the card picks it up as soon as the service starts.
  local averaged = readNumber(AVERAGED)
  if averaged ~= nil then
    cpuWatts = averaged
    cpuState = "averaged"
    return
  end
  if cpuState == "averaged" then
    cpuState = "searching" -- the service stopped: try the counter itself
    lastEnergy = nil
  end
  if cpuState == "searching" then findRapl() end
  if cpuState ~= "ok" then
    cpuWatts = nil
    return
  end
  local energy = readNumber(`{raplPath}/energy_uj`)
  local now = noctalia.nowMs()
  if energy == nil then
    cpuState = "no_access"
    cpuWatts = nil
    return
  end
  if lastEnergy ~= nil and now > lastEnergyMs then
    local delta = energy - lastEnergy
    if delta < 0 and raplRange ~= nil then
      delta = delta + raplRange -- the counter wrapped around
    end
    if delta >= 0 then
      cpuWatts = delta / ((now - lastEnergyMs) * 1000) -- µJ per ms*1000 = W
    end
  end
  lastEnergy = energy
  lastEnergyMs = now
end

local function sampleGpus()
  gpuWatts = {}
  local sample = noctalia.state.get("gpu_nvtop")
  if type(sample) ~= "table" or type(sample.gpus) ~= "table" then return end
  if noctalia.nowMs() - (sample.atMs or 0) >= NVTOP_MAX_AGE_MS then return end
  local count = #sample.gpus
  for i, gpu in ipairs(sample.gpus) do
    local label
    if count == 1 then
      label = noctalia.tr("pulse.gpu")
    elseif i == 1 then
      label = noctalia.tr("pulse.gpu_integrated")
    elseif count == 2 then
      label = noctalia.tr("pulse.gpu_discrete")
    else
      label = `{noctalia.tr("pulse.gpu")} {i - 1}`
    end
    local watts = gpu.power_draw ~= nil and tonumber(tostring(gpu.power_draw):match("([%d%.]+)")) or nil
    table.insert(gpuWatts, { label = label, watts = watts })
  end
end

function M.tick()
  sampleCpu()
  sampleGpus()

  local sum, any = 0, false
  if cpuWatts ~= nil then
    sum += cpuWatts
    any = true
  end
  for _, g in ipairs(gpuWatts) do
    if g.watts ~= nil then
      sum += g.watts
      any = true
    end
  end
  totalWatts = any and sum or nil

  if totalWatts ~= nil then
    if totalWatts > peakWatts then peakWatts = totalWatts end
    table.insert(history, totalWatts)
    if #history > MAX_SAMPLES then table.remove(history, 1) end
  end
end

-- The graph scales to the highest draw seen since the panel opened.
local function scaled()
  local values = {}
  for i, w in ipairs(history) do
    values[i] = w / peakWatts
  end
  return values
end

local function formatWatts(w)
  if w == nil then return "—" end
  if w < 10 then return string.format("%.1f W", w) end
  return string.format("%d W", math.floor(w + 0.5))
end

function M.getPreview()
  if #history == 0 then return nil end
  return { values = scaled(), color = "error" }
end

function M.getValue()
  return formatWatts(totalWatts)
end

function M.getSubtitle()
  return noctalia.tr("pulse.power_subtitle")
end

local function statRow(label, value, highlight)
  return ui.row({ justify = "space_between" }, {
    ui.label({ text = label, fontSize = 12, color = "on_surface_variant" }),
    ui.label({
      text = value,
      fontSize = 12,
      fontWeight = highlight and "bold" or nil,
      color = highlight and "error" or nil,
    }),
  })
end

local function buildStatsPanel()
  local rows = {
    statRow(noctalia.tr("pulse.power_total"), formatWatts(totalWatts), true),
    statRow(noctalia.tr("pulse.power_cpu"), formatWatts(cpuWatts)),
  }
  for _, g in ipairs(gpuWatts) do
    table.insert(rows, statRow(g.label, formatWatts(g.watts)))
  end
  table.insert(rows, statRow(noctalia.tr("pulse.power_peak"), formatWatts(#history > 0 and peakWatts or nil)))

  local children = {
    ui.label({ text = noctalia.tr("pulse.statistics"), fontSize = 12, fontWeight = "bold" }),
    ui.column({ gap = 4 }, rows),
  }
  if cpuState == "no_access" or cpuState == "none" then
    table.insert(children, ui.label({
      text = noctalia.tr(cpuState == "no_access" and "pulse.power_cpu_no_access" or "pulse.power_cpu_none"),
      fontSize = 10,
      color = "on_surface_variant",
      maxWidth = 196,
      maxLines = 4,
    }))
  end
  return ui.column({
    fill = "surface_container/0.4",
    radius = 8,
    padding = 12,
    gap = 6,
    width = 220,
  }, children)
end

function M.build()
  return ui.column({ flexGrow = 1, gap = 0 }, {
    ui.row({ padding = 12, align = "center", justify = "space_between" }, {
      ui.column({ gap = 2 }, {
        ui.label({ text = noctalia.tr("pulse.power"), fontSize = 18, fontWeight = "bold" }),
        ui.label({ text = noctalia.tr("pulse.power_subtitle"), fontSize = 11, color = "on_surface_variant" }),
      }),
      ui.label({ text = formatWatts(totalWatts), fontSize = 18, fontWeight = "bold", color = "error" }),
    }),
    ui.row({ flexGrow = 1, gap = 12, padding = { left = 12, right = 12, bottom = 12 }, align = "stretch" }, {
      ui.column({ flexGrow = 1, gap = 0 }, {
        ui.column({ fill = "surface_container/0.4", radius = 10, border = "outline_variant/0.2", borderWidth = 1, padding = 12, flexGrow = 1, gap = 4 }, {
          ui.graph({ values = scaled(), color = "error", lineWidth = 2, flexGrow = 1 }),
          ui.row({ justify = "space_between" }, {
            ui.label({ text = noctalia.tr("pulse.power_graph"), fontSize = 10, color = "on_surface_variant" }),
            ui.label({ text = formatWatts(#history > 0 and peakWatts or nil), fontSize = 10, color = "on_surface_variant" }),
          }),
        }),
      }),
      buildStatsPanel(),
    }),
  })
end

return M
