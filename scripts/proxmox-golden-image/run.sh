#!/bin/bash
# Build a cloud-init VM template from the official Ubuntu cloud image. Run on the Proxmox node that will host the VMs.
# LABMAN_DRY_RUN=1 reports the choices (storage, VM ID, key) and changes nothing.

dry="${LABMAN_DRY_RUN:-0}"
NAME="${TEMPLATE_NAME:-ubuntu-golden}"
RELEASE="${RELEASE:-noble}"
BRIDGE="${BRIDGE:-vmbr0}"
CORES="${CORES:-2}"
MEMORY="${MEMORY:-2048}"
DISK_SIZE="${DISK_SIZE:-20G}"
CI_USER="${CI_USER:-labman}"
STORAGE="${STORAGE:-}"
PUBKEY="${SSH_PUBLIC_KEY:?SSH_PUBLIC_KEY is required}"
PVE_NODES=/etc/pve/nodes
NODE="$(hostname)"

die() { echo "ERROR: $*" >&2; exit 1; }
info() { echo ">> $*"; }
vmid_taken() { compgen -G "${PVE_NODES}/*/qemu-server/$1.conf" >/dev/null; }

for c in qm pvesm curl; do command -v "$c" >/dev/null || die "$c not found: this machine is not a Proxmox node"; done

# Already built on this node? Then there is nothing to do.
for conf in "${PVE_NODES}/${NODE}"/qemu-server/*.conf; do
  [ -e "$conf" ] || continue
  if grep -qx "name: ${NAME}" "$conf" && grep -qx 'template: 1' "$conf"; then
    echo "RESULT: golden image '${NAME}' already exists on ${NODE} (VM $(basename "$conf" .conf)). Nothing to do."
    exit 0
  fi
done

VMID=9000
while vmid_taken "$VMID"; do
  VMID=$((VMID + 1))
  [ "$VMID" -lt 9100 ] || die "no free VM ID between 9000 and 9099"
done

if [ -z "$STORAGE" ]; then
  mapfile -t CANDIDATES < <(pvesm status --content images 2>/dev/null | awk 'NR>1 && $3=="active" {print $1}')
  [ "${#CANDIDATES[@]}" -gt 0 ] || die "no active storage can hold VM disks; fill in the storage field"
  STORAGE="${CANDIDATES[0]}"
  for c in "${CANDIDATES[@]}"; do [ "$c" = "local-lvm" ] && STORAGE="$c"; done
else
  pvesm status | awk -v s="$STORAGE" 'NR>1 && $1==s {found=1} END {exit !found}' || die "storage '$STORAGE' not found (pvesm status)"
fi

IMAGE_FILE="${RELEASE}-server-cloudimg-amd64.img"
IMAGE_URL="https://cloud-images.ubuntu.com/${RELEASE}/current/${IMAGE_FILE}"
SUMS_URL="https://cloud-images.ubuntu.com/${RELEASE}/current/SHA256SUMS"

WORKDIR="$(mktemp -d /var/tmp/golden-image.XXXXXX)"
trap 'rm -rf "$WORKDIR"' EXIT
printf '%s\n' "$PUBKEY" > "$WORKDIR/keys.pub"
ssh-keygen -l -f "$WORKDIR/keys.pub" >/dev/null 2>&1 || die "the public key is not valid"
echo "This key will be able to log in as '${CI_USER}':"
ssh-keygen -l -f "$WORKDIR/keys.pub" | sed 's/^/    /'

if [ "$dry" = "1" ]; then
  echo
  echo "DRY RUN: nothing is changed."
  echo "would build '${NAME}' as VM ${VMID} on ${NODE}, storage ${STORAGE}, bridge ${BRIDGE}, ${CORES} cores, ${MEMORY} MB, ${DISK_SIZE}"
  echo "would download ${IMAGE_URL}"
  command -v virt-customize >/dev/null || echo "would install libguestfs-tools"
  exit 0
fi

if ! command -v virt-customize >/dev/null; then
  info "Installing libguestfs-tools (provides virt-customize)"
  # apt-get update can fail on Proxmox without a subscription (enterprise repo): not fatal here.
  DEBIAN_FRONTEND=noninteractive apt-get update -qq || true
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq libguestfs-tools || die "could not install libguestfs-tools"
fi
export LIBGUESTFS_BACKEND=direct
cd "$WORKDIR" || exit 1

info "Downloading ${IMAGE_URL}"
curl -fsSL -o "$IMAGE_FILE" "$IMAGE_URL"
curl -fsSL -o SHA256SUMS "$SUMS_URL"
grep " \*\?${IMAGE_FILE}\$" SHA256SUMS | sha256sum -c - || die "checksum of ${IMAGE_FILE} did not match"

info "Installing qemu-guest-agent into the image"
virt-customize -a "$IMAGE_FILE" --install qemu-guest-agent --run-command 'systemctl enable qemu-guest-agent'
qemu-img resize "$IMAGE_FILE" "$DISK_SIZE"

info "Creating VM ${VMID} (${NAME}) on storage ${STORAGE}"
qm create "$VMID" --name "$NAME" --ostype l26 \
  --cores "$CORES" --memory "$MEMORY" --cpu x86-64-v2-AES \
  --net0 "virtio,bridge=${BRIDGE}" --scsihw virtio-scsi-pci \
  --agent enabled=1 --serial0 socket --vga serial0

# "qm disk import" is the current name; older Proxmox versions call it "qm importdisk".
qm disk import "$VMID" "$IMAGE_FILE" "$STORAGE" >/dev/null 2>&1 || qm importdisk "$VMID" "$IMAGE_FILE" "$STORAGE" >/dev/null
DISK_REF="$(qm config "$VMID" | awk -F': ' '/^unused0:/ {print $2}')"
[ -n "$DISK_REF" ] || die "disk import did not produce unused0; check: qm config ${VMID}"
qm set "$VMID" --scsi0 "$DISK_REF" --boot order=scsi0

qm set "$VMID" --ide2 "${STORAGE}:cloudinit"
qm set "$VMID" --ciuser "$CI_USER" --sshkeys "$WORKDIR/keys.pub" --ipconfig0 ip=dhcp
qm template "$VMID"

echo
echo "RESULT: golden image ready: VM ${VMID} (${NAME}) on ${NODE}. Make VMs from it with the 'Create a VM from the golden image' script,"
echo "and set '${CI_USER}' as their run user in LabMan."
