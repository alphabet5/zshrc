# Drop MDS caches across a rook-ceph cluster in parallel, reporting caps before/after.
# Works in bash and zsh.
# Usage: mds_cache_drop [-t|--timeout SECONDS] [kubectl-rook-ceph flags]
#   e.g. mds_cache_drop                      # 120s timeout, default namespace
#        mds_cache_drop -t 300 -n rook-ceph
mds_cache_drop() {
  # zsh: no job-control chatter for background jobs; options restored on return
  [[ -n ${ZSH_VERSION-} ]] && setopt localoptions nomonitor nonotify

  local timeout=120
  local -a plugin_args=()

  while (( $# )); do
    case $1 in
      -t|--timeout)
        [[ -n ${2-} ]] || { echo "mds_cache_drop: $1 requires a value" >&2; return 1; }
        timeout=$2; shift 2 ;;
      --timeout=*)
        timeout=${1#*=}; shift ;;
      *)
        plugin_args+=("$1"); shift ;;
    esac
  done
  [[ $timeout =~ ^[0-9]+$ ]] || { echo "mds_cache_drop: timeout must be an integer (seconds), got '$timeout'" >&2; return 1; }
  command -v jq >/dev/null || { echo "mds_cache_drop: jq is required" >&2; return 1; }

  local -a rk=(kubectl rook-ceph "${plugin_args[@]}")
  local -a mds_list=()
  local -A before after pids drop_result
  local d caps rc tmpdir delta pid

  # All active MDS daemons across all filesystems
  while IFS= read -r d; do
    [[ -n $d ]] && mds_list+=("$d")
  done < <(
    "${rk[@]}" ceph fs dump -f json 2>/dev/null |
      jq -r '.filesystems[].mdsmap.info[] | select(.state == "up:active") | .name'
  )
  if (( ${#mds_list[@]} == 0 )); then
    echo "mds_cache_drop: no active MDS daemons found" >&2
    return 1
  fi
  printf '[%s] found %d active MDS: %s\n' "$(date +%T)" "${#mds_list[@]}" "${mds_list[*]}"

  # Caps before
  for d in "${mds_list[@]}"; do
    caps=$("${rk[@]}" ceph tell "mds.$d" perf dump mds_mem 2>/dev/null | jq -r '.mds_mem.cap // empty' 2>/dev/null)
    before[$d]=${caps:-?}
    printf '[%s] mds.%s caps before: %s\n' "$(date +%T)" "$d" "${before[$d]}"
  done

  # Cache drops, all in parallel
  tmpdir=$(mktemp -d) || return 1
  printf '[%s] dropping caches on %d MDS in parallel (timeout %ss)...\n' "$(date +%T)" "${#mds_list[@]}" "$timeout"
  for d in "${mds_list[@]}"; do
    # braces + 2>/dev/null hide bash's "[1] 12345" job notices
    { "${rk[@]}" ceph tell "mds.$d" cache drop "$timeout" >"$tmpdir/$d.out" 2>&1 & } 2>/dev/null
    pid=$!            # zsh: `assoc[$k]=$!` stores a literal '$!', so go via a scalar
    pids[$d]=$pid
  done

  for d in "${mds_list[@]}"; do
    wait "${pids[$d]}"; rc=$?
    if (( rc == 0 )); then
      drop_result[$d]=ok
      printf '[%s] mds.%s cache drop finished\n' "$(date +%T)" "$d"
    else
      drop_result[$d]="FAILED(rc=$rc)"
      printf '[%s] mds.%s cache drop FAILED (rc=%d): %s\n' "$(date +%T)" "$d" "$rc" "$(<"$tmpdir/$d.out")" >&2
    fi
  done
  rm -rf "$tmpdir"

  # Caps after
  for d in "${mds_list[@]}"; do
    caps=$("${rk[@]}" ceph tell "mds.$d" perf dump mds_mem 2>/dev/null | jq -r '.mds_mem.cap // empty' 2>/dev/null)
    after[$d]=${caps:-?}
    printf '[%s] mds.%s caps after:  %s\n' "$(date +%T)" "$d" "${after[$d]}"
  done

  # Summary
  echo
  printf '%-28s %12s    %-12s %-12s %s\n' "mds" "before" "after" "(delta)" "status"
  printf '%-28s %12s    %-12s %-12s %s\n' "---" "------" "-----" "-------" "------"
  for d in "${mds_list[@]}"; do
    delta=""
    if [[ ${before[$d]} =~ ^[0-9]+$ && ${after[$d]} =~ ^[0-9]+$ ]]; then
      delta="($(( after[$d] - before[$d] )))"
    fi
    printf '%-28s %12s -> %-12s %-12s %s\n' "$d" "${before[$d]}" "${after[$d]}" "$delta" "${drop_result[$d]}"
  done
}