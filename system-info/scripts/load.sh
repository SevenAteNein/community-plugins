#!/bin/sh
# One sample for the Load tab: what kept each CPU thread and each GPU engine
# busy over the last $1 seconds (default 0.8). Reads /proc and /sys only, needs
# no rights, and leaves nothing running.
#
# Tab-separated lines:
#   T cpu package core             a CPU thread and the core it belongs to
#   C cpu percent                  how busy that thread was
#   P cpu percent pid process task what ran there, busiest first
#   G gpu vram_bytes percent       a GPU (PCI address)
#   E gpu engine percent pid process
#   K gpu units                    its compute units
#   O gpu units pid process        compute units a ROCm process holds
#
# A task's time counts for the CPU thread it was last seen on: the kernel keeps
# no finer record. GPU times come from the drivers' fdinfo, so other users'
# processes are missing, except for ROCm.
export LC_ALL=C
wait_for=${1:-0.8}

for t in /sys/devices/system/cpu/cpu[0-9]*/topology; do
  [ -r "$t/core_id" ] || continue
  cpu=${t%/topology}; cpu=${cpu##*/cpu}
  printf 'T\t%s\t%s\t%s\n' "$cpu" "$(cat "$t/physical_package_id")" "$(cat "$t/core_id")"
done

for d in /sys/class/drm/card[0-9]*/device; do
  case $d in *-*) continue ;; esac
  busy=$(cat "$d/gpu_busy_percent" 2>/dev/null) || busy=
  link=$(readlink -f "$d")
  printf 'G\t%s\t%s\t%s\n' "${link##*/}" "$(cat "$d/mem_info_vram_total" 2>/dev/null || echo 0)" "$busy"
done

kfd= # "id:pci" of each GPU that ROCm knows
for n in /sys/class/kfd/kfd/topology/nodes/*; do
  id=$(cat "$n/gpu_id" 2>/dev/null)
  [ "${id:-0}" != 0 ] || continue
  gpu=$(awk '$1 == "simd_count" { s = $2 } $1 == "simd_per_cu" { p = $2 } $1 == "location_id" { l = $2 } $1 == "domain" { d = $2 }
    END { printf "%04x:%02x:%02x.%d\t%d", d, int(l / 256) % 256, int(l / 8) % 32, l % 8, p ? s / p : 0 }' "$n/properties")
  printf 'K\t%s\n' "$gpu"
  kfd="$kfd $id=${gpu%%	*}"
done

# ROCm's work goes past the DRM layer, so fdinfo knows nothing of it. While the
# time passes, look ten times at how many compute units each ROCm process holds
# and how busy the card is as a whole.
watch_kfd() {
  look=0
  while [ "$look" -lt 10 ]; do
    look=$((look + 1))
    for k in $kfd; do
      echo "% look ${k#*=} $(cat "/sys/bus/pci/devices/${k#*=}/gpu_busy_percent" 2>/dev/null || echo 0)"
      for o in /sys/class/kfd/kfd/proc/*/stats_"${k%%=*}"/cu_occupancy; do
        { read -r units < "$o"; } 2>/dev/null || continue
        [ "${units:-0}" != 0 ] || continue
        pid=${o#/sys/class/kfd/kfd/proc/}
        echo "% held ${k#*=} $units ${pid%%/*}"
      done
    done
    sleep "$(awk "BEGIN { print $wait_for / 10 }")"
  done
}

fds=$(find /proc/[0-9]*/fd -lname '/dev/dri/*' 2>/dev/null | sed 's#/fd/#/fdinfo/#')
snapshot() {
  echo "@ $1 $(cut -d' ' -f1 /proc/uptime)"
  grep '^cpu[0-9]' /proc/stat
  grep -sH '' /proc/[0-9]*/task/[0-9]*/stat
  # shellcheck disable=SC2086 # one path per word
  [ -z "$fds" ] || grep -sHE '^drm-(pdev|client-id|engine-)' $fds
}

{ snapshot 1; if [ -n "$kfd" ]; then watch_kfd; else sleep "$wait_for"; fi; snapshot 2; } | awk '
  BEGIN { OFS = "\t" }
  $1 == "@" { shot = $2; at[shot] = $3; next }
  $1 == "%" && $2 == "look" { looks[$3]++; whole[$3] += $4; next }
  $1 == "%" && $2 == "held" { held[$3 SUBSEP $5] += $4; all_held[$3] += $4; next }
  /^cpu[0-9]/ {
    cpu = substr($1, 4); idle = $5 + $6; total = 0
    for (i = 2; i <= 9; i++) total += $i
    if (shot == 1) { idle1[cpu] = idle; total1[cpu] = total }
    else if (total > total1[cpu]) busy[cpu] = 100 * (1 - (idle - idle1[cpu]) / (total - total1[cpu]))
    next
  }
  # The path names the process; the name in brackets may hold spaces and brackets.
  /^\/proc\/[0-9]+\/task\// {
    split($0, path, "/"); pid = path[3]; tid = path[5]
    open = index($0, "("); close_at = 0
    for (i = length($0); i > open; i--) if (substr($0, i, 1) == ")") { close_at = i; break }
    name = substr($0, open + 1, close_at - open - 1); gsub(/\t/, " ", name)
    split(substr($0, close_at + 2), f, " ")
    if (pid == tid) proc[pid] = name
    used = f[12] + f[13]
    if (shot == 1) { first[tid] = used; next }
    # A task that is new since the first snapshot did all its work in between.
    d = used - (tid in first ? first[tid] : 0)
    if (d > 0) { ran[tid] = d; on[tid] = f[37]; owner[tid] = pid; task[tid] = name }
    next
  }
  # Fields of one open file follow one another; duplicates share a client id.
  /\/fdinfo\// {
    c = index($0, ":drm-"); file = substr($0, 1, c - 1); rest = substr($0, c + 1)
    split(file, path, "/"); split(rest, kv, /:[ \t]*/)
    if (kv[1] == "drm-pdev") { gpu = substr(rest, index(rest, ":") + 1); gsub(/[ \t]/, "", gpu); dev[file] = gpu; next }
    if (kv[1] == "drm-client-id") { client[file] = kv[2]; next }
    if (kv[1] ~ /capacity/ || kv[2] !~ /ns$/) next
    engine = substr(kv[1], 12); key = dev[file] SUBSEP client[file] SUBSEP engine
    if (shot == 1) engine1[key] = kv[2] + 0
    else if (key in engine1 && !(key in seen)) {
      seen[key] = 1; d = kv[2] - engine1[key]
      if (d > 0) spent[dev[file] SUBSEP engine SUBSEP path[3]] += d
    }
  }
  END {
    time = at[2] - at[1]; if (time <= 0) exit 1
    for (cpu in busy) printf "C\t%s\t%.1f\n", cpu, busy[cpu]
    for (tid in ran) printf "P\t%s\t%.1f\t%s\t%s\t%s\n", on[tid], ran[tid] * 100 / (hz * time), owner[tid], proc[owner[tid]], task[tid] | "sort -t\"\t\" -k3,3nr | head -n 400"
    # What the card did beyond graphics and Vulkan or OpenGL compute was ROCm,
    # shared out by the units each process held.
    for (key in spent) {
      split(key, k, SUBSEP)
      if (k[2] ~ /^(gfx|compute)$/) known[k[1]] += spent[key] / (time * 1e7)
    }
    for (key in held) {
      split(key, k, SUBSEP)
      units = held[key] / looks[k[1]]
      printf "O\t%s\t%d\t%s\t%s\n", k[1], units < 1 ? 1 : units + 0.5, k[2], proc[k[2]]
      rocm = whole[k[1]] / looks[k[1]] - known[k[1]]
      if (rocm > 0) spent[k[1] SUBSEP "compute" SUBSEP k[2]] += rocm * held[key] / all_held[k[1]] * time * 1e7
    }
    for (key in spent) {
      split(key, k, SUBSEP)
      printf "E\t%s\t%s\t%.1f\t%s\t%s\n", k[1], k[2], spent[key] / (time * 1e7), k[3], proc[k[3]] | "sort -t\"\t\" -k4,4nr"
    }
  }' hz="$(getconf CLK_TCK 2>/dev/null || echo 100)"
