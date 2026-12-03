function actions() {
  python3 $MYDIR/python/actions.py "$@"
}

function filter() {
  python3 $MYDIR/python/filter.py "$@"
}

function jira() {
  python3 $MYDIR/python/j.py "$@"
}

function nsr() {
  python3 $MYDIR/python/nsr.py "$@"
}

function table() {
    python3 $MYDIR/python/prettytable.py
}

function silence() {
  python3 $MYDIR/python/silence.py "$@"
}

function poweroff-host() {
    python3 $MYDIR/python/reboot-bmc.py poweroff "$@"
}

function reboot-host() {
  python3 $MYDIR/python/reboot-bmc.py reboot "$@"
}

function boot-host() {
  python3 $MYDIR/python/reboot-bmc.py boot "$@"
}

function pxe-boot() {
    python3 $MYDIR/python/reboot-bmc.py pxe "$@"
}

function set-pxe() {
    python3 $MYDIR/python/reboot-bmc.py setpxe "$@"
}

function bios-boot() {
    python3 $MYDIR/python/reboot-bmc.py bios "$@"
}

function set-bios() {
    python3 $MYDIR/python/reboot-bmc.py setbios "$@"
}

function redfish() {
    python3 $MYDIR/python/redfish.py "$@"
}

function run-commands() {
  python3 $MYDIR/python/run-commands.py "$@"
}

function ysort() {
  python3 $MYDIR/python/ysort.py "$@"
}

function summary() {
    python3 $MYDIR/python/summary-networks.py "$@"
}

function inverse() {
    python3 $MYDIR/python/summary-networks.py "$@"
}

function ome() {
    python3 $MYDIR/python/ome.py "$@"
}

function cinets() {
    python3 $MYDIR/python/cine-timestamp.py "$@"
}

function prom-validate() {
    python3 $MYDIR/python/prom-validate.py "$@"
}

function flux-unmanaged() {
    python3 $MYDIR/python/flux-managed.py "$@"
}

function host() {
    python3 $MYDIR/python/host.py "$@"
}

function kube-overprovisioned() {
    python3 $MYDIR/python/kube-overprovisioned.py "$@"
}
