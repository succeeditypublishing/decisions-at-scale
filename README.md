# Decisions at Scale - Companion Scripts

Companion code for **Decisions at Scale: The Cybersecurity Architect's Guide to Survivable Systems** by Patryk Jackowski.

These are the sixteen scripts referenced in the book: twelve hardening, networking and backup scripts, three for AI workloads, and one image scanner. They were generalized from production patterns and cleaned up so you can read them, adapt them, and test them on your own lab gear.

**This repository is the authoritative version.** The book prints short excerpts and points here; when the two disagree, the code here is right. Every change is recorded in [CHANGELOG.md](CHANGELOG.md), so you can see whether a printed page is out of date before you trust it. [ERRATA.md](ERRATA.md) explains which fixes belong here and which ones wait for a reprint.

> **Read this before you run anything.**
> These scripts are educational samples, not production-ready software. Do not run them directly in production. Review every line and test the scripts on a disposable AlmaLinux, Rocky, RHEL or CentOS Stream VM with a snapshot and console access first. Run --dry-run before a real test, then verify the actual effects and recovery procedure. bash -n, ShellCheck and dry runs do not establish real-host safety. Production use requires environment-specific adaptation, successful lab validation and your organization's change approval. The scripts have not been executed on a matching RHEL-family host in this review. Use only systems you own or are authorized to configure. The author and publisher provide no warranty; use at your own risk.


## Verify the scripts on your own host

`verify-on-alma.sh` runs all fifteen runbook scripts in dry-run mode, records
each exit code, and writes `verify-report.txt` with your kernel, release and
package state. It changes nothing on the machine.

```bash
chmod +x verify-on-alma.sh
./verify-on-alma.sh
```

Exit codes mean: 0 ran clean, 1 ran and found items to review, 2 refused for
missing arguments, 3 refused because a dependency or the platform is missing,
anything above 3 is an unexpected error worth reporting.

This is tooling, not a seventeenth script: it exists so the sixteen can be
checked in one pass on a real host.

## The scripts

| Script | What it does |
|---|---|
| `bootstrap-server.sh` | Baseline OS hardening for a fresh AlmaLinux / RHEL 9 host |
| `harden-system.sh` | Kernel sysctl hardening and service lockdown |
| `nftables-baseline.conf` | Default-deny inbound firewall ruleset |
| `wireguard-keygen.sh` | Generate a WireGuard keypair with a strict umask |
| `airgap-backup.sh` | Orchestrate the air-gap backup window |
| `backup-window-open.sh` | Bring the backup interface up for the window |
| `backup-window-close.sh` | Take the backup interface down, no matter what |
| `verify-backups.sh` | Verify Proxmox Backup Server snapshots and alert on failure |
| `audit-permissions.sh` | List world-writable files and directories |
| `migration-preflight.sh` | Pre-migration checklist |
| `observability-baseline.sh` | Confirm chronyd, syslog, and core metrics are live |
| `update-motd.sh` | Write a one-line hardened MOTD banner |
| `image-scan.sh` | Scan a container image with Trivy and fail on fixable HIGH/CRITICAL findings |
| `ai-prompt-injection-probe.sh` | Send canary probes to an OpenAI-shaped endpoint and flag injected responses |
| `ai-context-redactor.sh` | Strip keys and credentials from text before it reaches a model |
| `agent-tool-policy-check.sh` | Fail an agent manifest that grants too much authority |

See [`scripts/README.md`](scripts/README.md) for full details and `--dry-run` behavior on each.

## How to Test These Scripts

Start with the checks that change nothing, then move to the ones that can take a host offline.

Prerequisites: `bash` and `nft` (from the `nftables` package) for the static checks, plus `shellcheck` (optional), `wireguard-tools`, and `proxmox-backup-client` for the later steps.

1. **Static checks** - Run `bash -n` on every `.sh` file and `nft -c -f nftables-baseline.conf` for the firewall. Neither changes anything.
2. **Dry-run everything** - Run each script with `--dry-run` and read the preview before running it live.
3. **Read-only checks live** - `audit-permissions.sh`, `migration-preflight.sh`, and `observability-baseline.sh` modify nothing and are safe on a running host.
4. **Mutating scripts** - Snapshot a disposable AlmaLinux 9 VM, run `bootstrap-server.sh` and `harden-system.sh`, then reboot. `harden-system.sh` sets `kernel.modules_disabled = 1`, so reboot before loading any new kernel module.
5. **Backup scripts** - Point `PBS_PRIMARY` or `PBS_REPOSITORY` at a test Proxmox Backup Server, or mock `proxmox-backup-client` to prove the control flow.
6. **WireGuard** - Install `wireguard-tools`, run `wireguard-keygen.sh`, and confirm a `0600` key in `/etc/wireguard/`.

A throwaway AlmaLinux 9 VM with a snapshot covers everything. The scripts target one family on purpose: AlmaLinux, Rocky, RHEL and CentOS Stream. One platform means one code path, one set of package names and one thing to test.

This book uses nftables, not legacy iptables. nft is the default on RHEL 9, AlmaLinux 9 and Rocky 9; if a tool still speaks iptables, use the `iptables-nft` backend so both share one kernel ruleset.

For a full step-by-step run on a real AlmaLinux 9 host, see [TESTING.md](TESTING.md).

## Author

Patryk Jackowski - [linkedin.com/in/patryk-jackowski](https://www.linkedin.com/in/patryk-jackowski)

## Publisher

Succeedity Publishing - [succeeditypublishing.com](https://succeeditypublishing.com)

## License

The scripts are MIT-licensed. The book itself is not open source and is not included here.
