{-# OPTIONS --safe --without-K #-}
-- SPDX-License-Identifier: MPL-2.0
--
-- Bisimulation invariance and persistence for the basic modal language.
--
-- SCOPE.  This is a proof about a mathematical MODEL: Kripke models and the
-- formula language that server/kripke/Kripke.jl implements (top, atom, not,
-- and, or, box, diamond).  It is NOT a proof of the Julia code: nothing here
-- relates `sat`, `quotient` or any other Julia function to these definitions.
-- No PWG- grade is claimed: there is no Rocq or Lean recheck and no receipt.
--
-- Self-contained: no library, no postulates, --safe --without-K.
-- Design: docs/kripke-store-design.adoc, section 7 (Theorems 1 and 4).

module KripkeInvariance (Atom : Set) where

data ⊥ : Set where

record ⊤ : Set where
  constructor tt

record _×_ (A B : Set) : Set where
  constructor _&_
  field
    fst : A
    snd : B
open _×_

data _⊎_ (A B : Set) : Set where
  inl : A → A ⊎ B
  inr : B → A ⊎ B

record Σ (A : Set) (B : A → Set) : Set where
  constructor ex
  field
    wit : A
    prf : B wit
open Σ

data Formula : Set where
  top  : Formula
  atom : Atom → Formula
  not  : Formula → Formula
  and  : Formula → Formula → Formula
  or   : Formula → Formula → Formula
  box  : Formula → Formula
  dia  : Formula → Formula

record Model : Set₁ where
  field
    W : Set
    R : W → W → Set
    V : Atom → W → Set
open Model

-- Satisfaction.
sat : (M : Model) → W M → Formula → Set
sat M w top       = ⊤
sat M w (atom p)  = V M p w
sat M w (not φ)   = sat M w φ → ⊥
sat M w (and φ ψ) = sat M w φ × sat M w ψ
sat M w (or φ ψ)  = sat M w φ ⊎ sat M w ψ
sat M w (box φ)   = (v : W M) → R M w v → sat M v φ
sat M w (dia φ)   = Σ (W M) (λ v → R M w v × sat M v φ)

-- A bisimulation between two models.
record Bisimulation (M N : Model) : Set₁ where
  field
    Z      : W M → W N → Set
    atoms→ : ∀ {w w'} p → Z w w' → V M p w → V N p w'
    atoms← : ∀ {w w'} p → Z w w' → V N p w' → V M p w
    forth  : ∀ {w w' v} → Z w w' → R M w v →
             Σ (W N) (λ v' → R N w' v' × Z v v')
    back   : ∀ {w w' v'} → Z w w' → R N w' v' →
             Σ (W M) (λ v → R M w v × Z v v')

-- Theorem 1 (invariance): bisimilar worlds satisfy the same formulas.
module Invariance {M N : Model} (B : Bisimulation M N) where
  open Bisimulation B

  to   : ∀ φ {w w'} → Z w w' → sat M w φ → sat N w' φ
  from : ∀ φ {w w'} → Z w w' → sat N w' φ → sat M w φ

  to top       z h         = tt
  to (atom p)  z h         = atoms→ p z h
  to (not φ)   z h         = λ k → h (from φ z k)
  to (and φ ψ) z (a & b)   = to φ z a & to ψ z b
  to (or φ ψ)  z (inl a)   = inl (to φ z a)
  to (or φ ψ)  z (inr b)   = inr (to ψ z b)
  to (box φ)   z h         = λ v' r' →
    to φ (snd (prf (back z r'))) (h (wit (back z r')) (fst (prf (back z r'))))
  to (dia φ)   z (ex v (r & s)) =
    ex (wit (forth z r)) (fst (prf (forth z r)) & to φ (snd (prf (forth z r))) s)

  from top       z h       = tt
  from (atom p)  z h       = atoms← p z h
  from (not φ)   z h       = λ k → h (to φ z k)
  from (and φ ψ) z (a & b) = from φ z a & from ψ z b
  from (or φ ψ)  z (inl a) = inl (from φ z a)
  from (or φ ψ)  z (inr b) = inr (from ψ z b)
  from (box φ)   z h       = λ v r →
    from φ (snd (prf (forth z r))) (h (wit (forth z r)) (fst (prf (forth z r))))
  from (dia φ)   z (ex v' (r' & s)) =
    ex (wit (back z r')) (fst (prf (back z r')) & from φ (snd (prf (back z r'))) s)

  invariance : ∀ φ {w w'} → Z w w' →
               (sat M w φ → sat N w' φ) × (sat N w' φ → sat M w φ)
  invariance φ z = to φ z & from φ z

-- Theorem 4 (persistence).  On a transitive model with a persistent
-- valuation, every formula built from top, atoms, and, or, and a box of ANY
-- formula is persistent.  (Slightly stronger than the design document, which
-- asks the body of the box to be in the fragment too.)
data Positive : Formula → Set where
  ptop  : Positive top
  patom : ∀ p → Positive (atom p)
  pand  : ∀ {φ ψ} → Positive φ → Positive ψ → Positive (and φ ψ)
  por   : ∀ {φ ψ} → Positive φ → Positive ψ → Positive (or φ ψ)
  pbox  : ∀ φ → Positive (box φ)

module Persistence (M : Model)
  (trans : ∀ {u v w} → R M u v → R M v w → R M u w)
  (pers  : ∀ {u v} p → V M p u → R M u v → V M p v) where

  persistence : ∀ {φ} → Positive φ → ∀ {w v} → R M w v → sat M w φ → sat M v φ
  persistence ptop       r h       = tt
  persistence (patom p)  r h       = pers p h r
  persistence (pand a b) r (x & y) = persistence a r x & persistence b r y
  persistence (por a b)  r (inl x) = inl (persistence a r x)
  persistence (por a b)  r (inr y) = inr (persistence b r y)
  persistence (pbox φ)   r h       = λ u s → h u (trans r s)

-- Corollary (the store's quotient).  Stated WITHOUT quotient types (no
-- --cubical): the quotient is presented as a SETOID.  It is given by a
-- relation ≈ on the worlds of M that is (a) an equivalence and (b) itself a
-- bisimulation from M to M.  The quotient model Q keeps the carrier of M and
-- saturates edges and valuation under ≈; two worlds of Q are "the same
-- class" exactly when they are ≈-related.  The quotient map is the identity
-- on carriers, and the theorem is that ≈ is a bisimulation from M to Q.
--
-- NOT covered here: that the classes computed by `bisimulation_classes` in
-- Kripke.jl form such a ≈ (that is a claim about the Julia code), and that
-- the largest bisimulation on a model is an equivalence.
module Quotient (M : Model) (E : Bisimulation M M)
  (let _≈_ = Bisimulation.Z E)
  (refl  : ∀ {w} → w ≈ w)
  (sym   : ∀ {u v} → u ≈ v → v ≈ u)
  (trans : ∀ {u v w} → u ≈ v → v ≈ w → u ≈ w) where

  private module E = Bisimulation E

  Q : Model
  W Q     = W M
  R Q u v = Σ (W M) (λ a → Σ (W M) (λ b → (u ≈ a) × (R M a b × (b ≈ v))))
  V Q p u = Σ (W M) (λ a → (u ≈ a) × V M p a)

  quotient-map : Bisimulation M Q
  Bisimulation.Z      quotient-map = _≈_
  Bisimulation.atoms→ quotient-map {w} p z h = ex w (sym z & h)
  Bisimulation.atoms← quotient-map p z (ex a (e & h)) = E.atoms← p (trans z e) h
  Bisimulation.forth  quotient-map {w} {w'} {v} z r =
    ex v (ex w (ex v (sym z & (r & refl))) & refl)
  Bisimulation.back   quotient-map z (ex a (ex b (e₁ & (r & e₂)))) =
    ex (wit k) (fst (prf k) & trans (snd (prf k)) e₂)
    where k = E.back (trans z e₁) r

  -- Every query has the same answer on M at w and on the quotient at the
  -- class of w.
  quotient-sound : ∀ φ w → (sat M w φ → sat Q w φ) × (sat Q w φ → sat M w φ)
  quotient-sound φ w = Invariance.invariance quotient-map φ refl

  -- Answers on the quotient do not depend on the representative.
  class-independent : ∀ φ {u v} → u ≈ v →
                      (sat Q u φ → sat Q v φ) × (sat Q v φ → sat Q u φ)
  class-independent φ {u} {v} e =
    (λ h → fst (quotient-sound φ v) (Invariance.to E φ e (snd (quotient-sound φ u) h)))
    & (λ h → fst (quotient-sound φ u) (Invariance.from E φ e (snd (quotient-sound φ v) h)))
