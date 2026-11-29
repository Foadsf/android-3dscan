import ScannerMath.Geometry

/-!
# ScannerMath.Imu

IMU pre-integration residuals (velocity and position) between two navigation states.
-/

namespace ScannerMath

section ImuPreintegration
variable {F : Type} [OrderedField F]

structure NavState (F : Type) [OrderedField F] where
  R : SO3 F
  p : Vec3 F
  v : Vec3 F

structure ImuPreint (F : Type) where
  dt : F
  delta_v : Vec3 F
  delta_p : Vec3 F

def preintVelResidual (si sj : NavState F) (g : Vec3 F) (pre : ImuPreint F) : Vec3 F :=
  si.R.invAct (sj.v - si.v - pre.dt ∙ g) - pre.delta_v

def preintPosResidual (si sj : NavState F) (g : Vec3 F) (pre : ImuPreint F) : Vec3 F :=
  si.R.invAct (sj.p - si.p - pre.dt ∙ si.v - ((pre.dt * pre.dt) / 2) ∙ g) - pre.delta_p

/-- On exact constant-acceleration rigid-body kinematics, both pre-integrated velocity and
position residuals vanish. -/
theorem imu_preint_exact_zero (si sj : NavState F) (g : Vec3 F) (pre : ImuPreint F)
    (hv : sj.v = si.v + pre.dt ∙ g + si.R.act pre.delta_v)
    (hp : sj.p = si.p + pre.dt ∙ si.v + ((pre.dt * pre.dt) / 2) ∙ g + si.R.act pre.delta_p) :
    preintVelResidual si sj g pre = Vec3.zero ∧
    preintPosResidual si sj g pre = Vec3.zero :=
  have h1 : sj.v - si.v - pre.dt ∙ g = si.R.act pre.delta_v := by
    rw [hv]; exact Vec3.add_add_sub_sub _ _ _
  have h2 : sj.p - si.p - pre.dt ∙ si.v - ((pre.dt * pre.dt) / 2) ∙ g
      = si.R.act pre.delta_p := by
    rw [hp]; exact Vec3.add3_sub3 _ _ _ _
  ⟨calc preintVelResidual si sj g pre
        = si.R.invAct (sj.v - si.v - pre.dt ∙ g) - pre.delta_v := rfl
      _ = si.R.invAct (si.R.act pre.delta_v) - pre.delta_v := by rw [h1]
      _ = pre.delta_v - pre.delta_v := by rw [si.R.inv_left]
      _ = Vec3.zero := Vec3.sub_self _,
   calc preintPosResidual si sj g pre
        = si.R.invAct (sj.p - si.p - pre.dt ∙ si.v - ((pre.dt * pre.dt) / 2) ∙ g)
            - pre.delta_p := rfl
      _ = si.R.invAct (si.R.act pre.delta_p) - pre.delta_p := by rw [h2]
      _ = pre.delta_p - pre.delta_p := by rw [si.R.inv_left]
      _ = Vec3.zero := Vec3.sub_self _⟩

/-- Shifting the world origin by `δp` leaves both pre-integration residuals unchanged, so bundle
adjustment may translate keyframes without re-integrating the raw IMU samples. -/
theorem imu_preint_translation_invariance (si sj : NavState F) (g δp : Vec3 F)
    (pre : ImuPreint F) :
    preintVelResidual { si with p := si.p + δp } { sj with p := sj.p + δp } g pre
      = preintVelResidual si sj g pre ∧
    preintPosResidual { si with p := si.p + δp } { sj with p := sj.p + δp } g pre
      = preintPosResidual si sj g pre :=
  have h : (sj.p + δp) - (si.p + δp) = sj.p - si.p := Vec3.add_sub_add_right _ _ _
  ⟨rfl,
   calc preintPosResidual { si with p := si.p + δp } { sj with p := sj.p + δp } g pre
        = si.R.invAct ((sj.p + δp) - (si.p + δp) - pre.dt ∙ si.v
            - ((pre.dt * pre.dt) / 2) ∙ g) - pre.delta_p := rfl
      _ = si.R.invAct (sj.p - si.p - pre.dt ∙ si.v - ((pre.dt * pre.dt) / 2) ∙ g)
            - pre.delta_p := by rw [h]⟩

end ImuPreintegration

end ScannerMath
