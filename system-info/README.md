# System Info

A white Nix snowflake in the bar. Click it and a panel drops down with
everything [fastfetch](https://github.com/fastfetch-cli/fastfetch) reports
about the computer: OS, host, kernel, uptime, packages, displays, CPU, GPU,
memory, disks and the rest, one row per module. A second tab, **Pulse**,
shows live CPU, memory, disk, network and GPU use and the power draw with
graphs, adapted from the SystemPulse plugin.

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
the wall. Most distributions let only root read RAPL's energy counter; the
CPU is then left out of the sum and the card says so. The System card lists
the OS, hardware, disks and network interfaces.

Hovering the rainbow snowflake in the header makes it glow; clicking it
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
  `/proc/cpuinfo`, `/proc/diskstats`, the CPU's RAPL energy counter under
  `/sys/class/powercap` and Noctalia's own system statistics,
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
drawn in white for the bar and in rainbow colours in the panel header.
