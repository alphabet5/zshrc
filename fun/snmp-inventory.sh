snmp-inventory() {
    if [[ -z "$SNMP_COMMUNITY" || $# -eq 0 ]]; then
        echo "Usage: SNMP_COMMUNITY=<community> snmp-inventory <devices.txt | host [host ...]>" >&2
        return 1
    fi
 
    # Accept either a file of hosts (one per line, # comments ok) or hosts as args
    local hosts=()
    if [[ $# -eq 1 && -f "$1" ]]; then
        mapfile -t hosts < "$1"
    else
        hosts=("$@")
    fi
 
    # For SNMPv3, replace with e.g.:
    # local snmp_opts=(-v3 -u USER -l authPriv -a SHA -A AUTHPASS -x AES -X PRIVPASS -Ovq -t 2 -r 1)
    local snmp_opts=(-v2c -c "$SNMP_COMMUNITY" -Ovq -t 2 -r 1)
 
    # sysDescr version patterns (kept in variables: bash =~ needs unquoted regex)
    local re_junos='JUNOS ([0-9][^ ;]*)'                       # Juniper
    local re_os9='Application Software Version: ([^ ;]+)'      # Dell OS9 / FTOS (FX, S, Z series)
    local re_os10='OS Version: ([^ ;]+)'                       # Dell OS10
    local re_ver='([0-9]+\.[0-9]+[0-9().]*)'                   # generic x.y[.z] fallback
 
    local host desc os ver
    echo "host,os_name,os_version,sysdescr"
    for host in "${hosts[@]}"; do
        host="${host%%[[:space:]]*}"                # trim trailing whitespace/CR from file lines
        [[ -z "$host" || "$host" == \#* ]] && continue
 
        # tr -d '\r' matters: Dell sysDescr is multi-line with CRLF endings,
        # and stray \r characters garble terminal output and the CSV
        desc=$(snmpget "${snmp_opts[@]}" "$host" 1.3.6.1.2.1.1.1.0 2>/dev/null \
               | tr -d '\r"' | tr '\n,' ' ;' | tr -s ' ')
 
        os="" ver=""
        if [[ "$desc" == *"Palo Alto"* ]]; then
            os="PAN-OS"
            ver=$(snmpget "${snmp_opts[@]}" "$host" \
                  1.3.6.1.4.1.25461.2.1.2.1.1.0 2>/dev/null | tr -d '\r"')
        elif [[ "$desc" =~ $re_junos ]]; then
            os="JUNOS";         ver="${BASH_REMATCH[1]}"
        elif [[ "$desc" =~ $re_os9 ]]; then
            os="Dell OS9/FTOS"; ver="${BASH_REMATCH[1]}"
        elif [[ "$desc" == *OS10* && "$desc" =~ $re_os10 ]]; then
            os="Dell OS10";     ver="${BASH_REMATCH[1]}"
        elif [[ "$desc" == *Dell* || "$desc" == *PowerConnect* ]] && [[ "$desc" =~ $re_ver ]]; then
            os="Dell OS6";      ver="${BASH_REMATCH[1]}"
        elif [[ "$desc" =~ $re_ver ]]; then
            os="unknown";       ver="${BASH_REMATCH[1]}"
        fi
        ver="${ver%.}"          # strip trailing sentence period (Dell OS10 style)
 
        [[ -z "$desc" ]] && desc="NO_RESPONSE"
        printf '%s,%s,%s,"%s"\n' "$host" "$os" "$ver" "$desc"
    done
}
