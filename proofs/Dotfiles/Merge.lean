/-
  SPDX-License-Identifier: Apache-2.0 OR MIT
  Copyright (c) 2015-2026 Sebastien Rousseau
-/

/-!
# Settings laid over settings

`merge` of `plugins/theme/libexec/sync-ai-cli-themes.py`, which puts the theme into
the settings files of AI tools that are the user's own.
-/

namespace Dotfiles.Merge

mutual
/-- JSON, as far as it matters here: an object, or anything else. -/
inductive Json
  | leaf (text : String)
  | object (fields : Fields)
/-- The fields of an object. -/
inductive Fields
  | nil
  | cons (key : String) (value : Json) (rest : Fields)
end

deriving instance Repr for Json, Fields

def get : Fields → String → Option Json
  | .nil, _ => none
  | .cons k v rest, key => if k = key then some v else get rest key

/-- Set a key where it is, else at the end. -/
def set : Fields → String → Json → Fields
  | .nil, key, value => .cons key value .nil
  | .cons k v rest, key, value =>
    if k = key then .cons k value rest else .cons k v (set rest key value)

mutual
/-- `merge(target, incoming)`. -/
def merge (target : Fields) : Fields → Fields
  | .nil => target
  | .cons k v rest => merge (set target k (into (get target k) v)) rest
/-- What a key becomes: two objects are merged, else the new one is it. -/
def into (old : Option Json) : Json → Json
  | .leaf t => .leaf t
  | .object fields => match old with
    | some (.object mine) => .object (merge mine fields)
    | _ => .object fields
end

/-- A JSON object has each key once. -/
def distinct : Fields → Prop
  | .nil => True
  | .cons k _ rest => get rest k = none ∧ distinct rest

theorem get_set (f : Fields) (k key : String) (v : Json) :
    get (set f k v) key = if k = key then some v else get f key := by
  match f with
  | .nil => rfl
  | .cons k' v' rest =>
    unfold set
    by_cases h : k' = k
    · subst h; by_cases g : k' = key <;> simp [get, g]
    · simp only [h, ite_false, get, get_set rest k key v]
      by_cases g : k = key
      · subst g; simp [h]
      · simp [g]

/-- **Every setting the patch does not name is as it was.** -/
theorem others_are_untouched (patch target : Fields) (key : String) (h : get patch key = none) :
    get (merge target patch) key = get target key := by
  match patch with
  | .nil => rw [merge]
  | .cons k v rest =>
    have hk : k ≠ key := by intro e; simp [get, e] at h
    have hr : get rest key = none := by simpa [get, hk] using h
    rw [merge, others_are_untouched rest _ key hr, get_set]; simp [hk]

/-- What a key of the patch becomes is what `into` says, and nothing else. -/
theorem patch_is_applied (patch target : Fields) (key : String) (v : Json)
    (d : distinct patch) (h : get patch key = some v) :
    get (merge target patch) key = some (into (get target key) v) := by
  match patch with
  | .nil => simp [get] at h
  | .cons k v' rest =>
    rw [merge]
    by_cases e : k = key
    · subst e
      simp [get] at h; subst h
      rw [others_are_untouched rest _ k d.1, get_set]; simp
    · rw [patch_is_applied rest _ key v d.2 (by simpa [get, e] using h), get_set]; simp [e]

/-- The value at the end of a path of keys. -/
def at_ : Json → List String → Option Json
  | j, [] => some j
  | .leaf _, _ :: _ => none
  | .object f, k :: ks => match get f k with
    | some j => at_ j ks
    | none => none

/-- **A setting in an object the patch also has stays**, however deep: what
the patch does not name under it is the user's still. -/
theorem nested_others_are_untouched (mine patch : Fields) (k key : String) (inner new : Fields)
    (d : distinct patch) (hp : get patch k = some (.object new))
    (hm : get mine k = some (.object inner)) (h : get new key = none) :
    at_ (.object (merge mine patch)) [k, key] = at_ (.object mine) [k, key] := by
  simp only [at_, patch_is_applied patch mine k _ d hp, hm, into, others_are_untouched new inner key h]

/-! ## What it costs -/

mutual
/-- The keys of the patch, at every depth. -/
def size : Fields → Nat
  | .nil => 0
  | .cons _ v rest => 1 + sizeOf_ v + size rest
def sizeOf_ : Json → Nat
  | .leaf _ => 0
  | .object f => size f
end

mutual
/-- How many keys `merge` looks at. -/
def steps (target : Fields) : Fields → Nat
  | .nil => 0
  | .cons k v rest => 1 + stepsInto (get target k) v + steps (set target k (into (get target k) v)) rest
def stepsInto (old : Option Json) : Json → Nat
  | .leaf _ => 0
  | .object f => match old with
    | some (.object mine) => steps mine f
    | _ => 0
end

mutual
/-- **A merge looks at no more keys than the patch has**, however large the
user's file is. -/
theorem merge_is_linear (patch target : Fields) : steps target patch ≤ size patch := by
  match patch with
  | .nil => simp [steps, size]
  | .cons k v rest =>
    have := merge_is_linear rest (set target k (into (get target k) v))
    have := into_is_linear v (get target k)
    simp only [steps, size]; omega
theorem into_is_linear (v : Json) (old : Option Json) : stepsInto old v ≤ sizeOf_ v := by
  match v with
  | .leaf _ => simp [stepsInto]
  | .object f =>
    unfold stepsInto sizeOf_
    split
    · exact merge_is_linear f _
    · exact Nat.zero_le _
end

end Dotfiles.Merge
