# use openssl to get cert info
cert()
{
host="$1"
port="${2:-443}"
openssl s_client -showcerts -verify 5 -connect $host:$port 2>&1
}

certinfo() {
    if [ -n "$1" ]; then
        openssl x509 -in "$1" -text -noout
    else
        openssl x509 -text -noout
    fi
}

# use ssh-keyscan to get ssh cert expiration info
# usage ssh-cert-expiration hosts.txt [parallelism]
ssh-cert-expiration() {
    local file parallel
    file="$1"
    parallel="${2:-50}"

    grep -v '^[[:space:]]*$' "$file" | xargs -P "$parallel" -I {} bash -c '
        host="$1"
        cert=$(ssh-keyscan -T 5 -t rsa,ecdsa,ed25519 -c "$host" 2>/dev/null | ssh-keygen -L -f - 2>/dev/null)
        valid=$(echo "$cert" | sed -n "s/.*Valid:.* to \(.*\)/\1/p" | head -1)
        if [ -z "$valid" ]; then
            printf "%s\tNO CERT / unreachable\n" "$host"
        else
            printf "%s\t%s\n" "$host" "$valid"
        fi
    ' _ {}
}

# Print the cert chain served by host:port as PEM, or only the CA with --ca
cert-pem() {
  local ca_only=false
  if [ "$1" = "--ca" ]; then ca_only=true; shift; fi
  local host=$1 port=${2:-443}
  if [ -z "$host" ]; then
    echo "usage: cert-pem [--ca] host [port]" >&2
    return 1
  fi

  local chain
  chain=$(timeout 5 openssl s_client -connect "$host:$port" -servername "$host" -showcerts </dev/null 2>/dev/null \
    | awk '/-----BEGIN CERTIFICATE-----/,/-----END CERTIFICATE-----/')
  if [ -z "$chain" ]; then
    echo "cert-pem: no certificate received from $host:$port" >&2
    return 1
  fi

  if ! $ca_only; then
    printf '%s\n' "$chain"
    return
  fi

  # Walk the chain from the end looking for the self-signed root
  local n i cert subj iss
  n=$(grep -c 'BEGIN CERTIFICATE' <<<"$chain")
  for ((i = n; i >= 1; i--)); do
    cert=$(awk -v i="$i" '/BEGIN CERTIFICATE/ {c++} c == i; /END CERTIFICATE/ && c == i {exit}' <<<"$chain")
    subj=$(openssl x509 -noout -subject <<<"$cert")
    iss=$(openssl x509 -noout -issuer <<<"$cert")
    if [ "${subj#*=}" = "${iss#*=}" ]; then
      printf '%s\n' "$cert"
      return
    fi
  done

  echo "cert-pem: $host:$port did not send a self-signed root; printing the last cert in the chain" >&2
  awk -v i="$n" '/BEGIN CERTIFICATE/ {c++} c == i' <<<"$chain"
}
