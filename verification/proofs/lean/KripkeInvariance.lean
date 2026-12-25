-- SPDX-License-Identifier: MPL-2.0
--
-- Lean 4 recheck (core only, no Mathlib) of two statements proved in
-- ../agda/KripkeInvariance.agda: `invariance` and `quotient-sound`.
--
-- SCOPE.  A proof about a mathematical MODEL (Kripke models and the formula
-- language of server/kripke/Kripke.jl), NOT a proof of the Julia code.
-- No PWG- grade is claimed.
--
-- Differences from the Agda source, stated so "same statement" can be judged:
-- satisfaction, R, V and Z are Prop-valued here (Set-valued in Agda), and a
-- pair of implications is written as an Iff.  Persistence and
-- class-independence are not rechecked here.

namespace KripkeInvariance

inductive Formula (Atom : Type) where
  | top  : Formula Atom
  | atom : Atom → Formula Atom
  | not  : Formula Atom → Formula Atom
  | and  : Formula Atom → Formula Atom → Formula Atom
  | or   : Formula Atom → Formula Atom → Formula Atom
  | box  : Formula Atom → Formula Atom
  | dia  : Formula Atom → Formula Atom

structure Model (Atom : Type) where
  W : Type
  R : W → W → Prop
  V : Atom → W → Prop

variable {Atom : Type}

def sat (M : Model Atom) : M.W → Formula Atom → Prop
  | _, .top     => True
  | w, .atom p  => M.V p w
  | w, .not φ   => ¬ sat M w φ
  | w, .and φ ψ => sat M w φ ∧ sat M w ψ
  | w, .or φ ψ  => sat M w φ ∨ sat M w ψ
  | w, .box φ   => ∀ v, M.R w v → sat M v φ
  | w, .dia φ   => ∃ v, M.R w v ∧ sat M v φ

structure Bisimulation (M N : Model Atom) where
  Z : M.W → N.W → Prop
  atoms_to   : ∀ {w w'} p, Z w w' → M.V p w → N.V p w'
  atoms_from : ∀ {w w'} p, Z w w' → N.V p w' → M.V p w
  forth : ∀ {w w' v}, Z w w' → M.R w v → ∃ v', N.R w' v' ∧ Z v v'
  back  : ∀ {w w' v'}, Z w w' → N.R w' v' → ∃ v, M.R w v ∧ Z v v'

/-- Theorem 1: bisimilar worlds satisfy the same formulas. -/
theorem invariance {M N : Model Atom} (B : Bisimulation M N) (φ : Formula Atom) :
    ∀ {w : M.W} {w' : N.W}, B.Z w w' → (sat M w φ ↔ sat N w' φ) := by
  induction φ with
  | top => intro w w' _; exact ⟨fun _ => True.intro, fun _ => True.intro⟩
  | atom p => intro w w' z; exact ⟨B.atoms_to p z, B.atoms_from p z⟩
  | not φ ih =>
    intro w w' z
    exact ⟨fun (h : ¬ sat M w φ) (k : sat N w' φ) => h ((ih z).mpr k),
           fun (h : ¬ sat N w' φ) (k : sat M w φ) => h ((ih z).mp k)⟩
  | and φ ψ ih₁ ih₂ =>
    intro w w' z
    exact ⟨fun (h : sat M w φ ∧ sat M w ψ) => And.intro ((ih₁ z).mp h.1) ((ih₂ z).mp h.2),
           fun (h : sat N w' φ ∧ sat N w' ψ) => And.intro ((ih₁ z).mpr h.1) ((ih₂ z).mpr h.2)⟩
  | or φ ψ ih₁ ih₂ =>
    intro w w' z
    exact ⟨fun (h : sat M w φ ∨ sat M w ψ) =>
             h.elim (fun a => Or.inl ((ih₁ z).mp a)) (fun b => Or.inr ((ih₂ z).mp b)),
           fun (h : sat N w' φ ∨ sat N w' ψ) =>
             h.elim (fun a => Or.inl ((ih₁ z).mpr a)) (fun b => Or.inr ((ih₂ z).mpr b))⟩
  | box φ ih =>
    intro w w' z
    exact ⟨fun (h : ∀ v, M.R w v → sat M v φ) (v' : N.W) (r' : N.R w' v') =>
             (B.back z r').elim (fun v hv => (ih hv.2).mp (h v hv.1)),
           fun (h : ∀ v', N.R w' v' → sat N v' φ) (v : M.W) (r : M.R w v) =>
             (B.forth z r).elim (fun v' hv => (ih hv.2).mpr (h v' hv.1))⟩
  | dia φ ih =>
    intro w w' z
    exact ⟨fun (h : ∃ v, M.R w v ∧ sat M v φ) =>
             h.elim (fun v hv => (B.forth z hv.1).elim
               (fun v' hv' => Exists.intro v' (And.intro hv'.1 ((ih hv'.2).mp hv.2)))),
           fun (h : ∃ v', N.R w' v' ∧ sat N v' φ) =>
             h.elim (fun v' hv => (B.back z hv.1).elim
               (fun v hv' => Exists.intro v (And.intro hv'.1 ((ih hv'.2).mpr hv.2))))⟩

/-- The quotient as a setoid: same carrier, edges and valuation saturated
under the given relation `E`. -/
def Q (M : Model Atom) (E : M.W → M.W → Prop) : Model Atom where
  W := M.W
  R := fun u v => ∃ a b, E u a ∧ M.R a b ∧ E b v
  V := fun p u => ∃ a, E u a ∧ M.V p a

/-- The quotient map (identity on carriers) is a bisimulation, when `E` is an
equivalence that is itself a bisimulation on `M`. -/
def quotientMap (M : Model Atom) (E : Bisimulation M M)
    (refl : ∀ {w}, E.Z w w) (sym : ∀ {u v}, E.Z u v → E.Z v u)
    (trans : ∀ {u v w}, E.Z u v → E.Z v w → E.Z u w) :
    Bisimulation M (Q M E.Z) where
  Z := E.Z
  atoms_to := fun {w _} _ z h => Exists.intro w (And.intro (sym z) h)
  atoms_from := fun p z h => h.elim (fun _ ha => E.atoms_from p (trans z ha.1) ha.2)
  forth := fun {w _ v} z r =>
    Exists.intro v (And.intro
      (Exists.intro w (Exists.intro v (And.intro (sym z) (And.intro r refl)))) refl)
  back := fun z h =>
    h.elim (fun _ hb => hb.elim (fun _ hab =>
      (E.back (trans z hab.1) hab.2.1).elim (fun v hv =>
        Exists.intro v (And.intro hv.1 (trans hv.2 hab.2.2)))))

/-- Corollary: every formula has the same answer on `M` and on its quotient. -/
theorem quotient_sound (M : Model Atom) (E : Bisimulation M M)
    (refl : ∀ {w}, E.Z w w) (sym : ∀ {u v}, E.Z u v → E.Z v u)
    (trans : ∀ {u v w}, E.Z u v → E.Z v w → E.Z u w)
    (φ : Formula Atom) (w : M.W) :
    sat M w φ ↔ sat (Q M E.Z) w φ :=
  invariance (quotientMap M E refl sym trans) φ (w := w) (w' := w) refl

end KripkeInvariance

#print axioms KripkeInvariance.invariance
#print axioms KripkeInvariance.quotient_sound
