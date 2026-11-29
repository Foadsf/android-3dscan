import ScannerMath.Geometry

/-!
# ScannerMath.Stereo

Rectified stereo disparity bounds and exact depth recovery for the wide / ultrawide pair.
-/

namespace ScannerMath

section Stereo
variable {F : Type} [OrderedField F]

structure StereoRig (F : Type) where
  f_rect : F
  baseline : F
  d_eff : F

def StereoRig.disparity (rig : StereoRig F) (z : F) : F :=
  (rig.f_rect * rig.baseline) / z

def StereoRig.depthFromDisparity (rig : StereoRig F) (d : F) : F :=
  (rig.f_rect * rig.baseline) / d

def StereoRig.maxDisparity (rig : StereoRig F) : F :=
  (rig.f_rect * rig.baseline) / rig.d_eff

/-- For every in-focus point `z ≥ d_eff > 0`, the disparity is strictly positive and at most
`f_rect * baseline / d_eff`, so the SGM disparity search range `[0, maxDisparity]` is sound. -/
theorem stereo_disparity_bound (rig : StereoRig F) (z : F)
    (hf : 0 < rig.f_rect) (hb : 0 < rig.baseline)
    (hdeff : 0 < rig.d_eff) (hge : rig.d_eff ≤ z) :
    0 < rig.disparity z ∧ rig.disparity z ≤ rig.maxDisparity :=
  have hfb : 0 < rig.f_rect * rig.baseline := OrderedField.mul_pos hf hb
  have hz : 0 < z := OrderedField.lt_of_lt_of_le hdeff hge
  ⟨OrderedField.div_pos hfb hz, OrderedField.div_le_div_of_pos_left hfb hdeff hge⟩

/-- Triangulating the disparity of a point at depth `z > 0` returns exactly `z`. -/
theorem stereo_depth_recovery (rig : StereoRig F) (z : F)
    (hf : 0 < rig.f_rect) (hb : 0 < rig.baseline) (hz : 0 < z) :
    rig.depthFromDisparity (rig.disparity z) = z :=
  Fld.div_div_self (rig.f_rect * rig.baseline) z
    (OrderedField.ne_of_gt (OrderedField.mul_pos hf hb)) (OrderedField.ne_of_gt hz)

end Stereo

end ScannerMath
