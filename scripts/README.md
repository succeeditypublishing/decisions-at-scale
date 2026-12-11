# Decisions at Scale - companion scripts

> **Test before use.** These scripts are educational samples, not production-ready software. Do not run them directly in production. Review every line and test the scripts on a disposable AlmaLinux, Rocky, RHEL or CentOS Stream VM with a snapshot and console access first. Run --dry-run before a real test, then verify the actual effects and recovery procedure. bash -n, ShellCheck and dry runs do not establish real-host safety. Production use requires environment-specific adaptation, successful lab validation and your organization's change approval. The scripts have not been executed on a matching RHEL-family host in this review.

Sixteen shell scripts plus the nftables ruleset, matching Appendix C of the printed book. Every shell script supports `--dry-run`, and every one refuses to run rather than guess a value you did not give it.

**New here? Start with [STEP-BY-STEP.md](STEP-BY-STEP.md).** It walks through every script: where to run it, the exact commands, what success looks like, and how to undo it.

**Supported platform:** AlmaLinux 8/9/10, Rocky 8/9/10, RHEL 8/9/10, CentOS Stream 9/10. Release 8 is in maintenance support, so treat it as a target for existing estates rather than new builds. `bootstrap-server.sh` refuses on any platform outside that family with a clear message instead of running a second, untested path.

Two packaging differences are handled in the scripts rather than assumed away: dnf4 releases ship `dnf-automatic` with `dnf-automatic.timer`, while dnf5 releases ship `dnf5-plugin-automatic` with `dnf5-automatic.timer`. `bootstrap-server.sh` installs whichever the release offers and enables whichever timer exists.

Every script checks its dependencies before it starts and exits `3` with the install command if one is missing, so nothing fails halfway through a change. Exit codes and per-distribution package names are in [STEP-BY-STEP.md](STEP-BY-STEP.md).

## The scripts

| # | Script | What it does | Changes on the host | Needs | Risk |
|---|---|---|---|---|---|
| 01 | `harden-system.sh` | Writes the Chapter 7 kernel baseline to `/etc/sysctl.d/99-hardening.conf`, applies it, then verifies each parameter and names the ones that did not take. Backs up any existing file with a timestamp. | One sysctl file, plus `/etc/sysctl.d/99-modules-disabled.conf` only with `--allow-module-lockdown` | bash, sysctl | **High** - module lockdown is a one-way door until reboot |
| 02 | `nftables-baseline.conf` | The Chapter 9 trust model as a ruleset: default drop, loopback, established traffic, ICMP at 5/s, SSH, logged drops, empty forward chain. | `/etc/nftables.conf` when you install it | nft | **High** - `flush ruleset` drops your SSH session |
| 03 | `audit-permissions.sh` | Finds world-writable files and directories under `/etc`, `/var`, `/home` (or paths you pass). Exits 1 if it finds any. | Nothing - read-only | bash, find | None |
| 04 | `wireguard-keygen.sh` | Sets `umask 077`, generates a keypair, writes `600` files to `/etc/wireguard`, optionally with a peer name. | Two key files | bash, `wg` | Low - overwrites a same-named key |
| 05 | `verify-backups.sh` | Lists PBS snapshots, takes the newest, and restores `index.json.blob` to `/dev/null` to prove snapshot, key and datastore all work. Exits 2/3/4 for configuration, list and integrity failures. | Nothing - reads from PBS | `proxmox-backup-client`, `PBS_REPOSITORY` | None |
| 06 | `airgap-backup.sh` | Runs one backup window (primary 01:00-03:30, `--secondary` 04:00-06:30): waits for the target, backs up `root.pxar`, verifies the snapshot before the window closes. | A new snapshot on PBS | `proxmox-backup-client`, `PBS_PRIMARY` or `PBS_SECONDARY`, keyfile | Medium - writes a backup |
| 07 | `bootstrap-server.sh` | Creates your admin account from a pasted public key *before* hardening SSH around it, then installs default-deny nftables, `dnf-automatic` and AIDE. Validates `sshd_config` on a copy before installing. Writes the ruleset to `/etc/nftables.conf`. | User, SSH config, firewall, timers | root on AlmaLinux/RHEL 9, console access | **High** - rewrites SSH and firewall |
| 08 | `update-motd.sh` | Writes one line to `/etc/motd`: hostname, CPU, memory, uptime, users. Fallbacks for containers and rescue shells. | `/etc/motd` | bash | None |
| 09 | `backup-window-open.sh` | Brings the backup NIC up, waits 5 s, verifies it reports UP. Exits 1 if it does not. | Interface state | `ip`, `BACKUP_INTERFACE` | Medium - puts an air-gapped host on the network |
| 10 | `backup-window-close.sh` | The complement: interface down, verified DOWN. Runs regardless of whether the backup succeeded. | Interface state | `ip`, `BACKUP_INTERFACE` | Low - a failure leaves the gap open |
| 11 | `migration-preflight.sh` | Five cutover checks - NTP, recent backup, DNS, new-subnet reachability, SSH listening - exiting 1 so a gate can depend on it. | Nothing - read-only | `PREFLIGHT_BACKUP`, `PREFLIGHT_DNS_NAME`, `PREFLIGHT_GATEWAY` | None |
| 12 | `observability-baseline.sh` | Five checks - time daemon, NTP sync, metrics agent, auditd, log shipper - using the RHEL-family unit names. Exits 1 on failure. | Nothing - read-only | systemd, chrony | None |
| 13 | `ai-prompt-injection-probe.sh` | Sends probes carrying hidden instructions and a canary to an OpenAI-shaped endpoint; flags any response that echoes the canary. Exit 0 resisted, 1 followed, 2 setup. | Nothing - sends requests | bash, curl, jq, `AI_ENDPOINT`, `AI_MODEL` | Low - the endpoint sees your probes |
| 14 | `ai-context-redactor.sh` | Scans files for private keys, cloud keys, tokens and credential shapes. Scan mode reports without printing the secret; `--redact` writes sanitised copies that keep document structure. | An output directory with `--redact` | bash, coreutils | None - local only |
| 15 | `agent-tool-policy-check.sh` | Reads an agent tool manifest and fails on unrestricted shell, filesystem at `/`, open egress, unapproved destructive scopes, secrets in the environment, missing audit logging, absent limits. | Nothing - reads JSON | bash, jq | None |
| 16 | `image-scan.sh` | Pulls a container image apart with Trivy and lists the packages inside it that carry a known vulnerability, separating fixable from unfixable. Exit 0 no fixable HIGH/CRITICAL, 1 fixable findings, 3 trivy missing. | Nothing - pulls an image | bash, trivy | None - needs network to pull |
| 17 | `verify-on-alma.sh` | The disposable-VM test harness: runs every runbook script in dry-run mode and writes `verify-report.txt`. It is the harness, alongside fifteen runbook shell scripts. | `verify-report.txt` in the current directory | bash, the dependencies of the scripts it tests | None - dry-run only |

## What changed in this revision

| Script | Change |
|---|---|
| `harden-system.sh` | `kernel.modules_disabled=1` moved out of the base sysctl file and behind `--allow-module-lockdown`, applied last with an explicit warning. Dry-run no longer reports bogus verification failures. |
| `audit-permissions.sh` | `--help` added; unknown options are now rejected instead of being treated as scan paths. |
| `airgap-backup.sh` | No default backup-server addresses. `PBS_PRIMARY` / `PBS_SECONDARY` are required at run time, and dry-run now works without them. |
| `backup-window-open.sh`, `backup-window-close.sh` | `BACKUP_INTERFACE` is required; the `ens192` default is gone. Dry-run works without it. |
| `migration-preflight.sh` | `PREFLIGHT_BACKUP`, `PREFLIGHT_DNS_NAME` and `PREFLIGHT_GATEWAY` are required at run time; dry-run lists the five checks without them. Example hostnames removed. |
| `bootstrap-server.sh` | The ruleset is written via `mktemp` and installed to `/etc/nftables.conf` (was a fixed `/tmp` file and `/etc/sysconfig/nftables.conf`). The forward chain now accepts established/related traffic to match `nftables-baseline.conf`. |
| `verify-backups.sh` | `PBS_REPOSITORY` is now required: the example default is gone, and the script exits 2 with a clear message when no repository is set. |
| `observability-baseline.sh` | The time-daemon check uses `chronyd`, the RHEL-family unit, matching the excerpt printed in Appendix C. |

## Running them

1. Read the header block - it lists the governance decisions the script implements.
2. `bash -n script.sh`, or `nft -c -f nftables-baseline.conf` for the ruleset.
3. Run with `--dry-run` first.
4. Snapshot the host, or stand at its console, for anything touching SSH, the firewall, or a network interface.
5. Verify by hand afterwards, then schedule it if it is a control rather than a one-off.

## Firewall equivalents

Chapter 9 teaches one firewall policy and three ways to express it. See
[FIREWALL-EQUIVALENTS.md](FIREWALL-EQUIVALENTS.md) for the same rules in
nftables, iptables and firewalld, the differences between them, and the rule
that matters most: run one owner, because firewalld and a hand-written nftables
file overwrite each other on reload.

## Test status

`bash -n` passes on all sixteen shell scripts, and `shellcheck` reports nothing at any severity. Dry-run smoke tests pass on Debian 12 for the read-only and dry-run paths. The mutating paths are written for the RHEL family 8/9/10 and have **not** been executed against those targets in this revision - run TESTING.md on a disposable VM before you trust them on a real host.

## Prerequisites

`bootstrap-server.sh` and the AI scripts expect tools that are not part of a base install (`jq`, `curl`, `wireguard-tools`, `proxmox-backup-client`). Each script checks for its own prerequisite and names what is missing.
