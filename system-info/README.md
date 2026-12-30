# System Info

A Nix snowflake in the bar, in the colour of the palette's text. Click it and a panel drops down with
everything [fastfetch](https://github.com/fastfetch-cli/fastfetch) reports
about the computer: OS, host, kernel, uptime, packages, displays, CPU, GPU,
memory, disks and the rest, one row per module. A second tab, **Pulse**,
shows live CPU, memory, disk, network and GPU use and the power draw with
graphs, adapted from the SystemPulse plugin.
A third, **Load**, is a heatmap of what the CPU and the GPUs are busy with.

IP addresses are hidden as `********` on both tabs. The eye button next to
one shows them all until you press it again or close the panel.

## Plugin

| Field | Value |
| --- | --- |
| ID | `sevenatenein/system-info` |
| Entries | Bar widget: `bar`; panel: `panel` |

## Requirements

- `fastfetch` on the PATH Noctalia runs with.
- Optional, for the Pulse tab's GPU details (use, temperature, clocks, fan,
  power, VRAM): `nvtop`. Without it the GPU page shows less.

- For the Load tab: `sh`, `awk`, `find`, `grep` and `sed`. No rights are
  needed. GPU engines show with drivers that report their time in fdinfo
  (amdgpu, i915), compute units with ROCm programs on amdgpu.

## Usage

- Add the **System Info** widget to a bar, then click the snowflake.
- In the panel, the rainbow snowflake at the top opens Noctalia's settings.
- Or open the panel from a keybind or a terminal:

```sh
noctalia msg panel-toggle sevenatenein/system-info:panel
```

**Overview**: the rows come from your own fastfetch config, so they are the modules it
lists, under its labels and in its order. **Read again** runs fastfetch anew;
**Copy as text** puts the rows on the clipboard as `Key: Value` lines, with
the addresses still hidden unless you've shown them.

**Pulse**: a column of cards on the left (a small graph, the device and its
current value); click one to see its details on the right. With two GPUs
(nvtop lists both) they get their own cards, **GPU (integrated)** and **GPU
(discrete)**. **Power draw** adds up the CPU package (RAPL) and each GPU's
draw as nvtop reports it: what those sensors see, not the whole machine at
the wall. Most distributions let only root read RAPL's energy counter
(CVE-2020-8694, "PLATYPUS"); the CPU is then left out of the sum and the card
says so. Rather than opening up the counter, a root service can write the
CPU's watts, averaged over a second, to `/run/rapl-watts/package` (a number
such as `54.3`, readable by everyone); the card reads that first. A NixOS
example is in [computah's hardware.nix](https://codeberg.org/SevenAteNein/config.nix-and-friends/src/branch/main/modules/hardware.nix)
(`systemd.services.rapl-watts`). (The OS, hardware, disks and network
interfaces are on the Overview tab, so Pulse has no System card.)

Hovering the rainbow snowflake in the header fades in a glow; clicking it
opens Noctalia's settings.

## Settings

| Entry | Key | Default | What it does |
| --- | --- | --- | --- |
| bar | `icon_size` | `18` | Width of the snowflake, in pixels |
| bar | `icon_path` | empty | An image to show instead of the snowflake |
| panel | `fastfetch_args` | empty | Extra arguments after `fastfetch --pipe --logo none` |

## What it runs

- Each time the panel opens, and on **Read again**:
  `fastfetch --pipe --logo none` (plus `fastfetch_args`, if set), through
  `/bin/sh`, with a 20 s timeout. Nothing else is run, written or sent.
- While the panel is open, once a second: the Pulse monitors read
  `/proc/cpuinfo`, `/proc/diskstats`, `/run/rapl-watts/package` or else the
  CPU's RAPL energy counter under `/sys/class/powercap`, and Noctalia's own system statistics,
  and, if `nvtop` is installed, run `nvtop -s` (at most about once a second,
  5 s timeout). They stop when the panel closes.
- When you click the rainbow snowflake: `noctalia msg settings-open`.
- Clipboard: only when you click **Copy as text**.

## Credits

The Pulse tab and everything in `monitors/` except `power.luau` come from
[SystemPulse](https://github.com/noctalia-dev/community-plugins/tree/main/systempulse)
by arrifat346afs and contributors (MIT, see `NOTICE`); here they live in a
tab of this panel, and the interface addresses are hidden behind the eye
button.

The snowflake is the NixOS logo shape (by Tim Cuthbertson, CC BY 4.0),
drawn in one colour for the bar and in rainbow colours in the panel header.
For the bar, a copy in the palette's `on_surface` colour is written to the
plugin's data folder, one small file per colour; it changes within a second
of the palette.

**Load**: a tile per CPU thread, grouped by core, and per GPU a tile for
graphics, compute, copy and video plus a square per compute unit, coloured
from the theme's surface over its primary to its error colour. Point at one
and the list beside it says which processes load it, and by how much. It
measures once a second, and only while the tab shows. Its limits:

- The kernel notes only where a task ran last, so its time counts for that
  thread. Tasks that lived for less than one sample show as "Short-lived
  tasks and the system".
- The driver says how many compute units a ROCm program holds, not which
  ones. Nor does it say how long: its share of Compute is what the card did
  beyond graphics, split by the units held.
- Other users' programs don't appear under the GPU, except ROCm ones.
