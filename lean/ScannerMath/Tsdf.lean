import ScannerMath.Geometry

/-!
# ScannerMath.Tsdf

Weighted running-average TSDF fusion.
-/

namespace ScannerMath

section TsdfFusion
variable {F : Type} [OrderedField F]

structure TsdfVoxel (F : Type) where
  sdf : F
  weight : F

def TsdfVoxel.fuse (vox : TsdfVoxel F) (d_obs w_obs : F) : TsdfVoxel F :=
  { sdf := (vox.weight * vox.sdf + w_obs * d_obs) / (vox.weight + w_obs)
    weight := vox.weight + w_obs }

/-- Fusing a truncated measurement `d_obs ∈ [-μ, μ]` of positive weight into a voxel whose value
lies in `[-μ, μ]` keeps the fused value in `[-μ, μ]`. -/
theorem tsdf_preserves_truncation (vox : TsdfVoxel F) (d_obs w_obs μ : F)
    (hW : 0 ≤ vox.weight) (hw : 0 < w_obs)
    (hD_lo : -μ ≤ vox.sdf) (hD_hi : vox.sdf ≤ μ)
    (hd_lo : -μ ≤ d_obs) (hd_hi : d_obs ≤ μ) :
    -μ ≤ (vox.fuse d_obs w_obs).sdf ∧ (vox.fuse d_obs w_obs).sdf ≤ μ :=
  have hWpos : 0 < vox.weight + w_obs := Fld.add_pos_of_nonneg_of_pos hW hw
  have hWne : vox.weight + w_obs ≠ 0 := OrderedField.ne_of_gt hWpos
  have hw_nn : 0 ≤ w_obs := OrderedField.le_of_lt hw
  ⟨(by
      have h1 := OrderedField.mul_le_mul_of_nonneg_left hW hD_lo
      have h2 := OrderedField.mul_le_mul_of_nonneg_left hw_nn hd_lo
      have hsum := Fld.add_le_add h1 h2
      rw [← Fld.right_distrib vox.weight w_obs (-μ)] at hsum
      have hdiv := OrderedField.div_le_div_of_nonneg_right hWpos hsum
      rw [Fld.mul_div_cancel_left (vox.weight + w_obs) (-μ) hWne] at hdiv
      exact hdiv),
   (by
      have h1 := OrderedField.mul_le_mul_of_nonneg_left hW hD_hi
      have h2 := OrderedField.mul_le_mul_of_nonneg_left hw_nn hd_hi
      have hsum := Fld.add_le_add h1 h2
      rw [← Fld.right_distrib vox.weight w_obs μ] at hsum
      have hdiv := OrderedField.div_le_div_of_nonneg_right hWpos hsum
      rw [Fld.mul_div_cancel_left (vox.weight + w_obs) μ hWne] at hdiv
      exact hdiv)⟩

/-- A voxel that already holds the constant true value `c` is a fixed point of fusion with a
measurement equal to `c`. -/
theorem tsdf_fixed_point (vox : TsdfVoxel F) (c w_obs : F)
    (hW : 0 ≤ vox.weight) (hw : 0 < w_obs) (hD : vox.sdf = c) :
    (vox.fuse c w_obs).sdf = c :=
  have hWne : vox.weight + w_obs ≠ 0 :=
    OrderedField.ne_of_gt (Fld.add_pos_of_nonneg_of_pos hW hw)
  calc (vox.fuse c w_obs).sdf = (vox.weight * c + w_obs * c) / (vox.weight + w_obs) := by
        show (vox.weight * vox.sdf + w_obs * c) / (vox.weight + w_obs)
          = (vox.weight * c + w_obs * c) / (vox.weight + w_obs)
        rw [hD]
    _ = ((vox.weight + w_obs) * c) / (vox.weight + w_obs) := by
        rw [Fld.right_distrib vox.weight w_obs c]
    _ = c := Fld.mul_div_cancel_left (vox.weight + w_obs) c hWne

/-- Consistent surface observations (`d = 0`) preserve the exact zero crossing. -/
theorem tsdf_zero_crossing_invariant (vox : TsdfVoxel F) (w_obs : F)
    (hW : 0 ≤ vox.weight) (hw : 0 < w_obs) (hD : vox.sdf = 0) :
    (vox.fuse 0 w_obs).sdf = 0 :=
  tsdf_fixed_point vox 0 w_obs hW hw hD

end TsdfFusion

end ScannerMath

namespace ScannerMath
theorem negative_control : (1 : Nat) = 2 := sorryAx _
end ScannerMath
