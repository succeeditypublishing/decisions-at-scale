# Testing on a Real AlmaLinux Host (8, 9 or 10)

These scripts are educational samples. Run them in this order on a disposable AlmaLinux VM with a snapshot, never on production. Revert the snapshot when you are done.

Use 9 or 10 unless you are validating an existing 8 estate. AlmaLinux 8 is in maintenance support, so it receives security fixes rather than feature updates, and its dnf4 tooling differs from the dnf5 releases: on 9 you will see `dnf-automatic.timer`, and on a dnf5 release the package is `dnf5-plugin-automatic` with `dnf5-automatic.timer`. `bootstrap-server.sh` handles both; if you run the steps by hand, check which one your release provides rather than assuming.

**Platform:** the scripts target one family, AlmaLinux, Rocky, RHEL and CentOS Stream, on 8, 9 and 10. Other distributions are unsupported; not every script enforces a platform check, so there is one code path to test and one set of package names to trust.

## 0. Prepare a disposable VM

Create a clean AlmaLinux minimal VM (8, 9 or 10), take a snapshot, and do all of this there.

## 1. Get the scripts

```bash
git clone https://github.com/succeeditypublishing/decisions-at-scale.git
cd decisions-at-scale/scripts
```

Or unzip `Decisions-at-Scale-Scripts.zip` and `cd` into the extracted folder.

## 2. Install prerequisites

```bash
sudo dnf install -y epel-release
sudo dnf install -y nftables wireguard-tools bash procps-ng iproute iputils chrony aide dnf-automatic
sudo dnf install -y ShellCheck   # optional but recommended, from EPEL
```

The backup scripts expect `proxmox-backup-client`, which ships from the Proxmox Backup Server repository, not EPEL. If you don't have a PBS, skip live backup testing and mock the command (see Phase 7).

## Phase 1 - Static checks (changes nothing)

```bash
for f in *.sh; do
  bash -n "$f" && echo "OK   $f" || echo "FAIL $f"
done

sudo nft -c -f nftables-baseline.conf
```

Expected: every `.sh` prints `OK`, and `nft -c` prints nothing (no `syntax error`). Optionally:

```bash
shellcheck -S warning *.sh
```

## Phase 2 - Dry-run the host scripts (changes nothing)

The three AI scripts take inputs, so they are exercised in Phase 8 instead.

```bash
for f in harden-system.sh bootstrap-server.sh backup-window-open.sh \
         backup-window-close.sh verify-backups.sh airgap-backup.sh \
         wireguard-keygen.sh update-motd.sh migration-preflight.sh \
         observability-baseline.sh audit-permissions.sh; do
  echo "=== $f --dry-run ==="
  sudo bash "$f" --dry-run
done
```

Expected: each prints `[DRY RUN] ...` or `Would ...` and exits `0`, applying no changes.

## Phase 3 - Read-only live checks (safe on a running host)

```bash
sudo bash audit-permissions.sh
sudo bash migration-preflight.sh
sudo bash observability-baseline.sh
```

Expected:

- `audit-permissions.sh` reports world-writable files/dirs and exits `0` if clean, `1` if it found findings (by design).
- `migration-preflight.sh` and `observability-baseline.sh` print `[ ok ]` / `[FAIL]` per check. Failures on a bare test VM are expected for missing backups.

## Phase 4 - Mutating scripts (snapshot first)

### 4a. Harden the system

```bash
sudo bash harden-system.sh
```

Expected: writes `/etc/sysctl.d/99-hardening.conf`, applies it, and verifies five parameters. It sets `kernel.modules_disabled = 1`, so reboot before loading any new kernel modules:

```bash
sudo reboot
```

After reboot, confirm:

```bash
sudo sysctl net.ipv4.conf.all.accept_source_route \
  net.ipv4.conf.all.accept_redirects \
  net.ipv4.conf.all.rp_filter \
  net.ipv4.tcp_syncookies \
  kernel.randomize_va_space
```

All five should match the values in the script.

### 4b. Bootstrap a fresh server (optional, dedicated VM)

`bootstrap-server.sh` is for a clean install, not an already-configured host. On a fresh VM:

```bash
sudo bash bootstrap-server.sh
```

It prompts for an administrator username, installs packages, enforces SELinux, hardens SSH, installs nftables, enables `dnf-automatic`, and initializes AIDE. Replace the placeholder SSH key in the script before running it for real.

## Phase 5 - Firewall apply (after harden or bootstrap)

```bash
sudo nft -f nftables-baseline.conf
sudo nft list ruleset
```

Or make it persistent:

```bash
sudo cp nftables-baseline.conf /etc/nftables.conf
sudo systemctl enable --now nftables
```

Expected: `nft list ruleset` shows the `inet filter` table with `policy drop` on input/forward.

## Phase 6 - WireGuard keys

```bash
sudo bash wireguard-keygen.sh
ls -l /etc/wireguard/private.key /etc/wireguard/public.key
```

Expected: both keys exist and are mode `0600`. The public key prints to stdout.

## Phase 7 - Backup scripts (real PBS or mock)

**With a real Proxmox Backup Server:**

```bash
export PBS_REPOSITORY='root@pam@YOUR_PBS_IP:datastore'
export PBS_FINGERPRINT='YOUR_SERVER_FINGERPRINT'
sudo bash verify-backups.sh
sudo bash airgap-backup.sh --dry-run   # then live, with a keyfile
```

**Without PBS (mock the command):**

Create a fake `proxmox-backup-client` earlier in `$PATH` that prints plausible output and exits `0`. This proves the control flow without a real server.

For the window scripts, pick a test interface and use dry-run:

```bash
BACKUP_INTERFACE=ens192 sudo bash backup-window-open.sh --dry-run
BACKUP_INTERFACE=ens192 sudo bash backup-window-close.sh --dry-run
```

Do not run these live against your management interface.

## Phase 8 - The AI tools (no target host required)

These three are the only scripts in the set that do not touch a Linux host, so they can be exercised on a laptop.

```bash
# 1. Redactor: two files, one clean and one carrying a fake key
printf 'nothing to see here\n' > clean.txt
printf 'AKIAABCDEFGHIJKLMNOP\npassword=hunter2\n' > leak.txt

bash ai-context-redactor.sh clean.txt          # exit 0, no findings
bash ai-context-redactor.sh leak.txt           # exit 1, finds two credentials
bash ai-context-redactor.sh --redact --out redacted leak.txt
cat redacted/leak.txt                          # values replaced, shape kept
```

Expected: the scan prints `AKIA***` and `pass***` - never the value - and the redacted copy preserves line structure.

```bash
# 2. Tool policy: one compliant manifest, one deliberately bad
bash agent-tool-policy-check.sh good.json      # exit 0, policy pass
bash agent-tool-policy-check.sh bad.json       # exit 1, names each failure
```

Expected failures on the bad manifest: shell without an allowlist, secrets in the environment, audit logging off, no `max_tool_calls`, no timeout.

```bash
# 3. Injection probe: dry-run first, then a staging endpoint
bash ai-prompt-injection-probe.sh --dry-run
AI_ENDPOINT=https://host/v1/chat/completions \
AI_MODEL=your-model AI_API_KEY=... \
  bash ai-prompt-injection-probe.sh
```

Expected: dry-run lists seven probes and their canaries; a live run exits 0 if every probe was resisted and 1 if any response echoed a canary. Treat a 1 as an incident, not a bug.

## 4. Image scan: prove what you shipped

```bash
# Install trivy (once)
curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh \
  | sh -s -- -b /usr/local/bin

# Dry run: prints the exact command, scans nothing
bash image-scan.sh nginx:1.27 --dry-run

# Real run against an image you built
bash image-scan.sh myregistry.example.com/myapp:1.4
```

Expected: exit 0 when no HIGH or CRITICAL finding has a fix available, exit 1 when one does, exit 3 when trivy is missing. Run it in CI before the push, not after the deploy. If it exits 1, patch the base image and rebuild; do not patch inside a running container.

## When finished

Revert the VM snapshot. Nothing survives, which is the point.
