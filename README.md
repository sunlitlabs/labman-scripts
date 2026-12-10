# LabMan scripts

The scripts [LabMan](https://github.com/sunlitlabs/labman) runs on your machines. LabMan pulls this repository
automatically, lists what is in `scripts/`, and runs a script over SSH on the machines you pick, with a
confirmation first and a full audit trail (who ran what, with which values, on which machines, and what it printed).

You can use this repository as it is, or fork it and point LabMan at your fork (Admin > Scripts). Anyone who can
push to the branch LabMan follows can run code on your machines through LabMan, so keep the repository private or
protect the branch.

## Layout

```
scripts/
  <key>/
    script.yml   what the script is, and the values it takes
    run.sh       the script itself
tools/check.sh   syntax check (and shellcheck, if installed) for every script
```

`<key>` is the script's identity: lowercase letters, digits and `-`. Renaming the folder is a new script as far as
LabMan's history is concerned.

## script.yml

```yaml
name: Update a Laravel app          # shown in LabMan (required)
description: One or two sentences.  # shown in LabMan (required)
category: Apps                      # groups the list
shell: bash                         # bash (default) or sh: the interpreter that runs run.sh
sudo: false                         # true: run as root through "sudo -n"
run_as: APP_USER                    # name of a parameter holding a user to run as ("sudo -n -u <user>")
changes: true                       # false: a read-only script (LabMan asks for less ceremony)
dry_run: true                       # true: run.sh honours LABMAN_DRY_RUN=1 and LabMan offers a dry run
timeout: 900                        # seconds before LabMan gives up on one machine (default 900, at most 7200)
params:
  APP_PATH:                         # becomes the environment variable APP_PATH
    label: App directory
    type: string                    # string | int | bool | choice
    required: true
    default: /var/www/example-app
    pattern: '^/[A-Za-z0-9_./-]+$'  # strings: a regular expression the value must match
    help: Shown under the field.
  RETRIES:
    label: Retries
    type: int
    min: 0
    max: 10
  MODE:
    label: Mode
    type: choice
    choices: [fast, careful]
```

Parameter names are upper-case (`A-Z`, `0-9`, `_`) and cannot be `PATH`, `HOME`, `SHELL`, `IFS`, `USER`, start with
`LABMAN_` or start with `LD_`. LabMan validates every value against the manifest before anything runs, and passes
it as a quoted environment variable, never spliced into a command. A bool arrives as `1` or `0`. A parameter that is
left empty is not set at all, so use `${NAME:-default}` in the script.

## What a script can rely on

LabMan sends the script to the machine over SSH and runs it with `set -eu` (and `pipefail` for bash), so a failing
command stops the script and the exit code is what LabMan reports. These variables are set:

| Variable | Meaning |
| --- | --- |
| `LABMAN_RUN_ID` | The run number in LabMan's history |
| `LABMAN_HOST` | The machine's name in LabMan |
| `LABMAN_SCRIPT` | This script's key |
| `LABMAN_DRY_RUN` | `1` for a dry run, otherwise `0` (only set to `1` when the manifest has `dry_run: true`) |

Nothing is installed on the machine: the script is streamed in and removed afterwards. Standard input of the script is
empty, so a command that waits for input gets end-of-file instead of eating the script.

## Writing a script

- Do one job, say what it is doing, and print a final `RESULT:` line when there is something worth noticing.
- Support `LABMAN_DRY_RUN` for anything that changes the machine, and say `dry_run: true` in the manifest.
- Keep it idempotent: running it twice should be safe.
- No secrets in scripts or manifests. Anything a script needs to authenticate with belongs on the machine.
- Run `sh tools/check.sh` before you push.

User accounts and SSH keys are not scripts: LabMan manages them itself (Admin > Machine users).

## Scripts in this repository

These replace the Ansible playbooks that used to run through Semaphore. Which machines a script runs on is chosen in
LabMan's run form (single servers or whole groups), so no script needs a host limit of its own, and a dry run is
the old "read" mode.

| Script | What it does | Was |
| --- | --- | --- |
| `baseline` | Safe updates and the standard tools, unattended upgrades, SSH hardening (key-only, no root login), fail2ban with a recidive jail, needrestart, AppArmor enforcement, the Prometheus node exporter, sysctl hardening. Dry run = audit. Optional reboot when an update needs it | `bootstrap/baseline.yml` (read, write, write_reboot) |
| `os-upgrade` | Ubuntu LTS to the next LTS, or Proxmox VE to the next major version. Dry run = audit (version, disk space, held packages, offered upgrade, running guests). A real run needs the word UPGRADE typed in | `maintenance/os_upgrade.yml` |
| `docker-engine` | Docker Engine and the compose plugin from Docker's repository, the tools Coolify needs, log rotation and live-restore | the `docker_engine` role of `bootstrap/coolify_node.yml` |
| `proxmox-golden-image` | Builds the cloud-init VM template from the official Ubuntu cloud image on a Proxmox node: checksum-verified, guest agent installed, one account with your SSH key and passwordless sudo. Once per node | `scripts/proxmox/make-golden-image.sh` in jamlab-scripts |
| `proxmox-clone-vm` | Clones the template into a new VM with its name, VLAN, address, DNS and size set, and starts it | `scripts/proxmox/clone-vm.sh` in jamlab-scripts |

Two playbooks became LabMan features instead of scripts:

- **User management** (`users/manage_users.yml`) is **Admin > Machine users**: define an account, its SSH keys and sudo
  once, say which machines or groups it lives on, preview, then apply.
- **The SSH check** (`ssh/check.yml`) is the **Check SSH access** button on **Admin > Scripts**.

**Bringing up a new VM** is a chain of reviewed steps: `proxmox-golden-image` (once per node, with LabMan's public key), `proxmox-clone-vm`, add the server in LabMan with the golden image's account as its run user, apply the machine users, run `baseline` with the reboot option, then `docker-engine` for a Coolify node and add it in Coolify. The two Proxmox scripts run on the Proxmox node itself, so add your nodes to LabMan like any other server.
