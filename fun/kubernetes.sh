seal(){
    if [ -z "$KUBESEAL_CERT" ]; then
        echo -n $1 | kubeseal --controller-namespace=$KUBESEAL_NAMESPACE --controller-name=$KUBESEAL_CONTROLLER_NAME --scope=$KUBESEAL_SCOPE --raw --from-file=/dev/stdin && echo ''
    else
        echo -n $1 | kubeseal --scope=$KUBESEAL_SCOPE --raw --from-file=/dev/stdin --cert=$KUBESEAL_CERT && echo ''
    fi
}
sealnc() {
  echo -n $1 | kubeseal --scope=$KUBESEAL_SCOPE --raw --from-file=/dev/stdin --controller-name=sealed-secrets-controller --controller-namespace=sealed-secrets
}
kgp() {
  if [ $2 ]; then
    a=$(kubectl get pods -o json -A | jq -r '.items[] | select((.metadata.name | test("'$1'")) or (.metadata.labels? | select(type == "object") | to_entries | any(.value | test("'$1'")))) | select((.metadata.name | test("'$2'")) or (.metadata.labels[] | test("'$2'"))) | "\(.metadata.namespace) \(.metadata.name)"')
  else
    a=$(kubectl get pods -o json -A | jq -r '.items[] | select((.metadata.name | test("'$1'")) or (.metadata.labels? | select(type == "object") | to_entries | any(.value | test("'$1'")))) | "\(.metadata.namespace) \(.metadata.name)"')
  fi
  echo $a | awk '{ print length($0) " " $0; }' | sort -n | cut -d " " -f 2- | grep -m 1 .
}
kgpa() {
  if [ $2 ]; then
    echo $(kubectl get pods -o json -A | jq -r '.items[] | select(.metadata.namespace | test(".*'$1'.*")) | select((.metadata.name | test(".*'$2'.*")) or (.metadata.labels[] | test(".*'$2'.*"))) | ""')
  else
    echo $(kubectl get pods -o json -A | jq -r '.items[] | select((.metadata.name | test(".*'$1'.*")) or (.metadata.labels[] | test(".*'$1'.*"))) | "\(.metadata.namespace) \(.metadata.name)"')
  fi
}
# exclude terminating pods (any that have metadata.deletionTimestamp set)
kgpnt() {
  if [ $2 ]; then
    a=$(kubectl get pods -o json -A | jq -r '.items[] | select(.metadata.deletionTimestamp | not) |select((.metadata.name | test("'$1'")) or (.metadata.labels? | select(type == "object") | to_entries | any(.value | test("'$1'")))) | select((.metadata.name | test("'$2'")) or (.metadata.labels[] | test("'$2'"))) | "\(.metadata.namespace) \(.metadata.name)"')
  else
    a=$(kubectl get pods -o json -A | jq -r '.items[] | select(.metadata.deletionTimestamp | not) | select((.metadata.name | test("'$1'")) or (.metadata.labels? | select(type == "object") | to_entries | any(.value | test("'$1'")))) | "\(.metadata.namespace) \(.metadata.name)"')
  fi
  echo $a | awk '{ print length($0) " " $0; }' | sort -n | cut -d " " -f 2- | grep -m 1 .
}

k() {
  container=""
  case "$1" in
    ex|exsh)
      action="$1"
      shift
      args=()
      while [ $# -gt 0 ]; do
        case "$1" in
          -c)
            container="$2"
            shift 2
            ;;
          *)
            args+=("$1")
            shift
            ;;
        esac
      done
      set -- "$action" "${args[@]}"
      ;;
  esac
  case "$1" in
    ex|exsh|sniff|env|nsenter|l|delete|)
      if [ $3 ]; then
        pod=($(kgp $2 $3))
        podnt=($(kgpnt $2 $3))
      else
        pod=($(kgp $2))
        podnt=($(kgpnt $2))
      fi
    ;;
  esac
  cflag=""
  if [ -n "$container" ]; then
    cflag="-c $container"
  fi
  case "$1" in
    ex)
      echo "kubectl exec --stdin --tty -n "${podnt[1]}" "${podnt[2]}" $cflag -- bash"
      kubectl exec --stdin --tty -n ${podnt[1]} ${podnt[2]} ${=cflag} -- bash
      ;;
    exsh)
      echo "kubectl exec --stdin --tty -n "${podnt[1]}" "${podnt[2]}" $cflag -- sh"
      kubectl exec --stdin --tty -n ${podnt[1]} ${podnt[2]} ${=cflag} -- sh
      ;;
    sniff)
      if [ $5 ]; then
        echo "kubectl sniff -p --socket /run/k3s/containerd/containerd.sock -n "${pod[1]}" "${pod[2]}" "$4" "$5""
        kubectl sniff -p --socket /run/k3s/containerd/containerd.sock -n ${pod[1]} ${pod[2]} $4 $5
      else
        echo "kubectl sniff -p --socket /run/k3s/containerd/containerd.sock -n "${pod[1]}" "${pod[2]}""
        kubectl sniff -p --socket /run/k3s/containerd/containerd.sock -n ${pod[1]} ${pod[2]}
      fi
      ;;
    delete)
        if [ -n "${podnt[1]}" ] && [ -n "${podnt[2]}" ]; then
            echo "kubectl delete pod -n "${podnt[1]}" "${podnt[2]}"";
            kubectl delete pod -n "${podnt[1]}" "${podnt[2]}"
        else
            echo "Pod namespace or name not found."
        fi
      ;;
    env)
      echo "kubectl get pod -n \"${pod[1]}\" \"${pod[2]}\" -o yaml | yq '.status.containerStatuses[0].containerID' | sed -r 's/containerd:\/\/(.*)/\1/g'"
      cid=$(kubectl get pod -n "${pod[1]}" "${pod[2]}" -o yaml | yq '.status.containerStatuses[0].containerID' | sed -r 's/containerd:\/\/(.*)/\1/g')
      echo "kubectl get pod -n \"${pod[1]}\" \"${pod[2]}\" -o yaml | yq '.spec.nodeName'"
      node=$(kubectl get pod -n "${pod[1]}" "${pod[2]}" -o yaml | yq '.spec.nodeName')
      echo "ssh $node \"sudo ... crictl inspect -o yaml $cid\" | yq '.info.runtimeSpec.process.env[]'"
      ssh $node "sudo CRI_CONFIG_FILE=/var/lib/rancher/rke2/agent/etc/crictl.yaml /var/lib/rancher/rke2/bin/crictl inspect -o yaml $cid" \
        | yq '.info.runtimeSpec.process.env[]'
      ;;
    nsenter)
      echo "kubectl get pod -n "${pod[1]}" "${pod[2]}" -o yaml | yq '.status.containerStatuses[0].containerID' | sed -r 's/containerd:\/\/(.*)/\1/g'"
      cid=($(kubectl get pod -n "${pod[1]}" "${pod[2]}" -o yaml | yq '.status.containerStatuses[0].containerID' | sed -r 's/containerd:\/\/(.*)/\1/g'))
      echo "kubectl get pod -n "${pod[1]}" "${pod[2]}" -o yaml | yq '.spec.nodeName'"
      node=$(kubectl get pod -n "${pod[1]}" "${pod[2]}" -o yaml | yq '.spec.nodeName')
      echo "echo \$(ssh $node \"sudo CRI_CONFIG_FILE=/var/lib/rancher/rke2/agent/etc/crictl.yaml /var/lib/rancher/rke2/bin/crictl inspect -o yaml $cid\") | yq '.info.pid'"
      all=$(ssh $node "sudo CRI_CONFIG_FILE=/var/lib/rancher/rke2/agent/etc/crictl.yaml /var/lib/rancher/rke2/bin/crictl inspect -o yaml $cid")
      # echo $all
      # yq avoids issues with newlines and json quoting weirdness / invalid json output from crictl
      # https://github.com/kubernetes-sigs/cri-tools/pull/1493 (plus some other issues)
      pid=$(echo $all | yq '.info.pid')
      echo "ssh -t ${node} 'sudo nsenter -t ${pid} -n -- bash -l'"
      ssh -t $node 'sudo nsenter -t '$pid' -n -- bash -l'
      ;;
    l)
      echo $a
      echo "kubectl logs -f -n ${pod[1]} ${pod[2]}"
      kubectl logs -f -n ${pod[1]} ${pod[2]}
      ;;
    c) 
      kubectl config use-context $2
      ;;
    certs)
      ssh $2 "timeout 1 openssl s_client -connect 127.0.0.1:10257 -showcerts 2>&1 | grep -A 19 -m 1 'BEGIN CERTIFICATE' | sudo tee /var/lib/rancher/rke2/server/tls/kube-controller-manager/kube-controller-manager.crt & timeout 1 openssl s_client -connect 127.0.0.1:10259 -showcerts 2>&1 | grep -A 19 -m 1 'BEGIN CERTIFICATE' | sudo tee /var/lib/rancher/rke2/server/tls/kube-scheduler/kube-scheduler.crt &"
      ;;
    ceph)
      case "$2" in
        archive)
          kubectl rook-ceph ceph crash ls | grep -v '^ID' | awk '{print $1}' | xargs -L 1 kubectl rook-ceph ceph crash archive
          ;;
        *)
          kubectl rook-ceph "$@"
          ;;
      esac
      ;;
    get)
      case "$2" in
        cluster|clusters)
          shift 2 # Remove "get" and "clusters" from the arguments
          kubectl get clusters.postgresql.cnpg.io "$@"
          ;;
      esac
      ;;
    rados)
      kubectl rook-ceph "$@"
      ;;
    fix-rbd)
        if echo "$2" | grep -q 'csi-vol'; then
            if [ -z "$CEPH_RBD_CSI_NAMESPACE" ]; then
                rbdpods=$(kubectl get pods -A -o=jsonpath='{range .items[*]}{.metadata.namespace} {.metadata.name}{"\n"}{end}' | grep ceph | grep rbd | grep -v provisioner)
            else
                rbdpods=$(kubectl get pods -n $CEPH_RBD_CSI_NAMESPACE -o=jsonpath='{range .items[*]}{.metadata.namespace} {.metadata.name}{"\n"}{end}' | grep ceph | grep rbd | grep -v provisioner)
            fi
            while IFS= read -r p; do
                ns=$(echo $p | awk '{print $1}')
                pod=$(echo $p | awk '{print $2}')
                rbddevices=$(kubectl exec -n $ns $pod -c csi-rbdplugin -- rbd device list)
                if echo "$rbddevices" | grep -q "$2"; then
                    echo "Found a matching csi-vol."
                    echo "$rbddevices" | grep "$2";
                    echo "In namespace: $ns, pod: $pod"
                    device=$(echo "$rbddevices" | grep "$2" | awk '{print $5}')
                    echo "kubectl exec -n $ns $pod -c csi-rbdplugin -- umount $device"
                    kubectl exec -n $ns $pod -c csi-rbdplugin -- umount $device
                    echo "kubectl exec -n $ns $pod -c csi-rbdplugin -- rbd unmap $device"
                    kubectl exec -n $ns $pod -c csi-rbdplugin -- rbd unmap $device
                fi
            done <<< "$rbdpods"
        else
            echo "No csi-vol specified to unmount/unmap. Exiting. (format should be: k fix-rbd csi-vol-0d5d469e-4842-4c07-a0b8-42fbaed7b4f9)"
        fi
      ;;
    finalize)
      case "$2" in
        help)
          echo "finalize <kind> [-A] [-n <namespace>] [-l <label>]"
          echo "This removes any finalizers from the resource with kubectl patch <kind> -n <namespace> <name> -p '{\"metadata\":{\"finalizers\":null}}'"
          ;;
        *)
          resources="$(kubectl get ${@:2} -o json | jq -r '.items[] | .kind|=ascii_downcase | "\(.kind) -n \(.metadata.namespace) \(.metadata.name)"')"
          finalizers='{"metadata":{"finalizers":null}}'
          echo "$resources" | while IFS= read -r resource; do
            read -A args <<< "$resource"
            echo "kubectl patch ${args[@]} -p '$finalizers' --type=merge"
            kubectl patch "${args[@]}" -p $finalizers --type=merge &
          done;
          wait
          ;;
        esac
    ;;
    evicted)
      kubectl get pods -A | grep Evicted | awk '{print $1 " " $2}' | xargs -L 1 bash -c 'kubectl delete pods -n $0 $1'
      ;;
    node)
      kubectl run node-debug \
        --rm -it \
        --image=$DEBUG_IMAGE \
        --overrides='{"apiVersion": "v1", "spec": {"nodeName": "'$2'","hostNetwork": true,"hostPID": true,"containers": [{"name": "ubuntu","image": "'$DEBUG_IMAGE'","stdin": true,"tty": true}]}}' \
        -- bash
    ;;
    config)
        case "$2" in
          merge)
            shift 2
            yq eval-all '. as $item ireduce ({};
                    .clusters += $item.clusters |
                    .users += $item.users |
                    .contexts += $item.contexts |
                    .clusters |= unique_by(.name) |
                    .users |= unique_by(.name) |
                    .contexts |= unique_by(.name) |
                    .current-context = $item."current-context"
                )' "$@"
          ;;
        esac
    ;;
  esac
}

# Print the expiry of the PEM cert on stdin as "YYYY-MM-DD (Nd)"
_kce_expiry() {
  local enddate
  enddate=$(openssl x509 -noout -enddate 2>/dev/null | cut -d= -f2 | tr -s ' ')
  [ -n "$enddate" ] || { printf -- "-\n"; return; }
  jq -rn --arg d "$enddate" '($d | strptime("%b %d %H:%M:%S %Y GMT") | mktime) as $t
    | "\($t | strftime("%Y-%m-%d")) (\((($t - now) / 86400) | floor)d)"'
}

# Show the served cert and CA expiry for every cluster in the current kubeconfig
kube-cert-expiry() {
  local name server ca_data ca_file insecure hostport host served ca
  {
    printf 'CLUSTER\tSERVER\tSERVED CERT\tCA\n'
    while IFS=$'\x1f' read -r name server ca_data ca_file insecure; do
      hostport=${server#*://}
      hostport=${hostport%%/*}
      if [[ $hostport == *\] || $hostport != *:* ]]; then hostport+=":443"; fi
      host=${hostport%:*}; host=${host#\[}; host=${host%\]}

      served=$(timeout 5 openssl s_client -connect "$hostport" -servername "$host" </dev/null 2>/dev/null | _kce_expiry)
      [ "$served" = "-" ] && served="unreachable"

      if [ -n "$ca_data" ]; then
        ca=$(printf '%s' "$ca_data" | base64 -d 2>/dev/null | _kce_expiry)
      elif [ -n "$ca_file" ]; then
        ca=$(_kce_expiry < "$ca_file")
      elif [ "$insecure" = "true" ]; then
        ca="insecure-skip-verify"
      else
        ca="system trust"
      fi

      printf '%s\t%s\t%s\t%s\n' "$name" "$server" "$served" "$ca"
    done < <(kubectl config view --raw -o json | jq -r '.clusters[] | [
        .name, .cluster.server,
        (.cluster["certificate-authority-data"] // ""),
        (.cluster["certificate-authority"] // ""),
        (.cluster["insecure-skip-tls-verify"] // false | tostring)
      ] | join("\u001f")')
  } | column -t -s $'\t'
}

# schedule-debug: explain, node by node, why a Pod can't be scheduled.
#
#   source schedule-debug.sh
#   schedule-debug [-n namespace] [--context ctx] [-a|--all] [-l N] [--by-node] <pod>
#
# Output is grouped by blocking reason, largest group of nodes first; within a
# reason, nodes are bucketed by what they have in common (same taint, same label
# value, same topology domain...). Nodes marked "only blocker" fit if that one
# thing is fixed.
#
# Requires: kubectl, jq (1.6+). Read-only: only runs `kubectl get`.
#
# Re-implements the main kube-scheduler filters client-side:
#   nodeName, cordon, taints/tolerations, nodeSelector, required node affinity,
#   resource requests (cpu/memory/ephemeral-storage/extended, pod count),
#   hostPorts, PV node affinity, required pod (anti-)affinity (both directions),
#   and topologySpreadConstraints with whenUnsatisfiable=DoNotSchedule.
# Approximations: non-empty namespaceSelectors are treated as "all namespaces",
# minDomains / matchLabelKeys are ignored, CSI attach limits and RWOP conflicts
# aren't checked. It's a diagnostic, not a scheduler.

schedule-debug() (
  set -o pipefail
  local ns="" pod="" color=0 limit=15 mode=sections
  local -a ctx=() nsargs=()

  _sd_usage() { cat >&2 <<'USAGE'
usage: schedule-debug [-n namespace] [--context ctx] [-a|--all] [-l N] [--by-node] <pod>
  -a, --all      list every node in each section (default: first 15)
  -l, --limit N  list at most N nodes per group
  --by-node      one block per node instead of grouping by reason
USAGE
  }

  while (($#)); do
    case "$1" in
      -n|--namespace) ns="$2"; shift 2 ;;
      --namespace=*)  ns="${1#*=}"; shift ;;
      --context)      ctx=(--context "$2"); shift 2 ;;
      --context=*)    ctx=(--context "${1#*=}"); shift ;;
      -a|--all)       limit=0; shift ;;
      -l|--limit)     limit="$2"; shift 2 ;;
      --by-node)      mode=by-node; shift ;;
      -h|--help)      _sd_usage; return 0 ;;
      -*)             echo "unknown flag: $1" >&2; _sd_usage; return 2 ;;
      *)              pod="$1"; shift ;;
    esac
  done
  [[ -n $pod ]] || { _sd_usage; return 2; }
  for bin in kubectl jq; do
    command -v "$bin" >/dev/null || { echo "schedule-debug: $bin not found" >&2; return 1; }
  done
  [[ -n $ns ]] && nsargs=(-n "$ns")
  [[ -t 1 ]] && color=1

  local tmp; tmp=$(mktemp -d) || return 1
  trap 'rm -rf "$tmp"' EXIT
  local k=(kubectl "${ctx[@]}")

  "${k[@]}" get pod "$pod" "${nsargs[@]}" -o json >"$tmp/pod.json" || return 1
  ns=$(jq -r .metadata.namespace "$tmp/pod.json")

  "${k[@]}" get nodes -o json >"$tmp/nodes.json" || return 1
  "${k[@]}" get pods -A -o json \
    --field-selector='status.phase!=Succeeded,status.phase!=Failed' >"$tmp/pods.json" || return 1
  "${k[@]}" get pvc -n "$ns" -o json >"$tmp/pvcs.json" 2>/dev/null || echo '{"items":[]}' >"$tmp/pvcs.json"
  "${k[@]}" get pv -o json >"$tmp/pvs.json" 2>/dev/null || echo '{"items":[]}' >"$tmp/pvs.json"

  jq -r -n --arg color "$color" --arg limit "$limit" --arg mode "$mode" \
    --slurpfile pod "$tmp/pod.json" --slurpfile nodes "$tmp/nodes.json" \
    --slurpfile pods "$tmp/pods.json" --slurpfile pvcs "$tmp/pvcs.json" \
    --slurpfile pvs "$tmp/pvs.json" '
  # ---------- helpers ----------
  def c($code): if $color == "1" then "\u001b[\($code)m" + . + "\u001b[0m" else . end;
  def red: c("31"); def green: c("32"); def yellow: c("33"); def bold: c("1"); def dim: c("2");
  def pad($w): tostring | . as $s | ($w - ($s | length)) as $n | if $n > 0 then $s + (" " * $n) else $s end;

  def qty:
    if . == null then 0 else
      ((tostring
        | capture("^(?<n>[+-]?[0-9]*\\.?[0-9]+(?:[eE][+-]?[0-9]+)?)(?<u>[A-Za-z]*)$")
        | (.n | tonumber) * ({"":1,"m":0.001,"k":1e3,"M":1e6,"G":1e9,"T":1e12,"P":1e15,"E":1e18,
            "Ki":1024,"Mi":1048576,"Gi":1073741824,"Ti":1099511627776,"Pi":1125899906842624,
            "Ei":1152921504606846976}[.u] // 1)) // 0)
    end;
  def human($r):
    if $r == "cpu" then (if . < 1 then "\((. * 1000) | round)m" else "\((. * 100 | round) / 100)" end)
    elif ($r == "memory" or $r == "ephemeral-storage" or ($r | startswith("hugepages"))) then
      (if (. >= 1073741824 or . <= -1073741824) then "\((. / 1073741824 * 10 | round) / 10)Gi"
       else "\((. / 1048576) | round)Mi" end)
    else "\(.)" end;

  # effective pod request for resource $r (input: pod)
  def creq($r):
    ([.spec.containers[]?.resources.requests[$r]? | qty] | add // 0) as $main
    | ([.spec.initContainers[]? | select(.restartPolicy == "Always") | .resources.requests[$r]? | qty] | add // 0) as $side
    | ([.spec.initContainers[]? | select(.restartPolicy != "Always") | .resources.requests[$r]? | qty] | max // 0) as $init
    | ([$main + $side, $init + $side] | max) + (.spec.overhead[$r]? | qty);

  def expr_ok($labels; $e):
    ($labels[$e.key]) as $v
    | if   $e.operator == "In"           then ($v != null and any($e.values[]; . == $v))
      elif $e.operator == "NotIn"        then ($v == null or (any($e.values[]; . == $v) | not))
      elif $e.operator == "Exists"       then $v != null
      elif $e.operator == "DoesNotExist" then $v == null
      elif $e.operator == "Gt" then ((try ($v | tonumber) catch null) as $n | $n != null and $n > ($e.values[0] | tonumber))
      elif $e.operator == "Lt" then ((try ($v | tonumber) catch null) as $n | $n != null and $n < ($e.values[0] | tonumber))
      else false end;
  def expr_desc: "\(.key) \(.operator)\(if (.values // []) | length > 0 then " [" + (.values | join(",")) + "]" else "" end)";
  def sel_desc:
    if . == null then "<none>"
    else ([(.matchLabels // {} | to_entries[] | "\(.key)=\(.value)"), (.matchExpressions[]? | expr_desc)] | join(",")) end;
  def term_ok($n; $t):
    (([$t.matchExpressions[]?] + [$t.matchFields[]?]) | length > 0)
    and ([$t.matchExpressions[]? | expr_ok($n.metadata.labels // {}; .)] | all)
    and ([$t.matchFields[]? | expr_ok({"metadata.name": $n.metadata.name}; .)] | all);
  def sel_ok($labels; $sel):
    if $sel == null then false
    else ([($sel.matchLabels // {}) | to_entries[] | $labels[.key] == .value] | all)
         and ([$sel.matchExpressions[]? | expr_ok($labels; .)] | all) end;
  def ns_ok($t; $owner; $x):
    if (($t.namespaces // []) | length) > 0 then (any($t.namespaces[]; . == $x) or $t.namespaceSelector != null)
    elif $t.namespaceSelector != null then true
    else $x == $owner end;
  def tol_ok($tol; $t):
    (($tol.effect // "") == "" or $tol.effect == $t.effect)
    and (if ($tol.key // "") == "" then $tol.operator == "Exists"
         else $tol.key == $t.key
              and ((($tol.operator // "Equal") == "Exists") or (($tol.value // "") == ($t.value // ""))) end);
  def taint_desc: "\(.key)\(if (.value // "") != "" then "=" + .value else "" end):\(.effect)";

  # ---------- data ----------
  $pod[0] as $p
  | ($nodes[0].items) as $N
  | ($pods[0].items)  as $P
  | ($pvcs[0].items // []) as $PVC
  | ($pvs[0].items  // []) as $PV
  | ($p.metadata.namespace) as $ns
  | ($p.metadata.labels // {}) as $plabels
  | def tolerated($t): any($p.spec.tolerations[]?; tol_ok(.; $t));
    def nsel_ok($n): ($n.metadata.labels // {}) as $l | [($p.spec.nodeSelector // {}) | to_entries[] | $l[.key] == .value] | all;
    def aff_ok($n):
      ($p.spec.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms) as $ts
      | $ts == null or any($ts[]; term_ok($n; .));

    ($N | map({key: .metadata.name, value: (.metadata.labels // {})}) | from_entries) as $NL
  | ($P | map(select(.spec.nodeName != null and .metadata.uid != $p.metadata.uid
                     and .status.phase != "Succeeded" and .status.phase != "Failed"))) as $running
  | ([$p.spec.containers[]?, $p.spec.initContainers[]? | .resources.requests // {} | keys[]] | unique) as $rnames
  | ($rnames | map(. as $r | {key: $r, value: ($p | creq($r))}) | from_entries) as $req
  | ($running | group_by(.spec.nodeName)
     | map({key: .[0].spec.nodeName,
            value: {count: length, pods: .,
                    used: (. as $ps | $rnames | map(. as $r | {key: $r, value: ([$ps[] | creq($r)] | add // 0)}) | from_entries)}})
     | from_entries) as $byNode
  | ([$p.spec.containers[]?.ports[]? | .hostPort // empty]) as $hp
  | ([$p.spec.volumes[]? | if .persistentVolumeClaim then .persistentVolumeClaim.claimName
                           elif .ephemeral then "\($p.metadata.name)-\(.name)" else empty end]) as $claims
  | ($claims | map(. as $c | ($PVC | map(select(.metadata.name == $c)) | .[0]) as $pvc
       | {claim: $c, pvc: $pvc,
          pv: (if $pvc.spec.volumeName? then ($PV | map(select(.metadata.name == $pvc.spec.volumeName)) | .[0]) else null end)})) as $vols
  | ([$p.spec.affinity.podAntiAffinity.requiredDuringSchedulingIgnoredDuringExecution[]? as $t
      | {t: $t, hits: [$running[] | select(ns_ok($t; $ns; .metadata.namespace) and sel_ok(.metadata.labels // {}; $t.labelSelector))
                       | {who: "\(.metadata.namespace)/\(.metadata.name)", tv: $NL[.spec.nodeName][$t.topologyKey]}]}]) as $anti
  | ([$p.spec.affinity.podAffinity.requiredDuringSchedulingIgnoredDuringExecution[]? as $t
      | {t: $t, hits: [$running[] | select(ns_ok($t; $ns; .metadata.namespace) and sel_ok(.metadata.labels // {}; $t.labelSelector))
                       | {who: "\(.metadata.namespace)/\(.metadata.name)", tv: $NL[.spec.nodeName][$t.topologyKey]}]}]) as $affin
  | ([$running[] as $e
      | $e.spec.affinity.podAntiAffinity.requiredDuringSchedulingIgnoredDuringExecution[]? as $t
      | select(ns_ok($t; $e.metadata.namespace; $ns) and sel_ok($plabels; $t.labelSelector))
      | ($NL[$e.spec.nodeName][$t.topologyKey]) as $ev | select($ev != null)
      | {key: $t.topologyKey, val: $ev, who: "\($e.metadata.namespace)/\($e.metadata.name)"}]) as $symAnti
  | ([$p.spec.topologySpreadConstraints[]? | select(.whenUnsatisfiable == "DoNotSchedule")]
     | map(. as $c
       | ([$N[] | select(nsel_ok(.) and aff_ok(.)) | (.metadata.labels // {})[$c.topologyKey] // empty] | unique) as $doms
       | ([$running[] | select(.metadata.namespace == $ns and sel_ok(.metadata.labels // {}; $c.labelSelector))
           | $NL[.spec.nodeName][$c.topologyKey] // empty]) as $hits
       | ($doms | map(. as $d | {key: $d, value: ([$hits[] | select(. == $d)] | length)}) | from_entries) as $counts
       | {c: $c, counts: $counts, min: ([$counts[]] | min // 0),
          self: (if sel_ok($plabels; $c.labelSelector) then 1 else 0 end)})) as $spread

  # ---------- per-node evaluation ----------
  # Each reason: {cat, title, k, d}
  #   cat   = section id (one section per distinct cat)
  #   title = section heading
  #   k     = sub-group key (nodes sharing k are listed together; "" = no sub-grouping)
  #   d     = per-node detail shown on the node line
  | ($req | to_entries | map(select(.value > 0)) | map(.key as $k | "\($k)=\(.value | human($k))") | join(", ")) as $reqdesc
  | ($N | map(. as $n | ($n.metadata.labels // {}) as $l
      | ($byNode[$n.metadata.name] // {count: 0, used: {}, pods: []}) as $u
      | {
        name: $n.metadata.name,
        zone: ($l["topology.kubernetes.io/zone"] // $l["failure-domain.beta.kubernetes.io/zone"] // "-"),
        group: ($l["eks.amazonaws.com/nodegroup"] // $l["karpenter.sh/nodepool"] // $l["cloud.google.com/gke-nodepool"]
                // $l["kubernetes.azure.com/agentpool"] // $l["alpha.eksctl.io/nodegroup-name"] // "-"),
        type: ($l["node.kubernetes.io/instance-type"] // $l["beta.kubernetes.io/instance-type"] // "-"),
        reasons: [
          (if ($p.spec.nodeName // "") != "" and $p.spec.nodeName != $n.metadata.name
             then {cat: "nodeName", title: "Pod is pinned by spec.nodeName to \($p.spec.nodeName)", k: "", d: ""} else empty end),

          (if $n.spec.unschedulable == true and (tolerated({key: "node.kubernetes.io/unschedulable", effect: "NoSchedule"}) | not)
             then {cat: "cordoned", title: "Node is cordoned (spec.unschedulable=true)", k: "", d: ""} else empty end),

          ($n.spec.taints[]? | select(.effect == "NoSchedule" or .effect == "NoExecute") | select(tolerated(.) | not)
             | {cat: "taint", title: "Untolerated taints", k: taint_desc, d: ""}),

          ([($p.spec.nodeSelector // {}) | to_entries[] | select($l[.key] != .value) | "\(.key)=\($l[.key] // "<unset>")"]
             | if length == 0 then empty else
               {cat: "nodeSelector",
                title: "nodeSelector does not match (requires \($p.spec.nodeSelector | to_entries | map("\(.key)=\(.value)") | join(", ")))",
                k: ("node has " + join(", ")), d: ""} end),

          (($p.spec.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms) as $ts
             | if $ts == null or any($ts[]; term_ok($n; .)) then empty
               else {cat: "nodeAffinity",
                     title: ("Required node affinity does not match (requires " + ([$ts[] | [(.matchExpressions[]?, .matchFields[]?) | expr_desc] | join(" AND ")] | join("  OR  ")) + ")"),
                     k: ("node has " + ([$ts[] | .matchExpressions[]? | select(expr_ok($l; .) | not) | "\(.key)=\($l[.key] // "<unset>")"]
                                        + [$ts[] | .matchFields[]? | select(expr_ok({"metadata.name": $n.metadata.name}; .) | not) | "\(.key)=\($n.metadata.name)"]
                                        | unique | join(", "))),
                     d: ""} end),

          ([ ($req | to_entries[] | select(.value > 0) | .key as $r | .value as $want
                | ($n.status.allocatable[$r] | qty) as $alloc | ($u.used[$r] // 0) as $used
                | select($used + $want > $alloc)
                | {r: $r, d: "\($r) \((($alloc - $used) | human($r))) free of \($alloc | human($r))"}),
             (if $n.status.allocatable.pods != null and ($u.count + 1) > ($n.status.allocatable.pods | qty)
                then {r: "pods", d: "pods \($u.count)/\($n.status.allocatable.pods)"} else empty end)
           ] | if length == 0 then empty else
               {cat: "resources", title: "Insufficient resources (pod requests \($reqdesc))",
                k: ("short on " + (map(.r) | join(" + "))), d: (map(.d) | join(", "))} end),

          ([$u.pods[]? as $o | $o.spec.containers[]?.ports[]? | .hostPort // empty | . as $h
             | select(any($hp[]; . == $h))
             | {cat: "hostPort", title: "hostPort already in use", k: "hostPort \($h)", d: "used by \($o.metadata.namespace)/\($o.metadata.name)"}] | unique[]),

          ($vols[] | select(.pv != null) | . as $v
             | ($v.pv.spec.nodeAffinity.required.nodeSelectorTerms) as $ts | select($ts != null)
             | select(any($ts[]; term_ok($n; .)) | not)
             | {cat: "pv:\($v.pv.metadata.name)",
                title: ("PersistentVolume \($v.pv.metadata.name) (claim \($v.claim)) is pinned to " + ([$ts[] | [.matchExpressions[]? | expr_desc] | join(" AND ")] | join("  OR  "))),
                k: ("node has " + ([$ts[] | .matchExpressions[]? | select(expr_ok($l; .) | not) | "\(.key)=\($l[.key] // "<unset>")"] | unique | join(", "))),
                d: ""}),

          ($anti[] | .t as $t | ($l[$t.topologyKey]) as $tv | select($tv != null)
             | [.hits[] | select(.tv == $tv)] as $m | select($m | length > 0)
             | {cat: "anti:\($t.topologyKey):\($t.labelSelector | sel_desc)",
                title: "Pod anti-affinity: cannot share \($t.topologyKey) with pods matching (\($t.labelSelector | sel_desc))",
                k: "", d: "\($t.topologyKey)=\($tv) already has \($m[0].who)\(if ($m | length) > 1 then " (+\(($m | length) - 1) more)" else "" end)"}),

          ([$symAnti[] | select($l[.key] == .val)
             | {cat: "symAnti", title: "Required anti-affinity on existing pods rejects this pod",
                k: "\(.who) (per \(.key))", d: ""}] | unique[]),

          ($affin[] | .t as $t | ($l[$t.topologyKey]) as $tv
             | {cat: "aff:\($t.topologyKey):\($t.labelSelector | sel_desc)",
                title: "Pod affinity: needs a pod matching (\($t.labelSelector | sel_desc)) in the same \($t.topologyKey)", d: ""} as $base
             | if $tv == null then $base + {k: "node has no \($t.topologyKey) label"}
               elif any(.hits[]; .tv == $tv) then empty
               elif (.hits | length) == 0 and sel_ok($plabels; $t.labelSelector) then empty
               else $base + {k: "no matching pod in \($t.topologyKey)=\($tv)"} end),

          ($spread[] | .c as $c | ($l[$c.topologyKey]) as $tv
             | {cat: "spread:\($c.topologyKey):\($c.labelSelector | sel_desc)",
                title: "Topology spread: \($c.topologyKey) maxSkew=\($c.maxSkew) for (\($c.labelSelector | sel_desc)); matching pods per domain \(.counts | tojson)",
                d: ""} as $base
             | if $tv == null then $base + {k: "node has no \($c.topologyKey) label"}
               else ((.counts[$tv] // 0) + .self - .min) as $skew | select($skew > $c.maxSkew)
                 | $base + {k: "\($tv): \(.counts[$tv] // 0) matching pods vs min \(.min) → skew \($skew)"} end)
        ]
      })) as $results

  # ---------- output ----------
  | ([$results[].name | length] | max // 4) as $w
  | ([$results[].zone | length] | max // 4) as $wz
  | ([$results[].group | length] | max // 5) as $wg
  | ([$results[].type | length] | max // 4) as $wt
  | ($limit | tonumber) as $lim
  | def nodeline($r; $d):
      "      " + ($r.name | pad($w)) + "  " + ($r.zone | pad($wz)) + "  " + ($r.group | pad($wg)) + "  " + ($r.type | pad($wt) | dim)
      + (if $d != "" then "  " + $d else "" end)
      + (([$r.reasons[].cat] | unique | length) as $nc
         | if $nc == 1 then "  " + ("◀ only blocker" | yellow)
           elif $nc > 1 then "  " + ("+\($nc - 1) other reason\(if $nc > 2 then "s" else "" end)" | dim) else "" end);
    def capped($xs; f):
      (if $lim > 0 then $xs[:$lim] else $xs end | .[] | f),
      (if $lim > 0 and ($xs | length) > $lim then "      " + ("… \(($xs | length) - $lim) more (use --all)" | dim) else empty end);

    ($results | map(select(.reasons | length == 0)) | sort_by(.name)) as $fit
  | ($results | map(select(.reasons | length > 0))) as $blocked
  # sections: one per cat, largest number of distinct nodes first
  | ([$blocked[] as $r | $r.reasons[] | {cat, title, k, d, node: $r}]
     | group_by(.cat)
     | map({cat: .[0].cat, title: .[0].title, n: (map(.node.name) | unique | length),
            subs: (group_by(.k) | map({k: .[0].k, items: (sort_by(.node.name) | unique_by(.node.name + .d))}) | sort_by(-(.items | length)))})
     | sort_by(-.n, .title)) as $sections
  | ($blocked | map(select(([.reasons[].cat] | unique | length) == 1))) as $single
  | [
      ("Pod " + "\($ns)/\($p.metadata.name)" | bold) + "  phase=\($p.status.phase)  scheduler=\($p.spec.schedulerName // "default-scheduler")  priority=\($p.spec.priority // 0)\(if $p.spec.priorityClassName then " (" + $p.spec.priorityClassName + ")" else "" end)",
      (if ($p.spec.nodeName // "") != "" then ("  already bound to node \($p.spec.nodeName) — this is not a scheduling problem" | yellow) else empty end),
      (if ($p.spec.schedulerName // "default-scheduler") != "default-scheduler"
         then ("  non-default scheduler: make sure \($p.spec.schedulerName) is running" | yellow) else empty end),
      ($vols[] | select(.pvc == null) | ("  PVC \(.claim) NOT FOUND — pod cannot schedule until it exists" | red)),
      ($vols[] | select(.pvc != null and .pvc.status.phase != "Bound")
         | ("  PVC \(.claim) is \(.pvc.status.phase) (storageClass \(.pvc.spec.storageClassName // "-")) — normal for WaitForFirstConsumer, otherwise check the provisioner" | yellow)),
      "",
      (("\($fit | length)/\($results | length) nodes can fit this pod") | if ($fit | length) > 0 then green else red end | bold),
      ($sections[] | "  " + (.n | tostring | pad(4)) + .title),
      (if ($single | length) > 0 then
         "",
         ("Closest to fitting (only one blocking reason):" | bold),
         ($single | group_by(.reasons[0].cat) | sort_by(-length)[]
           | "  " + (.[0].reasons[0].cat | sub(":.*"; "") | pad(14)) + " "
             + ((map(.name) | sort) as $ns | (if $lim > 0 then $ns[:$lim] else $ns end | join(", "))
                + (if $lim > 0 and ($ns | length) > $lim then " … +\(($ns | length) - $lim) more" else "" end)))
       else empty end),

      (if $mode == "by-node" then
         "",
         ($fit[] | ("  ✓ " + (.name | pad($w)) + "  " + .zone + "  " + .group) | green),
         ($blocked | sort_by(.name)[] | ("  ✗ " + (.name | pad($w)) | red) + "  " + (.zone | pad($wz)) + "  " + (.group | pad($wg)),
            (.reasons[] | "      - " + .title + (if .k != "" then ": " + .k else "" end) + (if .d != "" then " (" + .d + ")" else "" end)))
       else
         (if ($fit | length) > 0 then
            "", ("━━ [\($fit | length) nodes] Can schedule here" | green | bold),
            capped($fit; nodeline(.; ""))
          else empty end),
         ($sections[] |
           "",
           ("━━ [\(.n) node\(if .n == 1 then "" else "s" end)] \(.title)" | red | bold),
           (.subs[] |
             (if .k != "" then "    " + .k + ("  (\(.items | length))" | dim) else empty end),
             capped(.items; nodeline(.node; .d))))
       end),

      (if ($fit | length) == 0 and ($p.spec.nodeName // "") == "" then
         "",
         ("Hints:" | bold),
         "  - Nodes marked ◀ only blocker would take the pod if that one thing changed.",
         "  - If cluster-autoscaler says \"max node group size reached\", raise max size of the node group whose",
         "    nodes match the pod (and, for zonal PVs, in the PV zone): kubectl -n kube-system get cm cluster-autoscaler-status -o yaml"
       else empty end)
    ] | .[]
  '
  local rc=$?

  echo
  echo "Recent events:"
  "${k[@]}" get events -n "$ns" \
    --field-selector "involvedObject.kind=Pod,involvedObject.name=$(jq -r .metadata.name "$tmp/pod.json")" \
    --sort-by=.lastTimestamp 2>/dev/null | tail -n 5 | sed 's/^/  /'
  return $rc
)
