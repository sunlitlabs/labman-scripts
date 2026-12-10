#!/bin/bash
# Clone the golden image into a new VM. Run on the Proxmox node that holds the template.
# LABMAN_DRY_RUN=1 checks everything and creates nothing.

dry="${LABMAN_DRY_RUN:-0}"
NAME="${VM_NAME:?VM_NAME is required}"
VLAN="${VLAN:?VLAN is required}"
IP="${IP:-dhcp}"
GW="${GATEWAY:-}"
DNS="${DNS:-}"
SEARCH="${SEARCH_DOMAIN:-}"
TEMPLATE_NAME="${TEMPLATE_NAME:-ubuntu-golden}"
VMID="${VMID:-}"
BRIDGE="${BRIDGE:-vmbr0}"
CORES="${CORES:-}"
MEMORY="${MEMORY:-}"
DISK_ADD="${DISK_ADD:-}"
START="${START:-1}"
PVE_NODES=/etc/pve/nodes
NODE="$(hostname)"

die() { echo "ERROR: $*" >&2; exit 1; }
command -v qm >/dev/null || die "qm not found: this machine is not a Proxmox node"

if [ "$IP" != "dhcp" ]; then
  [ -n "$GW" ] || die "a gateway is required with a static address"
fi

TEMPLATE=""
for conf in "${PVE_NODES}/${NODE}"/qemu-server/*.conf; do
  [ -e "$conf" ] || continue
  if grep -qx "name: ${TEMPLATE_NAME}" "$conf" && grep -qx 'template: 1' "$conf"; then
    TEMPLATE="$(basename "$conf" .conf)"; break
  fi
done
[ -n "$TEMPLATE" ] || die "no template named '${TEMPLATE_NAME}' on ${NODE}. Build it first with the 'Build the Proxmox golden image' script."

[ -n "$VMID" ] || VMID="$(pvesh get /cluster/nextid)"
if compgen -G "${PVE_NODES}/*/qemu-server/${VMID}.conf" >/dev/null; then
  die "VM ID ${VMID} already exists"
fi
if grep -l -x "name: ${NAME}" "${PVE_NODES}"/*/qemu-server/*.conf >/dev/null 2>&1; then
  die "a VM named ${NAME} already exists in the cluster"
fi

echo "template: ${TEMPLATE} (${TEMPLATE_NAME}) on ${NODE}"
echo "new VM: ${VMID} '${NAME}', VLAN ${VLAN}, ${IP}${GW:+ via ${GW}}, bridge ${BRIDGE}"

if [ "$dry" = "1" ]; then
  echo
  echo "RESULT: dry run, nothing was created"
  exit 0
fi

echo ">> Cloning template ${TEMPLATE} to VM ${VMID} (${NAME})"
qm clone "$TEMPLATE" "$VMID" --name "$NAME" --full 1

NET="virtio,bridge=${BRIDGE}"
[ "$VLAN" = "0" ] || NET="${NET},tag=${VLAN}"
qm set "$VMID" --net0 "$NET" --onboot 1 --protection 0

if [ "$IP" = "dhcp" ]; then
  qm set "$VMID" --ipconfig0 ip=dhcp
else
  qm set "$VMID" --ipconfig0 "ip=${IP},gw=${GW}"
fi
[ -z "$DNS" ] || qm set "$VMID" --nameserver "$DNS"
[ -z "$SEARCH" ] || qm set "$VMID" --searchdomain "$SEARCH"
[ -z "$CORES" ] || qm set "$VMID" --cores "$CORES"
[ -z "$MEMORY" ] || qm set "$VMID" --memory "$MEMORY"
[ -z "$DISK_ADD" ] || qm resize "$VMID" scsi0 "+${DISK_ADD}"
[ "$START" != "1" ] || qm start "$VMID"

ADDR="${IP%%/*}"
echo
echo "RESULT: VM ${VMID} (${NAME}) created$([ "$START" = "1" ] && echo " and started")."
echo "Next: give it a minute to configure itself, add it in LabMan (${NAME}$([ "$ADDR" != dhcp ] && echo ", ${ADDR}")), set the run user to the golden image's account, and press Check SSH access."
