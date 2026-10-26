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
