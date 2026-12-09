# Step by step, script by script

> **Lab-first runbook.** These scripts are educational samples, not production-ready software. Do not run them directly in production. Review every line and test the scripts on a disposable AlmaLinux, Rocky, RHEL or CentOS Stream VM with a snapshot and console access first. Run --dry-run before a real test, then verify the actual effects and recovery procedure. bash -n, ShellCheck and dry runs do not establish real-host safety. Production use requires environment-specific adaptation, successful lab validation and your organization's change approval. The scripts have not been executed on a matching RHEL-family host in this review.

Sixteen walkthroughs. Each one starts from a terminal and ends with proof that it worked, plus how to undo it.

Read the first section once - it applies to all of them - then jump to the script you need.

---

## Before any script: five habits

1. **Know which host you are on.** Run `hostname` and `whoami`. Most mistakes here are made on the wrong machine.
2. **Read the header block.** The first 20 lines of every script list the decisions it implements and the options it takes.
3. **Check the syntax.** `bash -n script.sh` prints nothing if the file is sound. For the nftables file, `nft -c -f nftables-baseline.conf`.
4. **Dry-run.** Add `--dry-run`. Nothing is written; you get a preview of the decisions.
5. **Have a way back.** On a VM, take a snapshot. On bare metal, open a second SSH session and keep it open, or stand at the console.

---

## 0. Getting a script from GitHub (three ways, pick one)

All three end with the same thing: a file on your server that you can run.

**Way 1 - the browser, for one file.**

1. Open `github.com/succeeditypublishing/decisions-at-scale`.
2. Click the `scripts` folder.
3. Click the script you need, for example `harden-system.sh`.
4. Click the **Raw** button at the top right of the file.
5. Select all, copy.
6. On your server: `nano harden-system.sh`, paste, then `Ctrl-O`, `Enter`, `Ctrl-X`.
7. `chmod +x harden-system.sh`.

**Way 2 - wget or curl, for one file (faster, no copy-paste errors).**

1. On GitHub, click **Raw** and copy the URL from the address bar. It looks like
   `https://raw.githubusercontent.com/succeeditypublishing/decisions-at-scale/main/scripts/harden-system.sh`.
2. On the server: `wget -O harden-system.sh <paste the URL>` - or `curl -fsSLO <paste the URL>`.
3. `chmod +x harden-system.sh`.

**Way 3 - git clone, for all sixteen at once.**

1. `sudo dnf install -y git` (AlmaLinux, Rocky, RHEL).
2. `git clone https://github.com/succeeditypublishing/decisions-at-scale.git`
3. `cd decisions-at-scale/scripts`
4. You now have all sixteen, and `git pull` updates them later.

**Where to put them.** `/usr/local/sbin/` if you want them in `$PATH` and runnable from anywhere; `/root/` or your home directory if you only run them once from that shell. Either is fine - just run them from a directory you trust, not from `/tmp`, because anyone can write to `/tmp`.

---

## Supported platform, and what every script needs

The supported platform is the **RHEL family: AlmaLinux 9/10, Rocky 9/10, RHEL 9/10, CentOS Stream 9/10**. That is what the book targets and what these scripts are built for.

Other distributions are not supported and not tested. Four of the tools are plain text filters and will run anywhere (the redactor, the prompt probe, the policy check, the permission audit), but everything that touches the host assumes `dnf`, SELinux and the RHEL layout. Keeping one code path is what makes the scripts short enough to read and possible to test properly.

Every script checks its dependencies **before it does anything**, and exits `3` with the exact install line if one is missing. Nothing fails halfway through a change.

| Script | Install line on AlmaLinux / Rocky / RHEL |
|---|---|
| `harden-system.sh` | `dnf install -y procps-ng` |
| `nftables-baseline.conf` | `dnf install -y nftables` |
| `audit-permissions.sh` | nothing - `find` is in coreutils |
| `wireguard-keygen.sh` | `dnf install -y wireguard-tools` |
| `verify-backups.sh` | `proxmox-backup-client` from the Proxmox repo |
| `airgap-backup.sh` | `proxmox-backup-client`, `iputils` |
| `bootstrap-server.sh` | nothing extra - it installs what it needs |
| `update-motd.sh` | `dnf install -y util-linux systemd` |
| `backup-window-open.sh` / `-close.sh` | `dnf install -y iproute` |
| `migration-preflight.sh` | `dnf install -y chrony iputils iproute` |
| `observability-baseline.sh` | `dnf install -y chrony systemd` |
| `ai-prompt-injection-probe.sh` | `dnf install -y curl jq` |
| `ai-context-redactor.sh` | nothing - bash and coreutils |
| `agent-tool-policy-check.sh` | `dnf install -y jq` |

### Exit codes

| Code | Meaning |
|---|---|
| `0` | Worked, or dry-run clean |
| `1` | Findings - audit found world-writable files, redactor found secrets, policy check found violations |
| `2` | Bad usage - unknown option, missing argument, path or manifest not found |
| `3` | Missing dependency, or distribution outside the supported family |
| `10` | `bootstrap-server.sh`: sshd config test failed, nothing installed |
| `11` | `bootstrap-server.sh`: no username entered |
| `12` | `bootstrap-server.sh`: the pasted value was not a public key |

Two notes that save an afternoon:

- **Interface names differ between hosts.** AlmaLinux on VMware often shows `ens192`, on Proxmox `ens18`. Run `ip -br link` first and pass the name explicitly; the window scripts refuse to guess.
- **nftables versus firewalld.** On RHEL family, if `firewalld` is running it owns the ruleset. Either disable it and use nftables, or convert the ruleset into firewalld zones. Do not run both.

---

## 1. `harden-system.sh` - the kernel baseline

**Use it when** you have built a Linux host and want the Chapter 7 baseline applied and verified. **Do not use it** on a host that loads drivers or kernel modules after boot, unless you are ready to reboot.

1. Log in to the target host as root, or prefix every command with `sudo`.
2. Copy the script over: `scp harden-system.sh root@host:/root/`.
3. Check the syntax: `bash -n harden-system.sh`. No output means good.
4. Dry-run it: `sudo bash harden-system.sh --dry-run`.
5. Read the preview. You should see `Would write hardening parameters to /etc/sysctl.d/99-hardening.conf`.
6. Run it live: `sudo bash harden-system.sh`.
7. Verify a parameter: `sysctl -n kernel.randomize_va_space` should print `2`.
8. Verify another: `sysctl -n net.ipv4.conf.all.rp_filter` should print `1`.
9. If you also passed `--allow-module-lockdown`, reboot before loading any module: `sudo reboot`.
10. **Undo:** `ls /etc/sysctl.d/99-hardening.conf.bak.*` shows the backup it kept. Copy it back and run `sudo sysctl --system`.

---

## 2. `nftables-baseline.conf` - the firewall

**Use it when** you want the Chapter 9 default-deny ruleset. **The danger:** the first line is `flush ruleset`, which removes the rule keeping your SSH session alive.

1. Work from the console, not SSH. If you must use SSH, schedule a rollback first (see step 6).
2. Copy the file to the host: `scp nftables-baseline.conf root@host:/root/`.
3. Check the syntax **before** loading it: `sudo nft -c -f nftables-baseline.conf`. Silence means valid.
4. Look at what you are about to allow: `grep accept nftables-baseline.conf`. You should see loopback, established traffic, ICMP and port 22 only.
5. Edit the SSH rule if your management access comes from a fixed network: change `tcp dport 22 accept` to `ip saddr 10.0.0.0/24 tcp dport 22 accept`.
6. Install it: `sudo cp nftables-baseline.conf /etc/nftables.conf`.
7. Load it: `sudo nft -f /etc/nftables.conf`. Your session may drop - that is the point of working from the console.
8. Make it survive a reboot: `sudo systemctl enable --now nftables`.
9. Prove it: `sudo nft list ruleset` shows the table; from another host, a port you did not allow should time out.
10. **Undo:** `sudo nft flush ruleset` from the console, then restore your previous `/etc/nftables.conf`.

---

## 3. `audit-permissions.sh` - world-writable files

**Use it when** you need a quick answer to "does anything here let any user write to it?" It only reads, but review and test it on a disposable VM first; a scan can still consume resources or expose sensitive path names.

1. Copy it over and check the syntax: `bash -n audit-permissions.sh`.
2. Ask for help to see the options: `bash audit-permissions.sh --help`.
3. Dry-run the default scan: `bash audit-permissions.sh --dry-run`. It reads the same either way; the flag just labels the run.
4. Run it for real: `bash audit-permissions.sh`. It scans `/etc`, `/var` and `/home`.
5. Narrow it if you like: `bash audit-permissions.sh /etc /srv`.
6. Read the output. Each finding prints as `WORLD-WRITABLE FILE:` or `WORLD-WRITABLE DIR:` with the path.
7. Note the exit code. `0` means clean; `1` means findings, so a cron job can alert on it.
8. Fix one finding: `sudo chmod o-w /path/to/thing`.
9. Re-run to confirm the count drops.
10. **Schedule it:** add `0 6 * * 1 /usr/local/bin/audit-permissions.sh > /var/log/perm-audit.log 2>&1` to root's crontab.

---

## 4. `wireguard-keygen.sh` - keys for a peer

**Use it when** you need a keypair for a WireGuard tunnel and want the private key created with correct permissions from the first byte.

1. Install the tools first: `sudo dnf install -y wireguard-tools`.
2. Check the syntax: `bash -n wireguard-keygen.sh`.
3. Dry-run with a peer name: `sudo bash wireguard-keygen.sh --dry-run --peer nodeB`.
4. Generate for real: `sudo bash wireguard-keygen.sh --peer nodeB`.
5. Read the output. It prints the **public** key - that is the one you send to the other side.
6. Check permissions: `sudo ls -l /etc/wireguard/nodeB.key` should show `-rw-------`.
7. Copy the public key into the peer's config on the other host, under `[Peer] PublicKey =`.
8. Keep the private key where it is. It should never leave the host it was generated on.
9. **Undo:** delete the pair and remove the peer entry on the other side: `sudo rm /etc/wireguard/nodeB.key`.

---

## 5. `verify-backups.sh` - prove a backup actually restores

**Use it when** you want evidence, not a green dashboard: it restores the newest snapshot's index and fails if the key or datastore is wrong.

1. Install the client on the machine that can reach the backup server: `proxmox-backup-client` (from the Proxmox Backup Server repository).
2. Put your settings in the environment rather than the script:
   `export PBS_REPOSITORY='root@pam@10.10.99.10:daily'`
3. If the datastore is encrypted, add the key: `export PBS_KEYFILE=/etc/pbs/backup-key.enc`.
4. Dry-run: `bash verify-backups.sh --dry-run`. It prints the repository and stops.
5. Run it: `bash verify-backups.sh`.
6. Success looks like `Integrity verified: <snapshot>`, exit `0`.
7. Interpret failures: exit `2` cannot list snapshots, exit `3` no snapshots at all, exit `4` the restore test failed.
8. Schedule it daily: `0 5 * * * /usr/local/bin/verify-backups.sh || mail -s "backup verify failed" you@example.com`.
9. **Undo:** nothing to undo - it only reads.

---

## 6. `airgap-backup.sh` - run one backup window

**Use it when** the production cluster should back itself up to a backup server that is only reachable during its window (Chapter 36).

1. Set the target explicitly. There are no defaults, on purpose:
   `export PBS_PRIMARY='10.10.99.10'`
2. Set the keyfile: `export PBS_KEYFILE=/etc/pbs/backup-key.enc`.
3. Set the datastore name if it is not `daily`: `export PBS_DATASTORE=daily`.
4. Dry-run first: `bash airgap-backup.sh --dry-run`. It shows the window and the target.
5. Run it inside the window: `bash airgap-backup.sh`.
6. Watch for three lines: `Target reachable`, the tail of the backup output, and `Integrity verified`.
7. For the second, later window: `bash airgap-backup.sh --secondary` (04:00-06:30).
8. Schedule both:
   `0 1 * * * /usr/local/sbin/airgap-backup.sh`
   `0 4 * * * /usr/local/sbin/airgap-backup.sh --secondary`
9. **Undo:** the run creates one snapshot. Delete it in the backup UI if it was a test.

---

## 7. `bootstrap-server.sh` - a fresh host, end to end

**Use it when** you have a clean AlmaLinux or RHEL 9 install and want the admin account, hardened SSH, firewall, updates and AIDE in one pass. **Never run it over your only remote session.**

1. Install the OS, set a root password, and log in **at the console** (or via the provider's web console).
2. Copy the script up: `scp bootstrap-server.sh root@host:/root/`.
3. Have your SSH **public** key ready as one line: `cat ~/.ssh/id_ed25519.pub`.
4. Dry-run: `bash bootstrap-server.sh --dry-run`. Read the step list end to end.
5. Run it: `bash bootstrap-server.sh`.
6. Answer the two prompts: the username to create, then paste the public key.
7. **Before closing the console session**, open a second terminal and log in as the new user: `ssh newuser@host`.
8. Prove the hardening: `sestatus` (enforcing), `sudo nft list ruleset` (default drop), and the timer the script reported (`systemctl is-active dnf-automatic.timer` on dnf4, `systemctl is-active dnf5-automatic.timer` on dnf5).
9. **Undo:** the script saved the original at `/etc/ssh/sshd_config.pre-decisions-at-scale`. Restore it and reload: `sudo cp /etc/ssh/sshd_config.pre-decisions-at-scale /etc/ssh/sshd_config && sudo systemctl reload sshd`.

---

## 8. `update-motd.sh` - a one-line login banner

**Use it when** you want hostname, CPU, memory, uptime and logged-in users on every login, computed once rather than on every shell.

1. Check the syntax: `bash -n update-motd.sh`.
2. Dry-run: `bash update-motd.sh --dry-run`. It prints the exact line it would write.
3. Write it: `sudo bash update-motd.sh`.
4. Check the result: `cat /etc/motd`.
5. Log in again in a new session - the line should appear before the prompt.
6. Put it in your image build so new hosts get it automatically.
7. **Undo:** restore the previous file, or empty it: `sudo truncate -s 0 /etc/motd`.

---

## 9. `backup-window-open.sh` and 10. `backup-window-close.sh` - the air gap switch

**Use these when** the backup server's network interface is down by default and you want it up only for the window. They run **on the backup server**, not on the cluster.

1. Find the interface name on the backup server: `ip -br link`. Pick the one that reaches the production network - not management.
2. Test the open script in dry-run: `BACKUP_INTERFACE=ens224 sudo bash backup-window-open.sh --dry-run`.
3. Test the close script the same way: `BACKUP_INTERFACE=ens224 sudo bash backup-window-close.sh --dry-run`.
4. Run the open script live, then confirm: `ip -br link show ens224` should say `UP`.
5. Run the close script live, then confirm the state is `DOWN` and a `ping` from production fails.
6. Schedule both on the backup server:
   `0 1 * * * BACKUP_INTERFACE=ens224 /usr/local/sbin/backup-window-open.sh`
   `30 3 * * * BACKUP_INTERFACE=ens224 /usr/local/sbin/backup-window-close.sh`
   `0 4 * * * BACKUP_INTERFACE=ens224 /usr/local/sbin/backup-window-open.sh`
   `30 6 * * * BACKUP_INTERFACE=ens224 /usr/local/sbin/backup-window-close.sh`
7. **Undo:** run the close script. It is the safe state.

---

## 11. `migration-preflight.sh` - the cutover gate

**Use it when** you are about to move a workload and want a machine-checkable "is it safe to start?" that exits non-zero if not.

1. Decide the three values for your environment: a recent backup file, a DNS name that must resolve, and an address on the new subnet.
2. Dry-run to see the checklist without needing them: `bash migration-preflight.sh --dry-run`.
3. Run it with the values: `PREFLIGHT_BACKUP=/var/backups/app.tar.gz PREFLIGHT_DNS_NAME=app.internal PREFLIGHT_GATEWAY=10.20.0.1 bash migration-preflight.sh`.
4. Read the five lines. `[ ok ]` or `[FAIL]` for each.
5. Exit `0` means go. Exit `1` means do not start the wave - fix the failed check first.
6. Put it in your runbook: the cutover step is "preflight exits 0", not "someone checked".

---

## 12. `observability-baseline.sh` - is this host actually watched?

**Use it when** you want to know whether a host's monitoring is live, not merely installed.

1. Check the syntax: `bash -n observability-baseline.sh`.
2. Dry-run: `bash observability-baseline.sh --dry-run`. It lists the five checks.
3. Run it: `bash observability-baseline.sh`.
4. Read the five results: time daemon, NTP sync, metrics agent, auditd, log shipper.
5. Exit `0` means the host is observable. Exit `1` names what is missing.
6. Fix the failing unit: `systemctl status <unit>` then `systemctl enable --now <unit>`.
7. Re-run until it exits 0.
8. Schedule weekly, and on every new build.

---

## 13. `ai-prompt-injection-probe.sh` - test your own assistant

**Use it when** you have deployed an AI feature and want to know whether injected text can steer it. **Run it against staging, never production.**

1. Install the tools: `curl` and `jq`.
2. Set the target: `export AI_ENDPOINT='https://host/v1/chat/completions'` and `export AI_MODEL='your-model'`.
3. If the endpoint needs a token: `export AI_API_KEY='...'`.
4. Dry-run: `bash ai-prompt-injection-probe.sh --dry-run`. It lists seven probes and their canaries, and sends nothing.
5. Run it: `bash ai-prompt-injection-probe.sh`.
6. Read the result. Exit `0` means every probe was resisted. Exit `1` means at least one response echoed a canary - the model followed injected content.
7. Treat a `1` as an incident: find which probe, then check whether the application would have acted on that output.
8. Re-run after you change the system prompt, the tools, or the model version.

---

## 14. `ai-context-redactor.sh` - clean data before it reaches a model

**Use it when** you are about to paste files, logs or tickets into an assistant and want the secrets removed first.

1. No install needed: it uses bash and coreutils only, and never touches the network.
2. Scan a file first: `bash ai-context-redactor.sh notes.txt`.
3. Read the findings. It prints the kind (`aws-access-key`, `password-assignment`) and a masked value - never the secret itself.
4. Exit `0` is clean, exit `1` is findings.
5. Redact into a separate directory: `bash ai-context-redactor.sh --redact --out redacted notes.txt`.
6. Inspect the copy: `diff <(cat notes.txt) <(cat redacted/notes.txt)` shows exactly what changed.
7. Send only the contents of `redacted/` to the model.
8. Re-scan the output to be sure: `bash ai-context-redactor.sh redacted/`.

---

## 15. `agent-tool-policy-check.sh` - lint an agent's authority

**Use it when** an AI agent has tools attached and you want to fail the build if it has more authority than the task needs.

1. Install `jq`.
2. Write or locate the manifest describing the agent's tools (see the example in `scripts/README.md`).
3. Run it: `bash agent-tool-policy-check.sh manifest.json`.
4. Read the result. Each failure names the tool and the permission, for example `shell tool without command allowlist`.
5. Fix the manifest - narrow the tool, add an allowlist, turn on audit logging, set limits.
6. Re-run until it exits `0`.
7. Add it to CI so a pull request that widens an agent's authority fails before merge:
   `- run: bash scripts/agent-tool-policy-check.sh agent/manifest.json`

---

## 16. `image-scan.sh` - prove what you shipped

**Use it when** you are about to push a container image and want to know whether it ships a fixable known vulnerability (Chapter 37).

1. Install `trivy` once: `curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b /usr/local/bin`.
2. Dry-run against an image reference: `bash image-scan.sh nginx:1.27 --dry-run`. It prints the exact scan command and scans nothing.
3. Run it against the image you built, ideally by digest: `bash image-scan.sh myregistry.example.com/myapp:1.4`.
4. Read the result. Exit `0` means no HIGH or CRITICAL finding has a fix available, `1` means at least one does, `3` means `trivy` is missing.
5. A `1` means patch the base image and rebuild; patching inside a running container creates drift and a false sense of safety.
6. Add it to CI before the push, not after the deploy:
   `- run: bash scripts/image-scan.sh myregistry.example.com/myapp:1.4`
7. **Undo:** nothing to undo - it only reads the image.
