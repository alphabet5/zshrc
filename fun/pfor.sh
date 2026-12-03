pfor() {
  emulate -L zsh                 # clean, predictable zsh options for this fn
  setopt no_notify               # no async [n] done lines
  zmodload zsh/parameter 2>/dev/null

  local limit=20 trace=0
  while [[ $1 == -j || $1 == -x ]]; do
    [[ $1 == -j ]] && { limit=$2; shift 2; }
    [[ $1 == -x ]] && { trace=1; shift; }
  done
  local cmd=$1; shift

  local dir; dir=$(mktemp -d) || return 1
  local -a files
  local n=0 item

  for item in "$@"; do
    # gate: while at the limit, wait for any job to finish
    while (( ${#jobstates} >= limit )); do wait; done
    (( n++ ))
    files+="$dir/$n"
    {
      (( trace )) && print -r -- "+ $cmd $item"
      "$cmd" "$item"
    } >"$dir/$n" 2>&1 &
  done
  wait                            # all done

  local f
  for f in $files; do cat "$f"; done
  rm -rf "$dir"
}