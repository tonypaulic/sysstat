#!/bin/sh
#
# genmon script: display system (cpu, mem, dh) stats
# Runs on Linux and the BSD.
# ***Don't set the period cycle to less that 1 second - reccomend 5s

# --- Settings ----------------------------------------------------------------

ICON=""			# icon name if displayed before the output
HD_PATH=/		# file system to report on (any path on it)
NUMPROC=9		# number of active processes to list in tooltip
MERGE_PROCS=1	# whether to sum duplicate process names into one entry

# --- Support Functions -------------------------------------------------------

# get which os you are running
os=$(uname -s)

# escape text for Pango markup
esc () {
	printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

# busy total CPU time counters since boot
cpu_times () {
	case $os in
		Linux)
			awk '$1 == "cpu" { t = 0; for (i = 2; i <= NF; i++) t += $i
			                   print t - $5 - $6, t; exit }' /proc/stat ;;
		*)
			sysctl -n kern.cp_time | awk '{ gsub(/[^0-9]+/, " ")
			    n = split($0, v, " "); t = 0; for (i = 1; i <= n; i++) t += v[i]
			    print t - v[n], t }' ;;
	esac
}

# total available memory in KiB
memory () {
	case $os in
		Linux)
			awk '/^MemTotal:/ { t = $2 } /^MemAvailable:/ { a = $2 }
			     END { print t, a }' /proc/meminfo ;;
		FreeBSD)
			echo "$(sysctl -n hw.physmem) $(sysctl -n hw.pagesize)" \
			     "$(sysctl -n vm.stats.vm.v_free_count) $(sysctl -n vm.stats.vm.v_inactive_count)" |
				awk '{ print int($1 / 1024), int(($3 + $4) * $2 / 1024) }' ;;
		*)
			total=$(sysctl -n hw.physmem64 2>/dev/null || sysctl -n hw.physmem)
			vmstat -s | awk -v total="$total" '
				/bytes per page/ { ps = $1 } / pages free$/ { f = $1 } / pages inactive$/ { i = $1 }
				END { print int(total / 1024), int((f + i) * ps / 1024) }' ;;
	esac
}

# format tooltip output for processes
#   $1 = ps field to report (pcpu or pmem)
#   if MERGE_PROCS=1, values for processes sharing a name are summed and
#   instance count appended
top_procs () {
	LC_ALL=C ps -A -o "$1=" -o comm= |
		LC_ALL=C awk -v merge="$MERGE_PROCS" '
			{ v = $1; sub(/^[ \t]*[^ \t]+[ \t]+/, "")
			  if (merge == 1) { sum[$0] += v; cnt[$0]++ }
			  else printf "%s\t%s\n", v, $0 }
			END { if (merge == 1) for (n in sum)
			          printf "%s\t%s%s\n", sum[n], n,
			                 (cnt[n] > 1 ? " (x" cnt[n] ")" : "") }' |
		sort -t "$(printf '\t')" -k1,1rn | head -n "$NUMPROC" |
		LC_ALL=C awk -F '\t' '{ printf "%5.1f\t%s\n", $1, $2 }'
}

# --- Get the data ------------------------------------------------------------

# get CPU info: usage over one second
read -r busy1 total1 <<EOT
$(cpu_times)
EOT
sleep 1
read -r busy2 total2 <<EOT
$(cpu_times)
EOT
CPU=$(awk -v b="$((busy2 - busy1))" -v t="$((total2 - total1))" \
	'BEGIN { printf "%02d", (t > 0 ? b * 100 / t : 0) }')
CPULOAD=$(uptime | sed 's/.*\(load averages*:\)/\1/')
TOPCPU=$(top_procs pcpu)

# get memory info
read -r memtotal memavail <<EOT
$(memory)
EOT
MEMTOT=$(awk -v t="$memtotal" 'BEGIN { printf "%0.1f", t / 1048576 }')
MEMUSED=$(awk -v t="$memtotal" -v a="$memavail" 'BEGIN { printf "%0.1f", (t - a) / 1048576 }')
MEMUSAGE=$(awk -v t="$memtotal" -v a="$memavail" 'BEGIN { printf "%02d", (t - a) * 100 / t }')
TOPMEM=$(top_procs pmem)

# get hard drive usage info
read -r HD HDUSED HDSIZE TOPHD <<EOT
$(df -kP "$HD_PATH" | awk 'NR == 2 { cap = $5; sub(/%/, "", cap)
	printf "%02d\t%0.1f\t%0.1f\t%s\t%0.1fG\t%0.1fG\t%0.1fG\t%s\t%s\n", cap, $3 / 1048576, $2 / 1048576,
	       $1, $2 / 1048576, $3 / 1048576, $4 / 1048576, $5, $6 }')
EOT

# --- Show it -----------------------------------------------------------------

case $ICON in
	'') ICO_STR="" ;;
	*) ICO_STR="<icon>$ICON</icon>" ;;
esac

echo "$ICO_STR<txt> $CPU $MEMUSAGE $HD </txt><txtclick>xfce4-taskmanager</txtclick>
<tool><small><tt>===== CPU $(esc "$CPULOAD") =====
$(esc "$TOPCPU")

===== MEM: $MEMUSED of $MEMTOT GB in use =====
$(esc "$TOPMEM")

===== HD usage: $HDUSED of $HDSIZE GB in use =====
$(esc "$TOPHD")</tt></small></tool>"

exit 0
