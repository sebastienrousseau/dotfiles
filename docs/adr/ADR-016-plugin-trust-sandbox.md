# ADR-016: Explicit plugin trust and honest containment levels

Status: Accepted; audit and experimental Linux process profiles implemented.

## Decision

Never discover executable plugins through PATH. Production registry entries belong
in the platform's explicit `dot/plugins.d` directory and bind publisher identity,
signature, executable digest, protocol range, inputs and required containment.
Required containment must be enforced or invocation must fail closed.

The hello development registry lives inside its dedicated demo root. Core copies
an explicitly supplied executable, pins its SHA-256, and checks it before each
launch. This is local user-authorized trust, NOT a signed publisher registry.
Invocation requires `--allow-audit-plugin`. The reported level is `audit`:
environment filtering, deadlines and byte limits do not prevent filesystem or
network syscalls by a same-UID process. Run only the reviewed hello executable.

Linux can instead register assurance `process` and invoke with
`--require-process-sandbox`. Core resolves a fixed sibling `dot-sandbox` runner,
which requires Landlock ABI 3, `no_new_privs`, a seccomp architecture check and
deny policy, a parent-death signal, and hard address-space, CPU, output-file and
descriptor limits. Landlock permits the plugin to read and execute only its exact
binary and to operate only inside its private stage; execute permission is absent
from the stage. The runner therefore requires a statically linked ELF executable
and rejects interpreter-backed or malformed binaries before installing Landlock;
this keeps dynamic loaders and shared libraries outside the granted boundary.
Seccomp denies network creation and I/O, namespace and process-group
escape, new processes, tracing, external signalling, mount and selected kernel
attack surfaces while preserving Go runtime threads. It also denies external
metadata mutation, anonymous executable creation and changing the parent-death
contract. Unsupported kernels,
architectures, macOS and Windows fail closed rather than reporting process assurance.

On Linux, core opens the registered plugin and fixed sibling runner once, validates
their file identity/mode/size and the plugin digest, and passes the open inodes as
descriptors 3 and 4. Both launches resolve through exact `/proc/self/fd` entries.
Replacing either pathname after validation therefore cannot change the runner or
plugin bytes selected for execution. The sandbox accepts only the exact descriptor-4
path as its internal descriptor form; normal direct tests retain strict no-link path
validation. This closes the Linux launch-time pathname replacement window, not the
larger publisher/install trust problem.

No ambient credentials, HOME, PATH or provider configuration are inherited. Shell
evaluation is absent. Stderr is bounded and discarded rather than persisted as
potentially sensitive text. The audit profile still lacks platform containment,
resource limits and descendant containment and cannot accept untrusted plugins.

Failures before a durable `PREPARED` record are not transaction recovery: no
target mutation was authorized. Core reports these bounded artifacts as
`ABANDONED` and exposes an explicit, idempotent `discard-abandoned` operation.
It validates private ownership, closed filename/type/count rules and the first
journal record before deletion. Any complete but unrecognized record, durable
`PREPARED` state, archive intent, link or unexpected entry is retained and fails
closed for operator investigation.

On Unix, the hello host creates a dedicated process group and terminates remaining
same-group descendants before commit, on protocol failure and on timeout. The
leader is not reaped until the final group signal, avoiding group-ID reuse. Darwin
may return `EPERM` for a zombie-only group: a kernel query confined to that group
must confirm no live members before that case is accepted; query failures and live
members fail closed. Since EOF may precede the final kernel exit-state transition,
core signals and samples at most 50 times, separated by 2 ms, until every observed
member is a zombie or the group is absent; a timeout is never interpreted as
success. For Darwin's zombie-filter `EPERM` race, core stops signalling and permits
up to two seconds for the unreaped leader to become observably terminal; persistent
live state returns the original permission error. Deterministic tests cover
transitional, live, unknown, permission-race and failed-query states;
CI repeats 30 delayed descendants and 1,000 short-lived exits per Unix host. The
descendant fixture is released only after `Apply` returns, so slow test execution
cannot be mistaken for a surviving process. This uses pinned
`golang.org/x/sys` rather than parsing `ps`.
Tests spawn background children that outlive protocol descriptors and verify they
cannot write a delayed marker after success, malformed output or timeout. Children
can deliberately create another session/group; these tests do NOT establish an
OS-enforced process tree, filesystem or network boundary.

## Consequences and acceptance

Hash mismatch, symlink executable, invalid manifest, non-explicit registration and
missing exact assurance consent must fail before spawning. Tests include stdout
noise, nonzero exits and Linux probes for denied filesystem, network, namespace,
process-group and executable access. The process profile remains an experimental
hello proof, not permission to run arbitrary untrusted code: the seccomp policy is
deny-targeted rather than a syscall allowlist; Landlock has documented mediation
limits; signed publisher verification and tamper-resistant installation remain;
macOS audit execution still has a same-UID pathname window; and macOS/Windows need
their native containment implementations. Production trust-root
rotation, signature verification and read-only system registry precedence are
separate follow-ups.
No user plugin directory joins the command table (ADR-020): it merges the
bundled plugins alone. Since 0.2.577 a module installed with `dot cli
install` can bring a command. `dot` runs it only while the index signature,
the archive digest and the installed files agree, checked before each run.
That binds what runs to what was published and reviewed. It is not
containment: the command runs with the user's privileges, and a same-UID
process could still replace the file between the check and the start.
This reconciles ADR-003 without falsely promoting declarations to enforcement.

Related: [ADR-019](ADR-019-family-repository-split.md): this rule also binds plugins that live in their own
repository.
