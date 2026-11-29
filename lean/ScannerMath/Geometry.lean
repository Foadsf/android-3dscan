import ScannerMath.Field

/-!
# ScannerMath.Geometry

3D vectors, rotations `SO3`, rigid motions `SE3`, and the phone's camera-rig kinematic chain.
-/

namespace ScannerMath

@[ext] structure Vec2 (F : Type) where
  u : F
  v : F

@[ext] structure Vec3 (F : Type) where
  x : F
  y : F
  z : F

section Vec3Ops
variable {F : Type} [OrderedField F]

def Vec3.zero : Vec3 F := ⟨0, 0, 0⟩
def Vec3.smul (c : F) (v : Vec3 F) : Vec3 F := ⟨c * v.x, c * v.y, c * v.z⟩
def Vec3.dot (u v : Vec3 F) : F := u.x * v.x + u.y * v.y + u.z * v.z
def Vec3.cross (u v : Vec3 F) : Vec3 F :=
  ⟨u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x⟩

infixr:73 " ∙ " => Vec3.smul

instance : Add (Vec3 F) := ⟨fun u v => ⟨u.x + v.x, u.y + v.y, u.z + v.z⟩⟩
instance : Sub (Vec3 F) := ⟨fun u v => ⟨u.x - v.x, u.y - v.y, u.z - v.z⟩⟩
instance : Neg (Vec3 F) := ⟨fun u => ⟨-u.x, -u.y, -u.z⟩⟩

theorem Vec3.add_assoc (u v w : Vec3 F) : (u + v) + w = u + (v + w) :=
  Vec3.ext (Fld.add_assoc u.x v.x w.x) (Fld.add_assoc u.y v.y w.y) (Fld.add_assoc u.z v.z w.z)

theorem Vec3.add_zero (u : Vec3 F) : u + Vec3.zero = u :=
  Vec3.ext (Fld.add_zero u.x) (Fld.add_zero u.y) (Fld.add_zero u.z)

theorem Vec3.zero_add (u : Vec3 F) : Vec3.zero + u = u :=
  Vec3.ext (Fld.zero_add u.x) (Fld.zero_add u.y) (Fld.zero_add u.z)

theorem Vec3.add_neg_self (u : Vec3 F) : u + (-u) = Vec3.zero :=
  Vec3.ext (Fld.add_neg_self u.x) (Fld.add_neg_self u.y) (Fld.add_neg_self u.z)

theorem Vec3.sub_eq_add_neg (u v : Vec3 F) : u - v = u + (-v) :=
  Vec3.ext (Fld.sub_eq_add_neg u.x v.x) (Fld.sub_eq_add_neg u.y v.y) (Fld.sub_eq_add_neg u.z v.z)

theorem Vec3.sub_self (u : Vec3 F) : u - u = Vec3.zero :=
  Vec3.ext (Fld.sub_self u.x) (Fld.sub_self u.y) (Fld.sub_self u.z)

theorem Vec3.sub_add_cancel (u v : Vec3 F) : (u - v) + v = u :=
  Vec3.ext (Fld.sub_add_cancel u.x v.x) (Fld.sub_add_cancel u.y v.y) (Fld.sub_add_cancel u.z v.z)

theorem Vec3.add_sub_cancel_left (u v : Vec3 F) : (u + v) - u = v :=
  Vec3.ext (Fld.add_sub_cancel_left u.x v.x) (Fld.add_sub_cancel_left u.y v.y)
    (Fld.add_sub_cancel_left u.z v.z)

theorem Vec3.sub_add_sub (a b c d : Vec3 F) : (a - b) + (c - d) = (a + c) - (b + d) :=
  Vec3.ext (Fld.sub_add_sub a.x b.x c.x d.x) (Fld.sub_add_sub a.y b.y c.y d.y)
    (Fld.sub_add_sub a.z b.z c.z d.z)

theorem Vec3.add_sub_add_right (a b c : Vec3 F) : (a + c) - (b + c) = a - b :=
  Vec3.ext (Fld.add_sub_add_right a.x b.x c.x) (Fld.add_sub_add_right a.y b.y c.y)
    (Fld.add_sub_add_right a.z b.z c.z)

theorem Vec3.sub_smul (a b : F) (v : Vec3 F) : (a - b) ∙ v = a ∙ v - b ∙ v :=
  Vec3.ext (Fld.sub_mul a b v.x) (Fld.sub_mul a b v.y) (Fld.sub_mul a b v.z)

theorem Vec3.eq_of_sub_eq_zero {u v : Vec3 F} (h : u - v = Vec3.zero) : u = v :=
  calc u = (u - v) + v := (Vec3.sub_add_cancel u v).symm
    _ = Vec3.zero + v := by rw [h]
    _ = v := Vec3.zero_add v

theorem Vec3.add_add_sub_sub (a b c : Vec3 F) : ((a + b) + c) - a - b = c :=
  calc ((a + b) + c) - a - b = ((a + (b + c)) - a) - b := by rw [Vec3.add_assoc a b c]
    _ = (b + c) - b := by rw [Vec3.add_sub_cancel_left a (b + c)]
    _ = c := Vec3.add_sub_cancel_left b c

theorem Vec3.add3_sub3 (a b c d : Vec3 F) : (((a + b) + c) + d) - a - b - c = d :=
  calc (((a + b) + c) + d) - a - b - c
      = ((((a + b) + (c + d)) - a) - b) - c := by rw [Vec3.add_assoc (a + b) c d]
    _ = (c + d) - c := by rw [Vec3.add_add_sub_sub a b (c + d)]
    _ = d := Vec3.add_sub_cancel_left c d

theorem Vec3.dot_comm (u v : Vec3 F) : Vec3.dot u v = Vec3.dot v u := by
  show u.x * v.x + u.y * v.y + u.z * v.z = v.x * u.x + v.y * u.y + v.z * u.z
  rw [Fld.mul_comm u.x v.x, Fld.mul_comm u.y v.y, Fld.mul_comm u.z v.z]

theorem Vec3.dot_zero_right (u : Vec3 F) : Vec3.dot u Vec3.zero = 0 := by
  show u.x * 0 + u.y * 0 + u.z * 0 = 0
  rw [Fld.mul_zero u.x, Fld.mul_zero u.y, Fld.mul_zero u.z, Fld.add_zero (0 : F), Fld.add_zero (0 : F)]

theorem Vec3.dot_add_right (u v w : Vec3 F) :
    Vec3.dot u (v + w) = Vec3.dot u v + Vec3.dot u w := by
  show u.x * (v.x + w.x) + u.y * (v.y + w.y) + u.z * (v.z + w.z)
      = (u.x * v.x + u.y * v.y + u.z * v.z) + (u.x * w.x + u.y * w.y + u.z * w.z)
  rw [Fld.left_distrib u.x v.x w.x, Fld.left_distrib u.y v.y w.y, Fld.left_distrib u.z v.z w.z,
    Fld.add_add_add_comm (u.x * v.x) (u.x * w.x) (u.y * v.y) (u.y * w.y),
    Fld.add_add_add_comm (u.x * v.x + u.y * v.y) (u.x * w.x + u.y * w.y) (u.z * v.z) (u.z * w.z)]

theorem Vec3.dot_neg_right (u v : Vec3 F) : Vec3.dot u (-v) = -(Vec3.dot u v) := by
  show u.x * (-v.x) + u.y * (-v.y) + u.z * (-v.z) = -(u.x * v.x + u.y * v.y + u.z * v.z)
  rw [Fld.mul_neg u.x v.x, Fld.mul_neg u.y v.y, Fld.mul_neg u.z v.z,
    Fld.neg_add (u.x * v.x + u.y * v.y) (u.z * v.z), Fld.neg_add (u.x * v.x) (u.y * v.y)]

theorem Vec3.dot_sub_right (u v w : Vec3 F) :
    Vec3.dot u (v - w) = Vec3.dot u v - Vec3.dot u w :=
  calc Vec3.dot u (v - w) = Vec3.dot u (v + (-w)) := by rw [Vec3.sub_eq_add_neg v w]
    _ = Vec3.dot u v + Vec3.dot u (-w) := Vec3.dot_add_right u v (-w)
    _ = Vec3.dot u v + -(Vec3.dot u w) := by rw [Vec3.dot_neg_right u w]
    _ = Vec3.dot u v - Vec3.dot u w := (Fld.sub_eq_add_neg _ _).symm

theorem Vec3.dot_smul_right (u v : Vec3 F) (c : F) :
    Vec3.dot u (c ∙ v) = c * Vec3.dot u v := by
  show u.x * (c * v.x) + u.y * (c * v.y) + u.z * (c * v.z)
      = c * (u.x * v.x + u.y * v.y + u.z * v.z)
  rw [Fld.mul_left_comm u.x c v.x, Fld.mul_left_comm u.y c v.y, Fld.mul_left_comm u.z c v.z,
    ← Fld.left_distrib c (u.x * v.x) (u.y * v.y),
    ← Fld.left_distrib c (u.x * v.x + u.y * v.y) (u.z * v.z)]

/-- Special orthogonal group SO(3), presented by its linear action together with an inverse
action.  Preserving the dot product and the cross product characterises proper rotations. -/
structure SO3 (F : Type) [OrderedField F] where
  act : Vec3 F → Vec3 F
  invAct : Vec3 F → Vec3 F
  act_add : ∀ u v : Vec3 F, act (u + v) = act u + act v
  act_smul : ∀ (c : F) (v : Vec3 F), act (c ∙ v) = c ∙ act v
  inv_left : ∀ v : Vec3 F, invAct (act v) = v
  inv_right : ∀ v : Vec3 F, act (invAct v) = v
  preserves_dot : ∀ u v : Vec3 F, Vec3.dot (act u) (act v) = Vec3.dot u v
  preserves_cross : ∀ u v : Vec3 F, act (Vec3.cross u v) = Vec3.cross (act u) (act v)

theorem SO3.invAct_add (R : SO3 F) (u v : Vec3 F) :
    R.invAct (u + v) = R.invAct u + R.invAct v :=
  have h : R.act (R.invAct u + R.invAct v) = u + v := by
    rw [R.act_add, R.inv_right u, R.inv_right v]
  calc R.invAct (u + v)
      = R.invAct (R.act (R.invAct u + R.invAct v)) := congrArg R.invAct h.symm
    _ = R.invAct u + R.invAct v := R.inv_left _

theorem SO3.invAct_smul (R : SO3 F) (c : F) (v : Vec3 F) :
    R.invAct (c ∙ v) = c ∙ R.invAct v :=
  have h : R.act (c ∙ R.invAct v) = c ∙ v := by
    rw [R.act_smul, R.inv_right v]
  calc R.invAct (c ∙ v)
      = R.invAct (R.act (c ∙ R.invAct v)) := congrArg R.invAct h.symm
    _ = c ∙ R.invAct v := R.inv_left _

def SO3.comp (R1 R2 : SO3 F) : SO3 F where
  act := fun v => R1.act (R2.act v)
  invAct := fun v => R2.invAct (R1.invAct v)
  act_add := fun u v => by simp only [R2.act_add, R1.act_add]
  act_smul := fun c v => by simp only [R2.act_smul, R1.act_smul]
  inv_left := fun v => by simp only [R1.inv_left, R2.inv_left]
  inv_right := fun v => by simp only [R2.inv_right, R1.inv_right]
  preserves_dot := fun u v => by simp only [R1.preserves_dot, R2.preserves_dot]
  preserves_cross := fun u v => by simp only [R2.preserves_cross, R1.preserves_cross]

theorem SO3.comp_act (R1 R2 : SO3 F) (v : Vec3 F) :
    (R1.comp R2).act v = R1.act (R2.act v) := rfl

def SO3.inv (R : SO3 F) : SO3 F where
  act := R.invAct
  invAct := R.act
  act_add := R.invAct_add
  act_smul := R.invAct_smul
  inv_left := R.inv_right
  inv_right := R.inv_left
  preserves_dot := fun u v =>
    calc Vec3.dot (R.invAct u) (R.invAct v)
        = Vec3.dot (R.act (R.invAct u)) (R.act (R.invAct v)) := (R.preserves_dot _ _).symm
      _ = Vec3.dot u v := by rw [R.inv_right u, R.inv_right v]
  preserves_cross := fun u v =>
    have h : R.act (Vec3.cross (R.invAct u) (R.invAct v)) = Vec3.cross u v := by
      rw [R.preserves_cross, R.inv_right u, R.inv_right v]
    calc R.invAct (Vec3.cross u v)
        = R.invAct (R.act (Vec3.cross (R.invAct u) (R.invAct v))) := congrArg R.invAct h.symm
      _ = Vec3.cross (R.invAct u) (R.invAct v) := R.inv_left _

theorem SO3.inv_act (R : SO3 F) (v : Vec3 F) : R.inv.act v = R.invAct v := rfl

/-- Special Euclidean group SE(3): a rigid pose `T = (R, t)` acting as `p ↦ R p + t`. -/
structure SE3 (F : Type) [OrderedField F] where
  R : SO3 F
  t : Vec3 F

def SE3.act (T : SE3 F) (p : Vec3 F) : Vec3 F := T.R.act p + T.t
def SE3.comp (T1 T2 : SE3 F) : SE3 F := ⟨T1.R.comp T2.R, T1.R.act T2.t + T1.t⟩
def SE3.inv (T : SE3 F) : SE3 F := ⟨T.R.inv, -(T.R.invAct T.t)⟩

/-- Composition of poses is composition of their actions. -/
theorem SE3.comp_act (T1 T2 : SE3 F) (p : Vec3 F) :
    (T1.comp T2).act p = T1.act (T2.act p) := by
  show (T1.R.comp T2.R).act p + (T1.R.act T2.t + T1.t)
      = T1.R.act (T2.R.act p + T2.t) + T1.t
  rw [SO3.comp_act, T1.R.act_add, Vec3.add_assoc]

/-- The inverse pose undoes the pose. -/
theorem SE3.inv_left (T : SE3 F) (p : Vec3 F) : T.inv.act (T.act p) = p := by
  show T.R.invAct (T.R.act p + T.t) + (-(T.R.invAct T.t)) = p
  rw [T.R.invAct_add, T.R.inv_left p, Vec3.add_assoc, Vec3.add_neg_self, Vec3.add_zero]

/-- Multi-camera rig kinematic chain: World -> IMU -> ultrawide anchor -> wide. -/
structure DualCamRigState (F : Type) [OrderedField F] where
  T_world_imu : SE3 F
  T_imu_uw : SE3 F
  T_uw_wide : SE3 F

def DualCamRigState.T_world_wide (rig : DualCamRigState F) : SE3 F :=
  rig.T_world_imu.comp (rig.T_imu_uw.comp rig.T_uw_wide)

/-- Mapping a wide-camera point to the world through the composed pose equals applying the
three fixed poses one after another. -/
theorem rig_wide_chain_exact (rig : DualCamRigState F) (p_wide : Vec3 F) :
    rig.T_world_wide.act p_wide =
      rig.T_world_imu.act (rig.T_imu_uw.act (rig.T_uw_wide.act p_wide)) :=
  (SE3.comp_act rig.T_world_imu (rig.T_imu_uw.comp rig.T_uw_wide) p_wide).trans
    (congrArg rig.T_world_imu.act (SE3.comp_act rig.T_imu_uw rig.T_uw_wide p_wide))

end Vec3Ops

end ScannerMath
