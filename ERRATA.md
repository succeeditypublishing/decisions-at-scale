# Errata and script fixes

This page answers one question: something is wrong after the book went to print, where does the fix go?

## Two places, two rules

The book is fixed. Once a copy is printed, those pages cannot change. This repository is alive, and it is the version readers should trust.

**Rule 1. Code lives here.** If a script breaks, the fix lands in `scripts/` first, with a `CHANGELOG.md` entry. No reprint, no new ISBN, no waiting.

**Rule 2. The book changes only when a printed statement becomes false.** A script that needs a newer package is not a false statement. A command in Chapter 7 that no longer exists is.

## Where each kind of fix goes

| What went wrong | Fix goes to | Touch the book? |
| --- | --- | --- |
| A script exits early on a package version it did not expect | `scripts/`, `CHANGELOG.md` | No |
| A dependency is renamed, for example the dnf4 to dnf5 move | `scripts/`, `TESTING.md`, `CHANGELOG.md` | No |
| An error message is unclear and readers get stuck | `scripts/`, `CHANGELOG.md` | No |
| The book tells readers to run a flag that no longer exists | `scripts/`, `CHANGELOG.md`, erratum | Yes, next printing |
| A printed excerpt in Appendix C no longer matches the file | `scripts/`, `CHANGELOG.md`, erratum | Yes, next printing |
| A case study fact is wrong, or a page reference points nowhere | erratum | Yes, next printing |
| A typo that changes no meaning | erratum | Optional, next printing |

The pattern: anything a reader only experiences by running code is a repository fix. Anything a reader experiences by reading the page is a book fix.

## Reporting one

Open a GitHub issue with the title `errata: <short description>` and include four things:

1. The page number and the sentence or command, quoted exactly.
2. What happened when you ran it, including the full error output.
3. Your distribution and version, from `cat /etc/os-release`.
4. The script version, from `git log -1 --format=%h` in this directory.

Without those four, a report cannot be reproduced, and an unreproducible report cannot be fixed.

## Shipping a fix

1. Reproduce the failure.
2. Patch the script. Keep the change as small as the problem allows.
3. Run `bash -n` and `shellcheck` on it.
4. Add an entry under `## Unreleased` in `CHANGELOG.md`: the script name, what changed, why, and which chapter or appendix of the book refers to it.
5. Commit with a message that names the script, for example `harden-system: accept dnf5 package naming`.

When the entry has been out for a while and nothing else is pending, move it under a dated heading. That heading is what a reader checks first when a printed page and the code disagree.

## When the book gets reprinted

Print-worthy errata accumulate until there are enough of them to justify a new file, or until a mistake would actively mislead someone. A corrected file that fixes typos and page numbers stays the same edition. A change that alters what the book teaches is a new edition, and a new edition needs its own ISBN.

Until then, every correction that matters is already on this page or in `CHANGELOG.md`, which is the point of putting the code under version control in the first place.
