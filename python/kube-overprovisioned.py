#!/usr/bin/env python3
"""
kube-overprovisioned / kube-underprovisioned

Compares live usage (kubectl top, needs metrics-server) against resource
requests for every running pod, then prints the worst pods and a
per-namespace summary.

  kube-overprovisioned  [--context=X] [-n NS] [--threshold 0.3] [--sort mem|cpu]
  kube-underprovisioned [--context=X] [-n NS] [--threshold 1.0]

Install once:
  cp kube-overprovisioned ~/bin/ && chmod +x ~/bin/kube-overprovisioned
  ln -s kube-overprovisioned ~/bin/kube-underprovisioned

Note: `kubectl top` is a point-in-time snapshot. Run it a few times (or at
peak) before right-sizing anything.
"""
import argparse
import json
import os
import subprocess
import sys
from collections import defaultdict

# ---------- quantity parsing ----------
CPU_UNITS = {"n": 1e-9, "u": 1e-6, "m": 1e-3}
MEM_UNITS = {"Ki": 2**10, "Mi": 2**20, "Gi": 2**30, "Ti": 2**40, "Pi": 2**50, "Ei": 2**60,
             "k": 1e3, "K": 1e3, "M": 1e6, "G": 1e9, "T": 1e12, "P": 1e15, "E": 1e18, "m": 1e-3}


def parse_cpu(q):
    if not q:
        return 0.0
    q = str(q).strip()
    if q[-1] in CPU_UNITS:
        return float(q[:-1]) * CPU_UNITS[q[-1]]
    return float(q)


def parse_mem(q):
    if not q:
        return 0.0
    q = str(q).strip()
    for suf in sorted(MEM_UNITS, key=len, reverse=True):
        if q.endswith(suf):
            return float(q[: -len(suf)]) * MEM_UNITS[suf]
    return float(q)


def fmt_cpu(c):
    return f"{c * 1000:.0f}m"


def fmt_mem(b):
    return f"{b / 2**30:.1f}Gi" if b >= 2**30 else f"{b / 2**20:.0f}Mi"


def pct(used, total):
    return f"{used / total * 100:.0f}%" if total else "no-req"


# ---------- kubectl ----------
def kubectl(args, ctx):
    cmd = ["kubectl"] + ([f"--context={ctx}"] if ctx else []) + args
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(f"error running {' '.join(cmd)}:\n{r.stderr.strip()}")
    return r.stdout


def collect(ctx, ns):
    scope = ["-n", ns] if ns else ["-A"]

    # requests/limits per container (API defaulting already copies limits -> requests)
    spec = {}
    for p in json.loads(kubectl(["get", "pods", *scope, "-o", "json"], ctx))["items"]:
        if p.get("status", {}).get("phase") != "Running":
            continue
        meta = p["metadata"]
        for c in p["spec"].get("containers", []):
            res = c.get("resources", {})
            req, lim = res.get("requests", {}), res.get("limits", {})
            spec[(meta["namespace"], meta["name"], c["name"])] = (
                parse_cpu(req.get("cpu")), parse_mem(req.get("memory")),
                parse_cpu(lim.get("cpu")), parse_mem(lim.get("memory")))

    # live usage per container
    pods = defaultdict(lambda: defaultdict(float))
    for line in kubectl(["top", "pods", *scope, "--containers", "--no-headers"], ctx).splitlines():
        f = line.split()
        if ns:
            namespace, (pod, cont, cpu, mem) = ns, f[:4]
        else:
            namespace, pod, cont, cpu, mem = f[:5]
        key = (namespace, pod, cont)
        if key not in spec:
            continue
        creq, mreq, clim, mlim = spec[key]
        d = pods[(namespace, pod)]
        d["cpu"] += parse_cpu(cpu)
        d["mem"] += parse_mem(mem)
        d["cpu_req"] += creq
        d["mem_req"] += mreq
        d["cpu_lim"] += clim
        d["mem_lim"] += mlim
    return pods


# ---------- main ----------
def main():
    under = "under" in os.path.basename(sys.argv[0])
    ap = argparse.ArgumentParser(
        prog=os.path.basename(sys.argv[0]),
        description="Find pods/namespaces whose usage is "
                    + ("above their requests." if under else "far below their requests."))
    ap.add_argument("--context", help="kube context (default: current)")
    ap.add_argument("-n", "--namespace", help="limit to one namespace")
    ap.add_argument("--threshold", type=float, default=1.0 if under else 0.3,
                    help="usage/request ratio to flag (default: %(default)s)")
    ap.add_argument("--sort", choices=["mem", "cpu"], default="mem")
    ap.add_argument("--limit", type=int, default=25, help="max pod rows (0 = all)")
    ap.add_argument("--under", action="store_true", help="force underprovisioned mode")
    a = ap.parse_args()
    under = under or a.under
    t = a.threshold

    pods = collect(a.context, a.namespace)
    if not pods:
        sys.exit("no running pods with metrics found (is metrics-server installed?)")

    def ratio(u, r):
        return u / r if r else (float("inf") if u > 0 else 0.0)

    rows = []
    for (ns, pod), d in pods.items():
        cr, mr = ratio(d["cpu"], d["cpu_req"]), ratio(d["mem"], d["mem_req"])
        if under:
            if cr > t or mr > t:
                rows.append((ns, pod, d, max(cr, mr) if a.sort == "mem" else cr))
        else:
            if (d["cpu_req"] and cr < t) or (d["mem_req"] and mr < t):
                waste = max(d["mem_req"] - d["mem"], 0) if a.sort == "mem" else max(d["cpu_req"] - d["cpu"], 0)
                rows.append((ns, pod, d, waste))
    rows.sort(key=lambda r: r[3], reverse=True)
    shown = rows[: a.limit] if a.limit else rows

    # pod table
    if under:
        hdr = ("NAMESPACE", "POD", "CPU use/req", "CPU%", "%LIM", "MEM use/req", "MEM%", "%LIM")
    else:
        hdr = ("NAMESPACE", "POD", "CPU use/req", "CPU%", "CPU waste", "MEM use/req", "MEM%", "MEM waste")
    table = [hdr]
    for ns, pod, d, _ in shown:
        cpu = f"{fmt_cpu(d['cpu'])}/{fmt_cpu(d['cpu_req'])}"
        mem = f"{fmt_mem(d['mem'])}/{fmt_mem(d['mem_req'])}"
        if under:
            table.append((ns, pod, cpu, pct(d["cpu"], d["cpu_req"]),
                          pct(d["cpu"], d["cpu_lim"]).replace("no-req", "-"),
                          mem, pct(d["mem"], d["mem_req"]),
                          pct(d["mem"], d["mem_lim"]).replace("no-req", "-")))
        else:
            table.append((ns, pod, cpu, pct(d["cpu"], d["cpu_req"]),
                          fmt_cpu(max(d["cpu_req"] - d["cpu"], 0)),
                          mem, pct(d["mem"], d["mem_req"]),
                          fmt_mem(max(d["mem_req"] - d["mem"], 0))))

    kind = "UNDER" if under else "OVER"
    print(f"{kind}PROVISIONED PODS (threshold {t:g}x request) "
          f"- {len(rows)} found{f', showing {len(shown)}' if len(shown) < len(rows) else ''}\n")
    if len(table) > 1:
        print_table(table)
    else:
        print("  none")

    # namespace summary (all pods, not only flagged)
    agg = defaultdict(lambda: defaultdict(float))
    for (ns, _), d in pods.items():
        for k, v in d.items():
            agg[ns][k] += v
    ns_rows = []
    for ns, d in agg.items():
        cr, mr = ratio(d["cpu"], d["cpu_req"]), ratio(d["mem"], d["mem_req"])
        flagged = (cr > t or mr > t) if under else ((d["cpu_req"] and cr < t) or (d["mem_req"] and mr < t))
        if flagged:
            key = (max(cr, mr) if under else max(d["mem_req"] - d["mem"], 0))
            ns_rows.append((key, ns, d))
    ns_rows.sort(reverse=True, key=lambda r: r[0])
    print(f"\n{kind}PROVISIONED NAMESPACES (totals)\n")
    if ns_rows:
        nt = [("NAMESPACE", "CPU use/req", "CPU%", "MEM use/req", "MEM%")]
        for _, ns, d in ns_rows:
            nt.append((ns, f"{fmt_cpu(d['cpu'])}/{fmt_cpu(d['cpu_req'])}", pct(d["cpu"], d["cpu_req"]),
                       f"{fmt_mem(d['mem'])}/{fmt_mem(d['mem_req'])}", pct(d["mem"], d["mem_req"])))
        print_table(nt)
    else:
        print("  none")


def print_table(rows):
    widths = [max(len(str(r[i])) for r in rows) for i in range(len(rows[0]))]
    for r in rows:
        print("  ".join(str(c).ljust(w) for c, w in zip(r, widths)).rstrip())


if __name__ == "__main__":
    main()
