#!/system/bin/sh
# No-op hook for busybox udhcpc: let Android netd keep IP/policy-routing untouched,
# only log DHCP lease renewal events.
exit 0
