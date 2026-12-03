# random docker commands

## storage space utilization

```bash
for c in $(docker ps -aq); do printf "%s\t%s\n" "$(sudo du -h $(docker inspect -f '{{.LogPath}}' $c) 2>/dev/null | cut -f1)" "$(docker inspect -f '{{.Name}}' $c)"; done | sort -h
```

```bash
docker system df -v
docker ps -a --size
```

