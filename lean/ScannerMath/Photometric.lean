import ScannerMath.Geometry

/-!
# ScannerMath.Photometric

Co-located LED flash photometric stereo with alternating ambient / strobe frames.
-/

namespace ScannerMath

section PhotometricStereo
variable {F : Type} [OrderedField F]

structure PhotometricObs (F : Type) where
  light_dir : Vec3 F
  weight : F
  i_amb : F
  i_flash : F

/-- Alternating ambient/strobe pairs cancel an arbitrary unknown ambient intensity: subtracting
the ambient frame from the strobe frame leaves exactly `l · (ρ n)`. -/
theorem photometric_ambient_cancel (ambient : F) (light_dir scaled_normal : Vec3 F) :
    (ambient + Vec3.dot light_dir scaled_normal) - ambient = Vec3.dot light_dir scaled_normal :=
  Fld.add_sub_cancel_left ambient (Vec3.dot light_dir scaled_normal)

/-- Weighted normal-equation operator `G(v) = Σ_i w_i (l_i · v) l_i`. -/
def gramApply (obs : List (PhotometricObs F)) (v : Vec3 F) : Vec3 F :=
  match obs with
  | [] => Vec3.zero
  | o :: os => (o.weight * Vec3.dot o.light_dir v) ∙ o.light_dir + gramApply os v

def AllWeightsNonneg (obs : List (PhotometricObs F)) : Prop :=
  match obs with
  | [] => True
  | o :: os => 0 ≤ o.weight ∧ AllWeightsNonneg os

def AllWeightsPos (obs : List (PhotometricObs F)) : Prop :=
  match obs with
  | [] => True
  | o :: os => 0 < o.weight ∧ AllWeightsPos os

def AllOrth (obs : List (PhotometricObs F)) (v : Vec3 F) : Prop :=
  match obs with
  | [] => True
  | o :: os => Vec3.dot o.light_dir v = 0 ∧ AllOrth os v

theorem allWeightsNonneg_of_pos {obs : List (PhotometricObs F)} (h : AllWeightsPos obs) :
    AllWeightsNonneg obs := by
  induction obs with
  | nil => exact True.intro
  | cons o os ih =>
    obtain ⟨h1, h2⟩ := h
    exact ⟨OrderedField.le_of_lt h1, ih h2⟩

theorem gramApply_sub (obs : List (PhotometricObs F)) (u v : Vec3 F) :
    gramApply obs (u - v) = gramApply obs u - gramApply obs v := by
  induction obs with
  | nil => exact (Vec3.sub_self Vec3.zero).symm
  | cons o os ih =>
    show (o.weight * Vec3.dot o.light_dir (u - v)) ∙ o.light_dir + gramApply os (u - v)
      = ((o.weight * Vec3.dot o.light_dir u) ∙ o.light_dir + gramApply os u)
        - ((o.weight * Vec3.dot o.light_dir v) ∙ o.light_dir + gramApply os v)
    rw [Vec3.dot_sub_right o.light_dir u v, Fld.mul_sub o.weight, Vec3.sub_smul, ih,
      Vec3.sub_add_sub]

theorem dot_gramApply_cons (o : PhotometricObs F) (os : List (PhotometricObs F)) (v : Vec3 F) :
    Vec3.dot v (gramApply (o :: os) v) =
      o.weight * (Vec3.dot o.light_dir v * Vec3.dot o.light_dir v)
        + Vec3.dot v (gramApply os v) := by
  show Vec3.dot v ((o.weight * Vec3.dot o.light_dir v) ∙ o.light_dir + gramApply os v) = _
  rw [Vec3.dot_add_right, Vec3.dot_smul_right, Vec3.dot_comm v o.light_dir,
    Fld.mul_assoc o.weight]

/-- The Huber-weighted photometric Gram operator is positive semi-definite. -/
theorem photometric_gram_psd (obs : List (PhotometricObs F)) (v : Vec3 F)
    (hnn : AllWeightsNonneg obs) :
    0 ≤ Vec3.dot v (gramApply obs v) := by
  induction obs with
  | nil =>
    calc (0 : F) ≤ 0 := OrderedField.le_refl 0
      _ = Vec3.dot v Vec3.zero := (Vec3.dot_zero_right v).symm
  | cons o os ih =>
    obtain ⟨h0, h0'⟩ := hnn
    rw [dot_gramApply_cons]
    exact Fld.add_nonneg (Fld.mul_nonneg h0 (Fld.sq_nonneg _)) (ih h0')

theorem photometric_gram_zero_implies_orth (obs : List (PhotometricObs F)) (v : Vec3 F)
    (hpos : AllWeightsPos obs) (hzero : Vec3.dot v (gramApply obs v) = 0) :
    AllOrth obs v := by
  induction obs with
  | nil => exact True.intro
  | cons o os ih =>
    obtain ⟨hp0, hp1⟩ := hpos
    rw [dot_gramApply_cons] at hzero
    have h1 : 0 ≤ o.weight * (Vec3.dot o.light_dir v * Vec3.dot o.light_dir v) :=
      Fld.mul_nonneg (OrderedField.le_of_lt hp0) (Fld.sq_nonneg _)
    have h2 : 0 ≤ Vec3.dot v (gramApply os v) :=
      photometric_gram_psd os v (allWeightsNonneg_of_pos hp1)
    have hsplit := Fld.add_eq_zero_of_nonneg h1 h2 hzero
    exact ⟨Fld.eq_zero_of_mul_sq_eq_zero hp0 hsplit.1, ih hp1 hsplit.2⟩

/-- Well-posedness of N-view photometric stereo: with positive weights and light directions that
span R^3 (no non-zero vector orthogonal to all of them), the scaled normal `m = ρ n` is uniquely
determined by the normal equations. -/
theorem photometric_wls_uniqueness (obs : List (PhotometricObs F)) (m1 m2 : Vec3 F)
    (hpos : AllWeightsPos obs)
    (hspan : ∀ v : Vec3 F, AllOrth obs v → v = Vec3.zero)
    (heq : gramApply obs m1 = gramApply obs m2) :
    m1 = m2 :=
  have hdiff_zero : gramApply obs (m1 - m2) = Vec3.zero :=
    (gramApply_sub obs m1 m2).trans (by rw [heq, Vec3.sub_self])
  have hquad_zero : Vec3.dot (m1 - m2) (gramApply obs (m1 - m2)) = 0 := by
    rw [hdiff_zero, Vec3.dot_zero_right]
  Vec3.eq_of_sub_eq_zero
    (hspan (m1 - m2) (photometric_gram_zero_implies_orth obs (m1 - m2) hpos hquad_zero))

end PhotometricStereo

end ScannerMath
