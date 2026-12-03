am-silences() {
  local am="${1:-${ALERTMANAGER_URL:-http://localhost:9093}}"
  jq -n \
    --slurpfile s <(curl -fsS "$am/api/v2/silences") \
    --slurpfile a <(curl -fsS "$am/api/v2/alerts") '
    [ $s[0][]
      | select(.status.state == "active")
      | . as $sil
      | [ $a[0][] | select(any(.status.silencedBy[]?; . == $sil.id)) ] as $hits
      | {
          id:           $sil.id,
          silenced_by:  $sil.createdBy,
          description:  $sil.comment,
          alert_count:  ($hits | length),
          alerts:       $hits
        }
    ]'
}
