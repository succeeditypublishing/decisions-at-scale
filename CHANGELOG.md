# Changelog

Every change to a script after the book went to print is recorded here. If a page in the book disagrees with the code below, the code is right.

## Unreleased

- `bootstrap-server.sh`: writes the SSH hardening block before the `Include` line in `sshd_config`, so a shipped drop-in cannot keep password authentication on. Disables firewalld when it is active, so nftables owns the ruleset.
- `harden-system.sh`: exits 1 when its own verification finds a parameter that did not take.
- `migration-preflight.sh`: quotes `PREFLIGHT_BACKUP`, `PREFLIGHT_DNS_NAME` and `PREFLIGHT_GATEWAY` with `printf %q`, closing the shell-injection path.
- `nftables-baseline.conf`: SSH is accepted only from `MGMT_CIDR` (RFC1918 by default) instead of any source.
- `image-scan.sh`: ignores unfixed findings by default, matching the book's "fail on a fix that is available"; `--include-unfixed` restores the old behaviour.
- `STEP-BY-STEP.md`: adds the 04:00 open and 06:30 close entries the secondary backup window needs.

- `bootstrap-server.sh`: saves the original `/etc/ssh/sshd_config` to `/etc/ssh/sshd_config.pre-decisions-at-scale` before installing the hardening block, so the undo step printed in Appendix C and STEP-BY-STEP is true.
- `verify-on-alma.sh`: the sample manifest now uses `"logging":{"audit":true}`, the shape `agent-tool-policy-check.sh` reads, so the harness's control case passes.

- Safety revision: explicit lab-first, not-production-ready warnings in the book, repository entry points and all shell-script headers. Documentation no longer promises that every script refuses other platforms or that a read-only scan is automatically safe in production. No executable shell logic changed in this safety revision.

- `image-scan.sh` added: Trivy wrapper that fails on HIGH and CRITICAL findings with a fix available, `--ignore-unfixed` for base-image debt, `--dry-run` for a rehearsal. Corresponds to Chapter 37 and the Appendix C entry "The Image Scan".
- `bootstrap-server.sh`: automatic updates now handle both packaging worlds. dnf4 releases install `dnf-automatic` and enable `dnf-automatic.timer`; dnf5 releases install `dnf5-plugin-automatic` and enable `dnf5-automatic.timer`. The script probes rather than assuming.
- `bootstrap-server.sh`: the nftables ruleset is written via `mktemp` (no fixed world-writable `/tmp/nftables.conf`) and installed to `/etc/nftables.conf`, matching the path the book, Appendix B and TESTING.md use. The forward chain now accepts established/related traffic, matching `nftables-baseline.conf`.
- `verify-backups.sh`: `PBS_REPOSITORY` is now required. The example default (`root@pam@localhost:prod-datastore`) is gone; the script exits 2 with a clear message when no repository is set, consistent with the book's "no placeholders" policy.
- `observability-baseline.sh`: the time-daemon check uses `chronyd`, the RHEL-family unit, matching the excerpt printed in Appendix C.

## Documentation

- Author name corrected to Patryk Jackowski in README.md, matching the title page, the copyright page and the ISBN record.
- Em dashes and en dashes replaced with short hyphens across the README, TESTING, GITHUB-UPLOAD-GUIDE and STEP-BY-STEP files, and inside script comments and log strings. No code path changed: `bash -n` and `shellcheck` are clean on all sixteen `.sh` files after the edit.

## Book printing

- First edition, 300 pages, sent to print with the sixteen scripts above.
