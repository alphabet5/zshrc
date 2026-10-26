# Kill (restart) a specific container inside a pod, matched by partial name or label.
# Defaults to the pod's first/primary container when -c is omitted.
#
#   k kill -n <namespace> [-c <container>] [-s <signal>] <partial-pod-name>
#   k kill -n <namespace> [-c <container>] [-s <signal>] -l <label-selector>
#
# Partial pod-name matching works like stern (regex against the pod name). If
# several pods match, the shortest name wins (closest to an exact match).
#
# "Kills" by exec-ing into the container and sending a signal to PID 1, which
# makes the kubelet restart just that container while the rest of the pod keeps
# running. Default signal is TERM; the app must handle it (SIGKILL cannot be
# delivered to PID 1 from within its own namespace).
k-kill() {
  local namespace="" container="" label="" name_pattern="" signal="TERM"

  while [ $# -gt 0 ]; do
    case "$1" in
      -n) namespace="$2"; shift 2 ;;
      -c) container="$2"; shift 2 ;;
      -l) label="$2"; shift 2 ;;
      -s) signal="$2"; shift 2 ;;
      *)  name_pattern="$1"; shift ;;
    esac
  done

  if [ -z "$namespace" ]; then
    echo "Usage: k kill -n <namespace> [-c <container>] [-s <signal>] (<partial-pod-name> | -l <label>)"
    return 1
  fi
  if [ -z "$label" ] && [ -z "$name_pattern" ]; then
    echo "Provide a partial pod name or a label selector (-l)."
    return 1
  fi

  # Find matching (non-terminating) pods, then take the shortest name (like kgp).
  local pods pod
  if [ -n "$label" ]; then
    pods=$(kubectl get pods -n "$namespace" -l "$label" -o json \
      | jq -r '.items[] | select(.metadata.deletionTimestamp | not) | .metadata.name')
  else
    pods=$(kubectl get pods -n "$namespace" -o json \
      | jq -r --arg re "$name_pattern" '.items[] | select(.metadata.deletionTimestamp | not) | select(.metadata.name | test($re)) | .metadata.name')
  fi

  pod=$(echo "$pods" | awk 'NF{ print length($0), $0 }' | sort -n | cut -d " " -f 2- | grep -m 1 .)

  if [ -z "$pod" ]; then
    echo "No matching pod found in namespace '$namespace'."
    return 1
  fi

  # Default to the first/primary container if none was specified.
  if [ -z "$container" ]; then
    container=$(kubectl get pod -n "$namespace" "$pod" -o json | jq -r '.spec.containers[0].name')
  fi

  echo "kubectl exec -n $namespace $pod -c $container -- kill -s $signal 1"
  kubectl exec -n "$namespace" "$pod" -c "$container" -- kill -s "$signal" 1
}
