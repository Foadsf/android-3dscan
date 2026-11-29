/-!
# ScannerMath.Field

A minimal, dependency-free ordered-field interface and the scalar algebra the rest of the
development needs.  Every axiom of `OrderedField` is satisfied by the real numbers (and by the
rationals), so all theorems proven over a generic `[OrderedField F]` specialise to `Float`-free
mathematical reals.  Nothing here uses Mathlib.
-/

namespace ScannerMath

class FZero (F : Type) where
  zero : F

class FOne (F : Type) where
  one : F

instance {F : Type} [FZero F] : OfNat F 0 := ⟨FZero.zero⟩
instance {F : Type} [FOne F] : OfNat F 1 := ⟨FOne.one⟩

/-- Axioms of an ordered field, listed explicitly.  Division is only constrained away from `0`. -/
class OrderedField (F : Type) extends
    FZero F, FOne F, Add F, Sub F, Mul F, Div F, Neg F, LE F, LT F where
  -- additive abelian group
  add_assoc      : ∀ a b c : F, (a + b) + c = a + (b + c)
  add_comm       : ∀ a b : F, a + b = b + a
  add_zero       : ∀ a : F, a + 0 = a
  add_neg_self   : ∀ a : F, a + (-a) = 0
  sub_eq_add_neg : ∀ a b : F, a - b = a + (-b)
  -- commutative ring structure
  mul_assoc      : ∀ a b c : F, (a * b) * c = a * (b * c)
  mul_comm       : ∀ a b : F, a * b = b * a
  mul_one        : ∀ a : F, a * 1 = a
  left_distrib   : ∀ a b c : F, a * (b + c) = a * b + a * c
  zero_ne_one    : (0 : F) ≠ 1
  -- division (only meaningful for non-zero denominators)
  div_mul_cancel : ∀ a b : F, b ≠ 0 → (a / b) * b = a
  mul_div_assoc  : ∀ a b c : F, c ≠ 0 → (a * b) / c = a * (b / c)
  div_self       : ∀ a : F, a ≠ 0 → a / a = 1
  -- order
  le_refl        : ∀ a : F, a ≤ a
  le_trans       : ∀ {a b c : F}, a ≤ b → b ≤ c → a ≤ c
  le_of_lt       : ∀ {a b : F}, a < b → a ≤ b
  lt_of_lt_of_le : ∀ {a b c : F}, a < b → b ≤ c → a < c
  lt_of_le_of_lt : ∀ {a b c : F}, a ≤ b → b < c → a < c
  lt_trichotomy  : ∀ a b : F, a < b ∨ a = b ∨ b < a
  ne_of_gt       : ∀ {a b : F}, a < b → b ≠ a
  zero_lt_one    : (0 : F) < 1
  neg_pos_of_neg : ∀ {a : F}, a < 0 → 0 < -a
  -- compatibility of order with the operations
  add_le_add_left  : ∀ {a b : F}, a ≤ b → ∀ c : F, c + a ≤ c + b
  add_le_add_right : ∀ {a b : F}, a ≤ b → ∀ c : F, a + c ≤ b + c
  mul_le_mul_of_nonneg_left  : ∀ {a b c : F}, 0 ≤ c → a ≤ b → c * a ≤ c * b
  mul_le_mul_of_nonneg_right : ∀ {a b c : F}, 0 ≤ c → a ≤ b → a * c ≤ b * c
  mul_pos : ∀ {a b : F}, 0 < a → 0 < b → 0 < a * b
  div_pos : ∀ {a b : F}, 0 < a → 0 < b → 0 < a / b
  div_le_div_of_nonneg_right : ∀ {a b c : F}, 0 < c → a ≤ b → a / c ≤ b / c
  div_le_div_of_pos_left     : ∀ {a b c : F}, 0 < a → 0 < b → b ≤ c → a / c ≤ a / b

instance {F : Type} [OrderedField F] : OfNat F 2 := ⟨1 + 1⟩

namespace Fld

variable {F : Type} [OrderedField F]

theorem add_assoc (a b c : F) : a + b + c = a + (b + c) := OrderedField.add_assoc a b c
theorem add_comm (a b : F) : a + b = b + a := OrderedField.add_comm a b
theorem add_zero (a : F) : a + 0 = a := OrderedField.add_zero a
theorem mul_assoc (a b c : F) : a * b * c = a * (b * c) := OrderedField.mul_assoc a b c
theorem mul_comm (a b : F) : a * b = b * a := OrderedField.mul_comm a b
theorem mul_one (a : F) : a * 1 = a := OrderedField.mul_one a
theorem left_distrib (a b c : F) : a * (b + c) = a * b + a * c := OrderedField.left_distrib a b c
theorem add_neg_self (a : F) : a + -a = 0 := OrderedField.add_neg_self a
theorem sub_eq_add_neg (a b : F) : a - b = a + -b := OrderedField.sub_eq_add_neg a b

theorem zero_add (a : F) : 0 + a = a := (add_comm 0 a).trans (add_zero a)

theorem neg_add_self (a : F) : -a + a = 0 := (add_comm (-a) a).trans (add_neg_self a)

theorem sub_self (a : F) : a - a = 0 := (sub_eq_add_neg a a).trans (add_neg_self a)

theorem one_mul (a : F) : 1 * a = a := (mul_comm 1 a).trans (mul_one a)

theorem right_distrib (a b c : F) : (a + b) * c = a * c + b * c :=
  calc (a + b) * c = c * (a + b) := mul_comm _ _
    _ = c * a + c * b := left_distrib c a b
    _ = a * c + b * c := by rw [mul_comm c a, mul_comm c b]

theorem mul_left_comm (a b c : F) : a * (b * c) = b * (a * c) :=
  calc a * (b * c) = a * b * c := (mul_assoc a b c).symm
    _ = b * a * c := by rw [mul_comm a b]
    _ = b * (a * c) := mul_assoc b a c

theorem add_left_cancel {a b c : F} (h : a + b = a + c) : b = c :=
  calc b = 0 + b := (zero_add b).symm
    _ = (-a + a) + b := by rw [neg_add_self]
    _ = -a + (a + b) := add_assoc (-a) a b
    _ = -a + (a + c) := by rw [h]
    _ = (-a + a) + c := (add_assoc (-a) a c).symm
    _ = 0 + c := by rw [neg_add_self]
    _ = c := zero_add c

theorem eq_neg_of_add_eq_zero {a b : F} (h : a + b = 0) : a = -b :=
  add_left_cancel (a := b)
    (calc b + a = a + b := add_comm b a
      _ = 0 := h
      _ = b + -b := (add_neg_self b).symm)

theorem neg_neg (a : F) : -(-a) = a :=
  (eq_neg_of_add_eq_zero (add_neg_self a)).symm

theorem add_add_add_comm (a b c d : F) : (a + b) + (c + d) = (a + c) + (b + d) :=
  calc (a + b) + (c + d) = a + (b + (c + d)) := add_assoc a b (c + d)
    _ = a + ((b + c) + d) := by rw [← add_assoc b c d]
    _ = a + ((c + b) + d) := by rw [add_comm b c]
    _ = a + (c + (b + d)) := by rw [add_assoc c b d]
    _ = (a + c) + (b + d) := (add_assoc a c (b + d)).symm

theorem neg_add (a b : F) : -(a + b) = -a + -b :=
  have h : (-a + -b) + (a + b) = 0 :=
    calc (-a + -b) + (a + b) = (-a + a) + (-b + b) := add_add_add_comm (-a) (-b) a b
      _ = 0 + 0 := by rw [neg_add_self a, neg_add_self b]
      _ = 0 := add_zero (0 : F)
  (eq_neg_of_add_eq_zero h).symm

theorem sub_add_sub (a b c d : F) : (a - b) + (c - d) = (a + c) - (b + d) :=
  calc (a - b) + (c - d) = (a + -b) + (c + -d) := by rw [sub_eq_add_neg a b, sub_eq_add_neg c d]
    _ = (a + c) + (-b + -d) := add_add_add_comm a (-b) c (-d)
    _ = (a + c) + -(b + d) := by rw [neg_add b d]
    _ = (a + c) - (b + d) := (sub_eq_add_neg _ _).symm

theorem add_sub_add_right (a b c : F) : (a + c) - (b + c) = a - b :=
  calc (a + c) - (b + c) = (a - b) + (c - c) := (sub_add_sub a b c c).symm
    _ = (a - b) + 0 := by rw [sub_self c]
    _ = a - b := add_zero _

theorem add_sub_cancel (a b : F) : (a + b) - b = a :=
  calc (a + b) - b = (a + b) + -b := sub_eq_add_neg _ _
    _ = a + (b + -b) := add_assoc a b (-b)
    _ = a + 0 := by rw [add_neg_self b]
    _ = a := add_zero a

theorem sub_add_cancel (a b : F) : (a - b) + b = a :=
  calc (a - b) + b = (a + -b) + b := by rw [sub_eq_add_neg a b]
    _ = a + (-b + b) := add_assoc a (-b) b
    _ = a + 0 := by rw [neg_add_self b]
    _ = a := add_zero a

theorem add_sub_cancel_left (a b : F) : (a + b) - a = b :=
  calc (a + b) - a = (b + a) - a := by rw [add_comm a b]
    _ = b := add_sub_cancel b a

theorem mul_zero (a : F) : a * 0 = 0 :=
  add_left_cancel (a := a * 0)
    (calc a * 0 + a * 0 = a * (0 + 0) := (left_distrib a 0 0).symm
      _ = a * 0 := by rw [add_zero (0 : F)]
      _ = a * 0 + 0 := (add_zero (a * 0)).symm)

theorem zero_mul (a : F) : 0 * a = 0 := (mul_comm 0 a).trans (mul_zero a)

theorem neg_mul (a b : F) : (-a) * b = -(a * b) :=
  eq_neg_of_add_eq_zero
    (calc (-a) * b + a * b = (-a + a) * b := (right_distrib (-a) a b).symm
      _ = 0 * b := by rw [neg_add_self a]
      _ = 0 := zero_mul b)

theorem mul_neg (a b : F) : a * (-b) = -(a * b) :=
  calc a * (-b) = (-b) * a := mul_comm _ _
    _ = -(b * a) := neg_mul b a
    _ = -(a * b) := by rw [mul_comm b a]

theorem neg_mul_neg (a b : F) : (-a) * (-b) = a * b :=
  calc (-a) * (-b) = -(a * (-b)) := neg_mul a (-b)
    _ = -(-(a * b)) := by rw [mul_neg a b]
    _ = a * b := neg_neg _

theorem mul_sub (a b c : F) : a * (b - c) = a * b - a * c :=
  calc a * (b - c) = a * (b + -c) := by rw [sub_eq_add_neg b c]
    _ = a * b + a * (-c) := left_distrib a b (-c)
    _ = a * b + -(a * c) := by rw [mul_neg a c]
    _ = a * b - a * c := (sub_eq_add_neg _ _).symm

theorem sub_mul (a b c : F) : (a - b) * c = a * c - b * c :=
  calc (a - b) * c = (a + -b) * c := by rw [sub_eq_add_neg a b]
    _ = a * c + (-b) * c := right_distrib a (-b) c
    _ = a * c + -(b * c) := by rw [neg_mul b c]
    _ = a * c - b * c := (sub_eq_add_neg _ _).symm

theorem div_mul_cancel (a b : F) (hb : b ≠ 0) : (a / b) * b = a :=
  OrderedField.div_mul_cancel a b hb

theorem mul_div_cancel (a b : F) (hb : b ≠ 0) : (a * b) / b = a :=
  calc (a * b) / b = a * (b / b) := OrderedField.mul_div_assoc a b b hb
    _ = a * 1 := by rw [OrderedField.div_self b hb]
    _ = a := mul_one a

theorem mul_div_cancel_left (a b : F) (ha : a ≠ 0) : (a * b) / a = b :=
  calc (a * b) / a = (b * a) / a := by rw [mul_comm a b]
    _ = b := mul_div_cancel b a ha

theorem div_self (a : F) (ha : a ≠ 0) : a / a = 1 := OrderedField.div_self a ha

theorem zero_div (a : F) (ha : a ≠ 0) : (0 : F) / a = 0 :=
  calc (0 : F) / a = (0 * a) / a := by rw [zero_mul a]
    _ = 0 := mul_div_cancel 0 a ha

theorem div_ne_zero {a b : F} (ha : a ≠ 0) (hb : b ≠ 0) : a / b ≠ 0 := by
  intro h
  have h1 : (a / b) * b = a := div_mul_cancel a b hb
  rw [h, zero_mul] at h1
  exact ha h1.symm

theorem div_div_self (a b : F) (ha : a ≠ 0) (hb : b ≠ 0) : a / (a / b) = b :=
  have hab : a / b ≠ 0 := div_ne_zero ha hb
  have h : b * (a / b) = a := (mul_comm b (a / b)).trans (div_mul_cancel a b hb)
  calc a / (a / b) = (b * (a / b)) / (a / b) := by rw [h]
    _ = b := mul_div_cancel b (a / b) hab

theorem mul_left_cancel {a b c : F} (ha : a ≠ 0) (h : a * b = a * c) : b = c :=
  calc b = (a * b) / a := (mul_div_cancel_left a b ha).symm
    _ = (a * c) / a := by rw [h]
    _ = c := mul_div_cancel_left a c ha

theorem div_left_cancel {a b c : F} (ha : a ≠ 0) (hb : b ≠ 0) (hc : c ≠ 0)
    (h : a / b = a / c) : b = c :=
  calc b = a / (a / b) := (div_div_self a b ha hb).symm
    _ = a / (a / c) := by rw [h]
    _ = c := div_div_self a c ha hc

theorem div_add_div_same (a b c : F) (hc : c ≠ 0) : a / c + b / c = (a + b) / c :=
  have h : (a / c + b / c) * c = a + b := by
    rw [right_distrib, div_mul_cancel a c hc, div_mul_cancel b c hc]
  calc a / c + b / c = ((a / c + b / c) * c) / c := (mul_div_cancel _ c hc).symm
    _ = (a + b) / c := by rw [h]

theorem sub_div_sub_same (a b c : F) (hc : c ≠ 0) : a / c - (a - b) / c = b / c :=
  have h1 : (a - b) / c + b / c = a / c := by
    rw [div_add_div_same (a - b) b c hc, sub_add_cancel a b]
  calc a / c - (a - b) / c = ((a - b) / c + b / c) - (a - b) / c := by rw [h1]
    _ = b / c := add_sub_cancel_left _ _

/-! ### Order lemmas -/

theorem le_refl (a : F) : a ≤ a := OrderedField.le_refl a

theorem add_le_add {a b c d : F} (hab : a ≤ b) (hcd : c ≤ d) : a + c ≤ b + d :=
  OrderedField.le_trans (OrderedField.add_le_add_right hab c) (OrderedField.add_le_add_left hcd b)

theorem add_nonneg {a b : F} (ha : 0 ≤ a) (hb : 0 ≤ b) : 0 ≤ a + b :=
  calc (0 : F) = 0 + 0 := (add_zero (0 : F)).symm
    _ ≤ a + b := add_le_add ha hb

theorem mul_nonneg {a b : F} (ha : 0 ≤ a) (hb : 0 ≤ b) : 0 ≤ a * b :=
  have h : a * 0 ≤ a * b := OrderedField.mul_le_mul_of_nonneg_left ha hb
  calc (0 : F) = a * 0 := (mul_zero a).symm
    _ ≤ a * b := h

theorem sq_nonneg (a : F) : 0 ≤ a * a := by
  rcases OrderedField.lt_trichotomy a 0 with hlt | heq | hgt
  · have hneg : 0 < -a := OrderedField.neg_pos_of_neg hlt
    have hpos : 0 < (-a) * (-a) := OrderedField.mul_pos hneg hneg
    rw [neg_mul_neg a a] at hpos
    exact OrderedField.le_of_lt hpos
  · calc (0 : F) ≤ 0 := OrderedField.le_refl 0
      _ = a * a := by rw [heq, mul_zero]
  · exact OrderedField.le_of_lt (OrderedField.mul_pos hgt hgt)

theorem add_pos_of_nonneg_of_pos {a b : F} (ha : 0 ≤ a) (hb : 0 < b) : 0 < a + b :=
  have h1 : (0 : F) < 0 + b := by rw [zero_add b]; exact hb
  have h2 : 0 + b ≤ a + b := OrderedField.add_le_add_right ha b
  OrderedField.lt_of_lt_of_le h1 h2

theorem add_pos_of_pos_of_nonneg {a b : F} (ha : 0 < a) (hb : 0 ≤ b) : 0 < a + b := by
  rw [add_comm a b]
  exact add_pos_of_nonneg_of_pos hb ha

theorem add_eq_zero_of_nonneg {a b : F} (ha : 0 ≤ a) (hb : 0 ≤ b) (hab : a + b = 0) :
    a = 0 ∧ b = 0 := by
  have ha0 : a = 0 := by
    rcases OrderedField.lt_trichotomy 0 a with hpos | heq | hneg
    · exact absurd hab (OrderedField.ne_of_gt (add_pos_of_pos_of_nonneg hpos hb))
    · exact heq.symm
    · exact False.elim ((OrderedField.ne_of_gt (OrderedField.lt_of_le_of_lt ha hneg)) rfl)
  refine ⟨ha0, ?_⟩
  rw [ha0, zero_add b] at hab
  exact hab

theorem eq_zero_of_mul_sq_eq_zero {w s : F} (hw : 0 < w) (h : w * (s * s) = 0) : s = 0 := by
  rcases OrderedField.lt_trichotomy s 0 with hlt | heq | hgt
  · have hneg : 0 < -s := OrderedField.neg_pos_of_neg hlt
    have hsq : 0 < s * s := by
      have hp := OrderedField.mul_pos hneg hneg
      rw [neg_mul_neg s s] at hp
      exact hp
    exact absurd h (OrderedField.ne_of_gt (OrderedField.mul_pos hw hsq))
  · exact heq
  · have hsq : 0 < s * s := OrderedField.mul_pos hgt hgt
    exact absurd h (OrderedField.ne_of_gt (OrderedField.mul_pos hw hsq))

end Fld

end ScannerMath
