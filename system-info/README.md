# System Info

A white Nix snowflake in the bar. Click it and a panel drops down with
everything [fastfetch](https://github.com/fastfetch-cli/fastfetch) reports
about the computer: OS, host, kernel, uptime, packages, displays, CPU, GPU,
memory, disks and the rest, one row per module.

## Plugin

| Field | Value |
| --- | --- |
| ID | `sevenatenein/system-info` |
| Entries | Bar widget: `bar`; panel: `panel` |

## Requirements

- `fastfetch` on the PATH Noctalia runs with.

## Usage

- Add the **System Info** widget to a bar, then click the snowflake.
- Or open the panel from a keybind or a terminal:

```sh
noctalia msg panel-toggle sevenatenein/system-info:panel
```

The rows come from your own fastfetch config, so they are the modules it
lists, under its labels and in its order. **Read again** runs fastfetch anew;
**Copy as text** puts the rows on the clipboard as `Key: Value` lines.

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
- Clipboard: only when you click **Copy as text**.

## Credits

The snowflake is the NixOS logo shape (by Tim Cuthbertson, CC BY 4.0),
drawn in white for the bar and in rainbow colours in the panel header.
