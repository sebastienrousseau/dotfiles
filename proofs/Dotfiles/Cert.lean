/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Signing and removing an SSH certificate

`cert_signer`, `cmd_issue` and `cmd_revoke` of `plugins/secret/libexec/ssh-cert.sh`:
`dot secret cert new` and `dot secret cert remove`. What `step` and
`ssh-keygen` do is theirs: `works` says whether they reported success.
-/

namespace Dotfiles.Cert

structure World where
  /-- `SSH_CERT_CA_URL` names a CA -/
  url : Bool
  /-- `step` is installed -/
  step : Bool
  /-- there is a CA key in `~/.ssh` -/
  caKey : Bool
  /-- there is an SSH key to sign -/
  key : Bool
  /-- there is a certificate -/
  cert : Bool
  /-- `step` or `ssh-keygen` succeeds -/
  works : Bool
  deriving DecidableEq, Repr

inductive Signer
  | step | noStep | local | none
  deriving DecidableEq, Repr

def signer (w : World) : Signer :=
  if w.url then (if w.step then .step else .noStep) else if w.caKey then .local else .none

/-- Who was asked to sign, if anybody. -/
def signedBy (w : World) : Signer :=
  if w.key then (match signer w with | .step => .step | .local => .local | _ => .none) else .none

/-- `dot secret cert new` succeeds. -/
def issued (w : World) : Bool := signedBy w ≠ .none && w.works

/-- The CA was asked to revoke. -/
def asked (w : World) : Bool := w.cert && w.url && w.step

/-- `dot secret cert remove` succeeds. -/
def removed (w : World) : Bool := !w.cert || !w.url || (w.step && w.works)

/-- A CA that is named is never replaced by the key in `~/.ssh`. Until 0.2.581
it was, without a word, when `step` was not installed. -/
theorem a_named_ca_is_not_replaced (w : World) (h : w.url = true) : signedBy w ≠ .local := by
  unfold signedBy signer
  cases w.key <;> cases w.step <;> simp [h]

/-- A new certificate is only reported when somebody signed it. -/
theorem issued_means_signed (w : World) (h : issued w = true) :
    w.key = true ∧ (signedBy w = .step ∨ signedBy w = .local) ∧ w.works = true := by
  revert h
  unfold issued signedBy signer
  cases w.key <;> cases w.url <;> cases w.step <;> cases w.caKey <;> simp

/-- When the removal of a certificate is reported as a success and a CA is
named, that CA was asked and said yes: nobody accepts it any more. Until
0.2.581 a CA that refused, or could not be asked, was passed over. -/
theorem removed_means_revoked (w : World) (h : removed w = true) (hc : w.cert = true)
    (hu : w.url = true) : asked w = true ∧ w.works = true := by
  simp_all [removed, asked]

/-- Without a certificate no CA is asked, and it is no failure. -/
theorem nothing_to_remove (w : World) (h : w.cert = false) : removed w = true ∧ asked w = false := by
  simp [removed, asked, h]

end Dotfiles.Cert
