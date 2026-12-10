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

| Script | What it does |
| --- | --- |
| `hello` | Connection test: who and where, and whether sudo works |
| `system-info` | OS, kernel, CPU, memory, disks, addresses |
| `disk-report` | Filesystem and inode usage and the biggest directories |
| `check-updates` | Lists available operating system updates |
| `os-update` | Installs operating system updates (apt, dnf, yum, apk, zypper) and reports whether a reboot is needed |
| `reboot` | Reboots after a delay, by default only when one is pending |
| `laravel-update` | Pulls, installs, builds, migrates, caches and restarts the workers of a Laravel app |
| `docker-compose-update` | Pulls newer images and recreates the changed containers of a Compose project |
| `docker-prune` | Frees Docker disk space (never touches volumes) |
| `service-restart` | Restarts a systemd unit and shows its status |
| `service-status` | Status of a unit, or the failed units |
| `journal-errors` | Recent error-level lines from the journal |
