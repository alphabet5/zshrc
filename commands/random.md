# Random commands 


## inodes

```
{ find / -xdev -printf '%h\n' | sort | uniq -c | sort -k 1 -n; } 2>/dev/null
```

## os version

```bash
run-commands host1 host2 --command 'if [ "$(uname)" = "Linux" ]; then lsb_release -a; else echo "FreeBSD"; fi;' | tee -a os.json
```

```bash
cat os.json | jq -r 'select(.errors == {}) | .name + "\t" + (.simple | split("\n")[] | select(startswith("Description:")) | sub("Description:\\s*"; ""))' | sed 's/ //g'
```

## os installed date

```bash
run-commands host1 host2 --command '[ "$(uname)" = "FreeBSD" ] && date -u -r $(stat -f "%B" /) +"%Y-%m-%dT%H:%M:%SZ" || date -u -d "@$(stat -c "%W" /)" +"%Y-%m-%dT%H:%M:%SZ"'
```



## Searching git repos for credentials

```bash
brew install git-secrets
```

```bash
python3 -m pip install trufflehog --break-system-packages
```

```bash
brew install gitleaks
```

```bash
brew install detect-secrets
```

## finding the version of nginx running and context like docker container or rke2 pod

```bash
for p in $(pgrep -f "^nginx: master"); do v=$(sudo grep -aoE "nginx/[0-9]+\.[0-9]+\.[0-9]+" /proc/$p/exe | head -1); c=$(grep -oE "[0-9a-f]{64}" /proc/$p/cgroup | tail -1); if [ -z "$c" ]; then i="host"; elif grep -q docker /proc/$p/cgroup; then i=$(sudo docker inspect -f "docker name={{.Name}} image={{.Config.Image}}" $c); else i=$(sudo CRI_CONFIG_FILE=/var/lib/rancher/rke2/agent/etc/crictl.yaml /var/lib/rancher/rke2/bin/crictl inspect -o go-template --template "rke2 ns={{index .status.labels \"io.kubernetes.pod.namespace\"}} pod={{index .status.labels \"io.kubernetes.pod.name\"}} image={{.status.image.image}}" $c); fi; echo "$(hostname) pid=$p $v $i"; done
```

