#!/bin/bash
# A Debian 13 VM booted with vsyscall=emulate, with Docker, for the etch64 container, on a host
# whose kernel leaves the vsyscall page out (vsyscall=none: Debian's default since 2023 or so;
# grep -o 'vsyscall=[a-z]*' /proc/cmdline). If yours is booted with vsyscall=emulate already, skip
# this and run run.sh with X64_DOCKER=docker.
# Needs qemu-system-x86_64, KVM (/dev/kvm), xorriso, curl. Everything goes in $VMDIR (~/vm64): the
# cloud image, a 80G overlay disk (sparse), an ssh key, the cloud-init seed. ssh listens on
# 127.0.0.1:2264 only. Usage: vm.sh start | stop | ssh <command>
set -eu
VMDIR=${VMDIR:-$HOME/vm64}
IMG=debian-13-genericcloud-amd64.qcow2
URL=https://cloud.debian.org/images/cloud/trixie/latest
SSH="ssh -q -i $VMDIR/id_vm -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ServerAliveInterval=30 -p 2264 builder@127.0.0.1"

start() {
  mkdir -p $VMDIR && cd $VMDIR
  [ -f id_vm ] || ssh-keygen -q -t ed25519 -N "" -f id_vm
  if [ ! -f $IMG ]; then
    curl -sfLO $URL/$IMG
    curl -sfL $URL/SHA512SUMS | grep " $IMG\$" | sha512sum -c
  fi
  if [ ! -f disk.qcow2 ]; then
    mkdir -p seed
    printf 'instance-id: vm64-1\nlocal-hostname: vm64\n' > seed/meta-data
    cat > seed/user-data <<EOT
#cloud-config
users:
  - name: builder
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    ssh_authorized_keys: ["$(cat id_vm.pub)"]
package_update: true
packages: [docker.io]
write_files:
  - path: /etc/default/grub.d/99-vsyscall.cfg
    content: |
      GRUB_CMDLINE_LINUX_DEFAULT="\$GRUB_CMDLINE_LINUX_DEFAULT vsyscall=emulate"
runcmd:
  - [update-grub]
  - [usermod, -aG, docker, builder]
power_state:
  mode: reboot
  condition: true
EOT
    xorriso -as mkisofs -quiet -o seed.iso -V cidata -J -r seed
    qemu-img create -q -f qcow2 -F qcow2 -b $IMG disk.qcow2 80G
  fi
  qemu-system-x86_64 -enable-kvm -cpu host -smp ${VMCPUS:-8} -m ${VMMEM:-12G} -display none -daemonize \
    -pidfile vm.pid -serial file:serial.log \
    -drive file=disk.qcow2,if=virtio -drive file=seed.iso,media=cdrom \
    -nic user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:2264-:22
  # the first boot installs Docker and reboots with vsyscall=emulate
  for i in `seq 1 60`; do $SSH -o ConnectTimeout=5 'grep -q vsyscall=emulate /proc/cmdline && docker info' >/dev/null 2>&1 && break; sleep 10; done
  $SSH 'grep -o vsyscall=emulate /proc/cmdline && docker --version'
}

stop() { $SSH 'sudo poweroff' || true; }

case $1 in
  start) start ;;
  stop) stop ;;
  # ssh hands the remote shell one string: quote each argument so it arrives as it left
  ssh) shift; exec $SSH "$(printf '%q ' "$@")" ;;
esac
