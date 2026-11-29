import ScannerMath.Geometry

/-!
# ScannerMath.RollingShutter

Per-scanline timestamps of a rolling-shutter CMOS sensor.
-/

namespace ScannerMath

section RollingShutter
variable {F : Type} [OrderedField F]

structure RollingShutterFrame (F : Type) where
  t_start : F
  t_exp : F
  t_read : F
  height : F

def scanlineTime (fr : RollingShutterFrame F) (td row_v : F) : F :=
  fr.t_start + td + (row_v / fr.height) * fr.t_read + fr.t_exp / 2

/-- Scanline timestamps never decrease going down the sensor. -/
theorem scanline_time_mono (fr : RollingShutterFrame F) (td v1 v2 : F)
    (hh : 0 < fr.height) (hread : 0 ≤ fr.t_read) (hv : v1 ≤ v2) :
    scanlineTime fr td v1 ≤ scanlineTime fr td v2 :=
  have h1 : v1 / fr.height ≤ v2 / fr.height :=
    OrderedField.div_le_div_of_nonneg_right hh hv
  have h2 : (v1 / fr.height) * fr.t_read ≤ (v2 / fr.height) * fr.t_read :=
    OrderedField.mul_le_mul_of_nonneg_right hread h1
  have h3 : (fr.t_start + td) + (v1 / fr.height) * fr.t_read ≤
      (fr.t_start + td) + (v2 / fr.height) * fr.t_read :=
    OrderedField.add_le_add_left h2 (fr.t_start + td)
  OrderedField.add_le_add_right h3 (fr.t_exp / 2)

/-- Every row `v ∈ [0, height]` is timestamped inside
`[t_start + td + t_exp/2, t_start + td + t_read + t_exp/2]`. -/
theorem scanline_time_bounds (fr : RollingShutterFrame F) (td v : F)
    (hh : 0 < fr.height) (hread : 0 ≤ fr.t_read) (hv0 : 0 ≤ v) (hvH : v ≤ fr.height) :
    fr.t_start + td + fr.t_exp / 2 ≤ scanlineTime fr td v ∧
    scanlineTime fr td v ≤ fr.t_start + td + fr.t_read + fr.t_exp / 2 :=
  have hh_ne : fr.height ≠ 0 := OrderedField.ne_of_gt hh
  have e0 : scanlineTime fr td 0 = fr.t_start + td + fr.t_exp / 2 := by
    show fr.t_start + td + (0 / fr.height) * fr.t_read + fr.t_exp / 2
        = fr.t_start + td + fr.t_exp / 2
    rw [Fld.zero_div fr.height hh_ne, Fld.zero_mul fr.t_read, Fld.add_zero (fr.t_start + td)]
  have e1 : scanlineTime fr td fr.height = fr.t_start + td + fr.t_read + fr.t_exp / 2 := by
    show fr.t_start + td + (fr.height / fr.height) * fr.t_read + fr.t_exp / 2
        = fr.t_start + td + fr.t_read + fr.t_exp / 2
    rw [Fld.div_self fr.height hh_ne, Fld.one_mul fr.t_read]
  have hlow := scanline_time_mono fr td 0 v hh hread hv0
  have hhigh := scanline_time_mono fr td v fr.height hh hread hvH
  ⟨calc fr.t_start + td + fr.t_exp / 2 = scanlineTime fr td 0 := e0.symm
      _ ≤ scanlineTime fr td v := hlow,
   calc scanlineTime fr td v ≤ scanlineTime fr td fr.height := hhigh
      _ = fr.t_start + td + fr.t_read + fr.t_exp / 2 := e1⟩

end RollingShutter

end ScannerMath
