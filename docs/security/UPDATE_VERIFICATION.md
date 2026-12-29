# What an update checks

`dot system update` and `dot config update` check who signed the dotfiles
before anything of a new version is checked out or applied. When the check
fails they say why, and leave the files, the checkout and its `origin/main` as
they were.

## What is accepted

| Your source | What must be true |
| --- | --- |
| A checkout that follows a branch of `sebastienrousseau/dotfiles` | The newest commit is signed by a maintainer key ([KEYS.asc](../../KEYS.asc)) or by GitHub's own key, which signs every pull request merged on github.com. The branch only moved forward. |
| The same, where GitHub's signature cannot be checked (no `gpg`, or GitHub uses a new key) | You get the newest release on that branch, whose tag a maintainer key signed, and a line that says so. |
| A checkout at a release tag, as `install.sh` leaves it | The newest release's tag is signed by a maintainer key and carries its own name. |
| Installed by mise | The release archive has a GitHub build attestation from this repository, and mise installs exactly that file. |
| A checkout of any other remote, such as your fork | Nothing: we cannot know who signs there. It updates, with a note. |

No answer is never a yes: an update is also refused when `git` cannot say where
the remote leads, or cannot read a setting that asks for a check. What a
refusal fetched is dropped again. [Theorems](../../proofs/Dotfiles/Source.lean)
about these rules are replayed against the real code.

The keys are those of the version you have, not of the one being fetched. The
signature check is the installer's own (`signed_by_maintainer` in `install.sh`).

To have your fork checked too, name the SSH keys you accept, in the format of
[`ssh-keygen`'s allowed signers](https://man.openbsd.org/ssh-keygen#ALLOWED_SIGNERS):

```sh
git -C ~/.dotfiles config dotfiles.allowedSigners ~/.config/git/allowed_signers
```

## What it does not prove

- GitHub's signature says that GitHub made the commit, on behalf of someone
  allowed to merge. It does not say that the maintainer did. For that, stay on
  releases: only a maintainer key signs those.
- Only the newest commit's signature is checked. It fixes the whole tree and
  history below it, but not who wrote each commit.
- `chezmoi update` and `git pull`, typed by hand, check nothing. Use
  `dot config update`.

## Going on without the check

```sh
DOTFILES_INSECURE=1 dot config update
```

It prints a warning and takes what the remote has. It also lets through a
release's Go programs that cannot be verified. There is no flag for it, so that
it does not end up in a script by accident.

If the branch was rewritten on purpose, or you see a refusal you do not expect,
please [report it](DISCLOSURE.md) before you use the override.
