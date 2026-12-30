/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/
import Dotfiles.Sandbox

/-!
# The macOS profile of the agent sandbox

What `_sbx_profile` of `lib/dot/agent-sandbox.sh` gives to `sandbox-exec`,
with the fixed part in `lib/dot/data/agent-sandbox.sb`: a list of rules, of
which the last that matches decides. That macOS reads and keeps the profile
this way is taken from its documentation, and tried by CI on a Mac.
-/

namespace Dotfiles.Profile
open Sandbox

/-- What an operation acts on. -/
inductive Subject
  | path (p : Path)
  | socket (p : Path)
  | address
  | name (n : String)
  | nothing
  deriving DecidableEq, Repr

inductive Filter
  | literal (p : Path)
  | subpath (p : Path)
  /-- every Unix socket -/
  | sockets
  /-- `global-name` or `sysctl-name`, and the name -/
  | named (kind n : String)
  /-- `sysctl-name-prefix` -/
  | prefixed (n : String)
  /-- `^/dev/ttys[0-9]+$` -/
  | terminals
  /-- `^/dev/fd/[0-9]+$` -/
  | descriptors
  /-- One that is about no path, socket or name. -/
  | other (s : String)
  deriving DecidableEq, Repr

def number (l : List Char) : Bool := l ≠ [] && l.all Char.isDigit

def Filter.matches : Filter → Subject → Bool
  | .literal q, .path p | .literal q, .socket p => q = p
  | .subpath q, .path p | .subpath q, .socket p => q.isPrefixOf p
  | .sockets, .socket _ => true
  | .named _ n, .name m => n.toList = m.toList
  | .prefixed n, .name m => n.toList.isPrefixOf m.toList
  | .terminals, .path ["dev", t] => "ttys".toList.isPrefixOf t.toList && number (t.toList.drop 4)
  | .descriptors, .path ["dev", "fd", n] => number n.toList
  | _, _ => false

/-- `allow` or `deny`, the operations, and what they may act on: anything
when there is no filter. -/
structure Rule where
  allow : Bool
  ops : List String
  filters : List Filter
  deriving DecidableEq, Repr

/-- `default` is every operation, and `file-write*` all that begin so. -/
def names (r op : String) : Bool :=
  let l := r.toList
  l = "default".toList || l = op.toList || (l.getLast? = some '*' && l.dropLast.isPrefixOf op.toList)

def Rule.about (r : Rule) (op : String) : Bool := r.ops.any (names · op)
def Rule.fits (r : Rule) (s : Subject) : Bool := r.filters.isEmpty || r.filters.any (·.matches s)

/-- The last rule that matches decides. -/
def after (start : Bool) (rules : List Rule) (op : String) (s : Subject) : Bool :=
  rules.foldl (fun a r => if r.about op && r.fits s then r.allow else a) start

def allowed (rules : List Rule) (op : String) (s : Subject) : Bool := after true rules op s

/-! ## The profile -/

def mach (l : List String) : List Filter := l.map (.named "global-name")
def sysctl (l : List String) : List Filter := l.map (.named "sysctl-name")

/-- `lib/dot/data/agent-sandbox.sb`; a test compares the two. -/
def fixed : List Rule :=
  [⟨false, ["default"], []⟩,
   ⟨true, ["process-exec", "process-fork"], []⟩,
   ⟨true, ["process-info*", "signal", "mach-priv-task-port"], [.other "target same-sandbox"]⟩,
   ⟨true, ["file-read*"], []⟩,
   ⟨true, ["file-write*", "file-ioctl"], [.literal ["dev", "null"], .literal ["dev", "zero"],
     .literal ["dev", "tty"], .literal ["dev", "ptmx"], .literal ["dev", "dtracehelper"], .terminals,
     .descriptors]⟩,
   ⟨true, ["pseudo-tty"], []⟩,
   ⟨false, ["file-ioctl"], [.other "ioctl-command 2147578994"]⟩,
   ⟨true, ["ipc-posix-sem", "ipc-posix-shm", "user-preference-read", "iokit-get-properties"], []⟩,
   ⟨true, ["iokit-open"], [.other "iokit-registry-entry-class RootDomainUserClient"]⟩,
   ⟨true, ["sysctl-read"], [.prefixed "hw.", .prefixed "machdep.", .prefixed "net.routetable",
     .prefixed "sysctl.", .prefixed "kern.proc.pid.", .prefixed "kern.proc.pgrp.", .prefixed "kern.proc.all"] ++
     sysctl ["kern.argmax", "kern.bootargs", "kern.boottime", "kern.clockrate", "kern.hostname",
       "kern.maxfilesperproc", "kern.maxproc", "kern.ngroups", "kern.osproductversion",
       "kern.osrelease", "kern.ostype", "kern.osvariant_status", "kern.osversion",
       "kern.secure_kernel", "kern.tcsm_available", "kern.tcsm_enable", "kern.usrstack64",
       "kern.version", "kern.willshutdown", "security.mac.lockdown_mode_state", "vm.loadavg"]⟩,
   ⟨true, ["sysctl-write"], sysctl ["kern.tcsm_enable"]⟩,
   ⟨true, ["mach-lookup"], mach ["com.apple.bsd.dirhelper", "com.apple.logd", "com.apple.system.logger",
       "com.apple.system.notification_center", "com.apple.system.opendirectoryd.libinfo",
       "com.apple.system.opendirectoryd.membership", "com.apple.PowerManagement.control"]⟩]

/-- `_sbx_profile_net` -/
def network : List Rule :=
  [⟨true, ["network*", "system-socket"], []⟩,
   ⟨false, ["network-outbound"], [.sockets]⟩,
   ⟨true, ["network-outbound"], [.literal ["private", "var", "run", "mDNSResponder"],
     .literal ["private", "var", "run", "syslog"]]⟩,
   ⟨true, ["mach-lookup"], mach ["com.apple.networkd", "com.apple.ocspd", "com.apple.trustd", "com.apple.trustd.agent",
       "com.apple.TrustEvaluationAgent", "com.apple.SystemConfiguration.DNSConfiguration",
       "com.apple.SystemConfiguration.configd"]⟩]

/-- For the agents whose sign-in is in the keychain. -/
def keychain : List Rule := [⟨true, ["mach-lookup"], mach ["com.apple.SecurityServer", "com.apple.securityd.xpc"]⟩]

/-- `_sbx_rule`: none without a path, since a rule without a filter is about
everything. -/
def rule (allow : Bool) (ops : List String) (filters : List Filter) : List Rule :=
  if filters.isEmpty then [] else [⟨allow, ops, filters⟩]

/-- `_sbx_parents`: every directory above a path, less `/`. -/
def above (p : Path) : List Path := (List.range (p.length - 1)).map fun n => p.take (n + 1)

/-- What may not be moved away: the folders that may be written and all that
is above a path of the plan. -/
def kept (write protect hide : List Path) : List Path :=
  write.flatMap (fun p => above p ++ (if p = [] then [] else [p])) ++ protect.flatMap above ++ hide.flatMap above

/-- The rules for the plan's paths. -/
def paths (tmp : Path) (write protect hide : List Path) : List Rule :=
  rule true ["file-write*"] ((tmp :: write).map .subpath) ++ rule false ["file-write*"] (protect.map .subpath) ++
    rule false ["file-read*", "file-write*"] (hide.map .subpath) ++
    rule false ["file-write-unlink"] ((kept write protect hide).map .literal)

/-- `_sbx_profile` -/
def profile (net signIn : Bool) (tmp : Path) (write protect hide : List Path) : List Rule :=
  fixed ++ ((if net then network else []) ++ (if signIn then keychain else [])) ++ paths tmp write protect hide

/-- Every rule but the plan's. -/
def standing (net signIn : Bool) : List Rule :=
  fixed ++ ((if net then network else []) ++ (if signIn then keychain else []))

/-! ## What it lets through -/

/-- The operations that write to a file, and those that read one. -/
def writeOps : List String := ["file-write*", "file-write-acl", "file-write-create", "file-write-data",
  "file-write-flags", "file-write-mode", "file-write-mount", "file-write-owner", "file-write-setugid",
  "file-write-times", "file-write-umount", "file-write-unlink", "file-write-unmount", "file-write-xattr"]
def readOps : List String := ["file-read*", "file-read-data", "file-read-metadata", "file-read-xattr"]

theorem after_append (start : Bool) (a b : List Rule) (op : String) (s : Subject) :
    after start (a ++ b) op s = after (after start a op s) b op s := by simp [after]

/-- Rules about other operations change nothing. -/
theorem after_about (rules : List Rule) (op : String) (s : Subject) : ∀ start,
    after start rules op s = after start (rules.filter (·.about op)) op s := by
  induction rules with
  | nil => intro _; rfl
  | cons r rs ih =>
    intro start
    cases h : r.about op
    · rw [List.filter_cons_of_neg (by simp [h]), ← ih]; simp [after, h]
    · simp only [List.filter_cons, h, ite_true]
      exact ih _

/-- What is refused stays so after rules that only refuse. -/
theorem stays_refused (rules : List Rule) (h : ∀ r ∈ rules, r.allow = false) (op : String) (s : Subject) :
    after false rules op s = false := by
  induction rules with
  | nil => rfl
  | cons r rs ih =>
    have h1 := h r (List.mem_cons_self ..)
    simp only [after, List.foldl_cons]
    split
    · rw [h1]; exact ih fun r hr => h r (List.mem_cons_of_mem _ hr)
    · exact ih fun r hr => h r (List.mem_cons_of_mem _ hr)

/-- What is let through, some rule lets through. -/
theorem needs_a_rule (rules : List Rule) (op : String) (s : Subject) (h : after false rules op s = true) :
    ∃ r ∈ rules, r.allow = true ∧ r.about op = true ∧ r.fits s = true := by
  induction rules with
  | nil => cases h
  | cons r rs ih =>
    simp only [after, List.foldl_cons] at h
    split at h
    · next hr =>
      simp only [Bool.and_eq_true] at hr
      cases ha : r.allow with
      | true => exact ⟨r, List.mem_cons_self .., ha, hr⟩
      | false =>
        rw [ha] at h
        obtain ⟨r', h1, h2⟩ := ih h
        exact ⟨r', List.mem_cons_of_mem _ h1, h2⟩
    · obtain ⟨r', h1, h2⟩ := ih h
      exact ⟨r', List.mem_cons_of_mem _ h1, h2⟩

/-- A rule of the plan, when it is there, on a path. -/
theorem after_rule (start allow : Bool) (ops : List String) (l : List Path) (op : String) (p : Path)
    (ho : ops.any (names · op) = true) :
    after start (rule allow ops (l.map .subpath)) op (.path p) = if covers l p then allow else start := by
  cases l with
  | nil => rfl
  | cons q qs =>
    have e : ((q :: qs).map Filter.subpath).any (·.matches (.path p)) = covers (q :: qs) p := by
      simp [covers, Filter.matches, List.any_map, Function.comp_def]
    simp only [rule, List.map_cons, List.isEmpty_cons, Bool.false_eq_true, ite_false, after, List.foldl_cons,
      List.foldl_nil, Rule.about, Rule.fits, ho, Bool.false_or, Bool.true_and]
    rw [← List.map_cons, e]

theorem rule_refuses (ops : List String) (l : List Filter) : ∀ r ∈ rule false ops l, r.allow = false := by
  intro r hr; unfold rule at hr; split at hr <;> simp_all

/-- **A hidden path can be neither read nor written**, with all below it,
whatever else the plan or the profile says of it. -/
theorem hidden_is_hidden (net signIn : Bool) (tmp : Path) (write protect hide : List Path) (q p : Path) (op : String)
    (h : q ∈ hide) (b : q <+: p) (ho : op ∈ readOps ++ writeOps) :
    allowed (profile net signIn tmp write protect hide) op (.path p) = false := by
  have ops : ∀ op ∈ readOps ++ writeOps, ["file-read*", "file-write*"].any (names · op) = true := by decide +kernel
  have c := (covers_iff hide p).mpr ⟨q, h, b⟩
  rw [allowed, profile, paths, ← List.append_assoc, after_append, ← List.append_assoc, after_append,
    after_rule _ _ _ _ _ _ (ops op ho), c]
  exact stays_refused _ (rule_refuses _ _) op _

/-- **A protected path cannot be written**, though its folder can. -/
theorem protected_is_not_writable (net signIn : Bool) (tmp : Path) (write protect hide : List Path) (q p : Path)
    (op : String) (h : q ∈ protect) (b : q <+: p) (ho : op ∈ writeOps) :
    allowed (profile net signIn tmp write protect hide) op (.path p) = false := by
  have ops : ∀ op ∈ writeOps, ["file-write*"].any (names · op) = true := by decide +kernel
  have c := (covers_iff protect p).mpr ⟨q, h, b⟩
  have parts : profile net signIn tmp write protect hide = (standing net signIn ++
      rule true ["file-write*"] ((tmp :: write).map .subpath)) ++ rule false ["file-write*"] (protect.map .subpath) ++
      (rule false ["file-read*", "file-write*"] (hide.map .subpath) ++
        rule false ["file-write-unlink"] ((kept write protect hide).map .literal)) := by
    simp only [profile, standing, paths, List.append_assoc]
  rw [allowed, parts, after_append, after_append (b := rule false ["file-write*"] _),
    after_rule _ _ _ _ _ _ (ops op ho), c]
  exact stays_refused _ (fun r hr => (List.mem_append.mp hr).elim (rule_refuses _ _ r) (rule_refuses _ _ r)) op _

/-- The devices any program may write to. -/
def devices : List Filter := [.literal ["dev", "null"], .literal ["dev", "zero"], .literal ["dev", "tty"],
  .literal ["dev", "ptmx"], .literal ["dev", "dtracehelper"], .terminals, .descriptors]

theorem profile_needs_a_rule (net signIn : Bool) (tmp : Path) (write protect hide : List Path) (op : String)
    (s : Subject) (h : allowed (profile net signIn tmp write protect hide) op s = true) :
    (∃ r ∈ standing net signIn, r.allow = true ∧ r.about op = true ∧ r.fits s = true) ∨
      (names "file-write*" op = true ∧ ∃ q ∈ tmp :: write, (Filter.subpath q).matches s = true) := by
  obtain ⟨r, hr, ha, hb, hf⟩ : ∃ r ∈ profile net signIn tmp write protect hide,
      r.allow = true ∧ r.about op = true ∧ r.fits s = true := by
    have : after true (profile net signIn tmp write protect hide) op s =
        after false (profile net signIn tmp write protect hide) op s := by
      have hd : names "default" op = true := by simp [names]
      simp [profile, fixed, after, Rule.about, Rule.fits, hd]
    exact needs_a_rule _ op s (this ▸ h)
  rcases List.mem_append.mp hr with hr | hr
  · exact .inl ⟨r, hr, ha, hb, hf⟩
  · right
    simp only [paths, List.mem_append] at hr
    rcases hr with ((hr | hr) | hr) | hr
    · simp only [rule, List.map_cons, List.isEmpty_cons, Bool.false_eq_true, ite_false, List.mem_singleton] at hr
      subst hr
      refine ⟨by simpa [Rule.about] using hb, ?_⟩
      have hf : ((tmp :: write).map Filter.subpath).any (·.matches s) = true := hf
      simpa only [List.any_map, List.any_eq_true, Function.comp_def] using hf
    all_goals exact absurd (rule_refuses _ _ r hr) (by simp [ha])

/-- **Nothing outside the plan can be written**, but for the terminal and the
other devices of `devices`. -/
theorem only_the_plan_is_writable (net signIn : Bool) (tmp : Path) (write protect hide : List Path) (p : Path)
    (op : String) (ho : op ∈ writeOps)
    (h : allowed (profile net signIn tmp write protect hide) op (.path p) = true) :
    (∃ q ∈ tmp :: write, q <+: p) ∨ ∃ f ∈ devices, f.matches (.path p) = true := by
  have only : ∀ net signIn, ∀ op ∈ writeOps, ∀ r ∈ standing net signIn, r.allow = true → r.about op = true →
      r.filters = devices := by decide +kernel
  rcases profile_needs_a_rule _ _ _ _ _ _ _ _ h with ⟨r, hr, ha, hb, hf⟩ | ⟨_, q, hq, hm⟩
  · right
    have e := only net signIn op ho r hr ha hb
    rw [Rule.fits, e] at hf
    simpa [devices] using hf
  · exact .inl ⟨q, hq, by simpa [Filter.matches] using hm⟩

theorem take_of_prefix (a q : Path) (ha : a ≠ []) (b : a <+: q) : a = q ∨ a ∈ above q := by
  obtain ⟨t, rfl⟩ := b
  cases t with
  | nil => exact .inl (List.append_nil _).symm
  | cons x t =>
    right
    have hl : 0 < a.length := List.length_pos_iff.mpr ha
    refine List.mem_map.mpr ⟨a.length - 1, List.mem_range.mpr ?_, ?_⟩
    · simp only [List.length_append, List.length_cons]; omega
    · rw [show a.length - 1 + 1 = a.length by omega]; simp

/-- **No path of the plan can be moved out of its rule**: neither it nor any
directory above it can be renamed or removed, so a protected or hidden file
keeps its name, and what may be written cannot be swapped for a link. -/
theorem cannot_be_moved_away (net signIn : Bool) (tmp : Path) (write protect hide : List Path) (q a : Path)
    (hq : q ∈ write ++ protect ++ hide) (hn : a ≠ []) (b : a <+: q) :
    allowed (profile net signIn tmp write protect hide) "file-write-unlink" (.path a) = false := by
  have self : a = q ∨ a ∈ above q := take_of_prefix a q hn b
  have last : a ∈ kept write protect hide →
      allowed (profile net signIn tmp write protect hide) "file-write-unlink" (.path a) = false := by
    intro hk
    rw [allowed, profile, paths, ← List.append_assoc, after_append]
    cases hl : kept write protect hide with
    | nil => rw [hl] at hk; cases hk
    | cons k ks =>
      have hm : ((k :: ks).map Filter.literal).any (·.matches (.path a)) = true := by
        rw [← hl]
        exact List.any_eq_true.mpr ⟨.literal a, List.mem_map_of_mem hk, by simp [Filter.matches]⟩
      have hu : names "file-write-unlink" "file-write-unlink" = true := by simp [names]
      simp only [rule, List.map_cons, List.isEmpty_cons, Bool.false_eq_true, ite_false, after, List.foldl_cons,
        List.foldl_nil, Rule.about, Rule.fits, List.any_cons, hu, Bool.true_or, Bool.true_and, Bool.false_or]
      rw [List.map_cons, List.any_cons] at hm
      rw [hm]; rfl
  simp only [List.mem_append] at hq
  rcases hq with (hq | hq) | hq
  · refine last (List.mem_append_left _ (List.mem_append_left _ (List.mem_flatMap.mpr ⟨q, hq, ?_⟩)))
    rcases self with rfl | h
    · exact List.mem_append_right _ (by simp [hn])
    · exact List.mem_append_left _ h
  · rcases self with rfl | h
    · exact protected_is_not_writable _ _ _ _ _ _ a a _ hq (List.prefix_refl a) (by decide)
    · exact last (List.mem_append_left _ (List.mem_append_right _ (List.mem_flatMap.mpr ⟨q, hq, h⟩)))
  · rcases self with rfl | h
    · exact hidden_is_hidden _ _ _ _ _ _ a a _ hq (List.prefix_refl a) (by decide)
    · exact last (List.mem_append_right _ (List.mem_flatMap.mpr ⟨q, hq, h⟩))

/-- The ways to have another program start one outside, or to act on one that
is there: launchd, Launch Services, Apple events, and signals. -/
def outside : List String := ["job-creation", "lsopen", "appleevent-send", "mach-register", "mach-priv-host-port",
  "process-codesigning-status-set", "system-privilege", "distributed-notification-post"]

/-- The services an agent may ask, in every case; none of them starts a
program. -/
def services : List String := ["com.apple.bsd.dirhelper", "com.apple.logd", "com.apple.system.logger",
  "com.apple.system.notification_center", "com.apple.system.opendirectoryd.libinfo",
  "com.apple.system.opendirectoryd.membership", "com.apple.PowerManagement.control", "com.apple.networkd",
  "com.apple.ocspd", "com.apple.trustd", "com.apple.trustd.agent", "com.apple.TrustEvaluationAgent",
  "com.apple.SystemConfiguration.DNSConfiguration", "com.apple.SystemConfiguration.configd",
  "com.apple.SecurityServer", "com.apple.securityd.xpc"]

/-- **Nothing can be started outside the sandbox**: no operation that does so
is ever let through, only the services listed can be asked, and only
processes of the same sandbox can be signalled or looked at. -/
theorem nothing_starts_outside (net signIn : Bool) (tmp : Path) (write protect hide : List Path) (s : Subject) :
    (∀ op ∈ outside, allowed (profile net signIn tmp write protect hide) op s = false) ∧
    (allowed (profile net signIn tmp write protect hide) "mach-lookup" s = true →
      ∃ n ∈ services, (Filter.named "global-name" n).matches s = true) ∧
    (∀ op ∈ ["signal", "process-info*", "mach-priv-task-port"],
      allowed (profile net signIn tmp write protect hide) op s = false) := by
  have none_ : ∀ net signIn, ∀ op ∈ outside, names "file-write*" op = false ∧
      ∀ r ∈ standing net signIn, r.allow = true → r.about op = false := by decide +kernel
  have ask : ∀ net signIn : Bool, names "file-write*" "mach-lookup" = false ∧
      ∀ r ∈ standing net signIn, r.allow = true → r.about "mach-lookup" = true →
        r.filters.isEmpty = false ∧ r.filters.all ((services.map (Filter.named "global-name")).contains ·) = true := by
    decide +kernel
  have same : ∀ net signIn, ∀ op ∈ ["signal", "process-info*", "mach-priv-task-port"],
      names "file-write*" op = false ∧ ∀ r ∈ standing net signIn, r.allow = true → r.about op = true →
        r.filters = [.other "target same-sandbox"] := by decide +kernel
  refine ⟨fun op ho => ?_, fun h => ?_, fun op ho => ?_⟩
  · rw [Bool.eq_false_iff]; intro h
    rcases profile_needs_a_rule _ _ _ _ _ _ _ _ h with ⟨r, hr, ha, hb, _⟩ | ⟨hw, _⟩
    · rw [(none_ net signIn op ho).2 r hr ha] at hb; cases hb
    · rw [(none_ net signIn op ho).1] at hw; cases hw
  · rcases profile_needs_a_rule _ _ _ _ _ _ _ _ h with ⟨r, hr, ha, hb, hf⟩ | ⟨hw, _⟩
    · obtain ⟨hne, hall⟩ := (ask net signIn).2 r hr ha hb
      simp only [Rule.fits, hne, Bool.false_or, List.any_eq_true] at hf
      obtain ⟨f, hf, hm⟩ := hf
      obtain ⟨n, hn, rfl⟩ := List.mem_map.mp (List.contains_iff_mem.mp (List.all_eq_true.mp hall f hf))
      exact ⟨n, hn, hm⟩
    · rw [(ask net signIn).1] at hw; cases hw
  · rw [Bool.eq_false_iff]; intro h
    rcases profile_needs_a_rule _ _ _ _ _ _ _ _ h with ⟨r, hr, ha, hb, hf⟩ | ⟨hw, _⟩
    · rw [Rule.fits, (same net signIn op ho).2 r hr ha hb] at hf
      cases s <;> simp [Filter.matches] at hf
    · rw [(same net signIn op ho).1] at hw; cases hw

/-- **`--no-network` leaves none**: no address, no socket, no listening. -/
theorem no_network_means_none (signIn : Bool) (tmp : Path) (write protect hide : List Path) (s : Subject) (op : String)
    (ho : op ∈ ["network*", "network-outbound", "network-inbound", "network-bind", "system-socket"]) :
    allowed (profile false signIn tmp write protect hide) op s = false := by
  have none_ : ∀ signIn, ∀ op ∈ ["network*", "network-outbound", "network-inbound", "network-bind", "system-socket"],
      names "file-write*" op = false ∧ ∀ r ∈ standing false signIn, r.allow = true → r.about op = false := by
    decide +kernel
  rw [Bool.eq_false_iff]; intro h
  rcases profile_needs_a_rule _ _ _ _ _ _ _ _ h with ⟨r, hr, ha, hb, _⟩ | ⟨hw, _⟩
  · rw [(none_ signIn op ho).2 r hr ha] at hb; cases hb
  · rw [(none_ signIn op ho).1] at hw; cases hw

/-- The rules about connecting to something, with the network open. -/
def everything : Rule := ⟨false, ["default"], []⟩
def open_ : Rule := ⟨true, ["network*", "system-socket"], []⟩
def noSocket : Rule := ⟨false, ["network-outbound"], [.sockets]⟩
def twoSockets : Rule := ⟨true, ["network-outbound"],
  [.literal ["private", "var", "run", "mDNSResponder"], .literal ["private", "var", "run", "syslog"]]⟩

/-- **No other program's socket can be reached**, with the network open: not
an ssh-agent's, not Docker's, not tmux's. -/
theorem sockets_are_out_of_reach (net signIn : Bool) (tmp : Path) (write protect hide : List Path) (p : Path)
    (h : allowed (profile net signIn tmp write protect hide) "network-outbound" (.socket p) = true) :
    p = ["private", "var", "run", "mDNSResponder"] ∨ p = ["private", "var", "run", "syslog"] := by
  cases net with
  | false => rw [no_network_means_none signIn tmp write protect hide _ _ (by simp)] at h; cases h
  | true =>
    have rest : ∀ signIn : Bool, ((fixed ++ (network ++ (if signIn then keychain else []))).filter
        (·.about "network-outbound")) = [everything, open_, noSocket, twoSockets] := by decide +kernel
    have plan : (paths tmp write protect hide).filter (·.about "network-outbound") = [] := by
      refine List.filter_eq_nil_iff.mpr fun r hr => ?_
      have no : ∀ ops ∈ [["file-write*"], ["file-read*", "file-write*"], ["file-write-unlink"]],
          (List.any ops (names · "network-outbound")) = false := by decide +kernel
      have of : ∀ allow ops l, ops ∈ [["file-write*"], ["file-read*", "file-write*"], ["file-write-unlink"]] →
          r ∈ rule allow ops l → ¬r.about "network-outbound" = true := by
        intro allow ops l ho hr
        unfold rule at hr
        split at hr
        · cases hr
        · rw [List.mem_singleton.mp hr, Rule.about, no ops ho]; exact Bool.false_ne_true
      simp only [paths, List.mem_append] at hr
      rcases hr with ((hr | hr) | hr) | hr <;> exact of _ _ _ (by simp) hr
    rw [allowed, after_about, profile, List.filter_append, plan, List.append_nil] at h
    simp only [ite_true] at h
    rw [rest signIn] at h
    have about : everything.about "network-outbound" = true ∧ open_.about "network-outbound" = true ∧
        noSocket.about "network-outbound" = true ∧ twoSockets.about "network-outbound" = true := by decide +kernel
    obtain ⟨a1, a2, a3, a4⟩ := about
    have f3 : noSocket.fits (.socket p) = true := rfl
    have f0 : noSocket.allow = false := rfl
    simp only [after, List.foldl_cons, List.foldl_nil, a1, a2, a3, a4, f3, f0, Bool.true_and, ite_true] at h
    split at h
    · next hf =>
      have hf : (decide (["private", "var", "run", "mDNSResponder"] = p) ||
        (decide (["private", "var", "run", "syslog"] = p) || false)) = true := hf
      simp only [Bool.or_false, Bool.or_eq_true, decide_eq_true_eq] at hf
      exact hf.imp Eq.symm Eq.symm
    · cases h

/-- **Both systems grant the same plan**: what a path of the disk may be used
for is what the mounts of bubblewrap leave of it. Apart are the temporary
folder, which each system has its own of, and the devices. -/
theorem both_systems_agree (net signIn : Bool) (tmp : Path) (write protect hide : List Path) (p : Path)
    (ht : tmp.isPrefixOf p = false) (hd : ∀ f ∈ devices, f.matches (.path p) = false) :
    let mac op := allowed (profile net signIn tmp write protect hide) op (.path p)
    let linux := access (plan write protect hide) p
    mac "file-read-data" = decide (linux ≠ .none) ∧ mac "file-write-data" = decide (linux = .write) := by
  have r1 : ∀ net signIn, (standing net signIn).filter (·.about "file-read-data") =
      [⟨false, ["default"], []⟩, ⟨true, ["file-read*"], []⟩] := by decide +kernel
  have w1 : ∀ net signIn, (standing net signIn).filter (·.about "file-write-data") =
      [⟨false, ["default"], []⟩, ⟨true, ["file-write*", "file-ioctl"], devices⟩] := by decide +kernel
  have facts : names "default" "file-read-data" = true ∧ names "file-read*" "file-read-data" = true ∧
      names "file-write*" "file-read-data" = false ∧ names "file-write-unlink" "file-read-data" = false ∧
      names "default" "file-write-data" = true ∧ names "file-write*" "file-write-data" = true ∧
      names "file-write-unlink" "file-write-data" = false := by decide +kernel
  obtain ⟨f1, f2, f3, f4, f5, f6, f7⟩ := facts
  have skip : ∀ start allow ops l op, ops.any (names · op) = false →
      after start (rule allow ops l) op (.path p) = start := by
    intro start allow ops l op h
    unfold rule; split
    · rfl
    · simp only [after, List.foldl_cons, List.foldl_nil, Rule.about, h, Bool.false_and, Bool.false_eq_true, ite_false]
  have hdev : devices.any (·.matches (.path p)) = false := by
    rw [Bool.eq_false_iff]; intro h
    obtain ⟨f, hf, hm⟩ := List.any_eq_true.mp h
    rw [hd f hf] at hm; cases hm
  have hcov : covers (tmp :: write) p = covers write p := by simp [covers, ht]
  have hs : ∀ op, after true (profile net signIn tmp write protect hide) op (.path p) =
      after (after true (standing net signIn) op (.path p)) (paths tmp write protect hide) op (.path p) :=
    fun op => after_append _ _ _ _ _
  refine ⟨?_, ?_⟩
  · show after true _ _ _ = _
    rw [hs, after_about (standing net signIn), r1, paths, after_append, after_append, after_append,
      skip _ _ ["file-write-unlink"] _ _ (by simp [f4]), after_rule _ _ _ _ _ _ (by simp [f2]),
      skip _ _ _ _ _ (by simp [f3]), skip _ _ _ _ _ (by simp [f3]), access_plan]
    simp only [after, List.foldl_cons, List.foldl_nil, Rule.about, Rule.fits, List.any_cons, List.any_nil, f1, f2,
      List.isEmpty_nil, Bool.or_false, Bool.and_self, ite_true]
    cases covers hide p <;> cases covers protect p <;> cases covers write p <;> decide
  · show after true _ _ _ = _
    rw [hs, after_about (standing net signIn), w1, paths, after_append, after_append, after_append,
      skip _ _ ["file-write-unlink"] _ _ (by simp [f7]), after_rule _ _ _ _ _ _ (by simp [f6]),
      after_rule _ _ _ _ _ _ (by simp [f6]), after_rule _ _ _ _ _ _ (by simp [f6]), access_plan, hcov]
    simp only [after, List.foldl_cons, List.foldl_nil, Rule.about, Rule.fits, List.any_cons, List.any_nil, f5, f6,
      List.isEmpty_nil, Bool.or_false, Bool.true_or, Bool.and_self, ite_true, hdev]
    cases covers hide p <;> cases covers protect p <;> cases covers write p <;> decide

end Dotfiles.Profile
