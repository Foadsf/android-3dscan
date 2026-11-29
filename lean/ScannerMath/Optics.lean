import ScannerMath.Geometry

/-!
# ScannerMath.Optics

Pinhole projection with OIS (optical image stabilisation) principal-point shifts.
-/

namespace ScannerMath

section Optics
variable {F : Type} [OrderedField F]

structure Intrinsics (F : Type) where
  fx : F
  fy : F
  cx : F
  cy : F

structure DynamicOptics (F : Type) where
  ois_dcx : F
  ois_dcy : F
  focal_scale : F

def projectNominal (K : Intrinsics F) (s : F) (p : Vec3 F) : Vec2 F :=
  ⟨(s * K.fx) * (p.x / p.z) + K.cx, (s * K.fy) * (p.y / p.z) + K.cy⟩

def projectWithOIS (K : Intrinsics F) (opt : DynamicOptics F) (p : Vec3 F) : Vec2 F :=
  ⟨(opt.focal_scale * K.fx) * (p.x / p.z) + (K.cx + opt.ois_dcx),
   (opt.focal_scale * K.fy) * (p.y / p.z) + (K.cy + opt.ois_dcy)⟩

theorem ois_aux (a c d : F) : (a + (c + d)) - (a + c) = d :=
  calc (a + (c + d)) - (a + c) = ((a + c) + d) - (a + c) := by rw [← Fld.add_assoc a c d]
    _ = d := Fld.add_sub_cancel_left (a + c) d

/-- The pixel residual between the OIS-shifted projection and the nominal projection (same focal
scale) is exactly the OIS principal-point shift, whatever the landmark position or depth. -/
theorem ois_shift_exact_recovery (K : Intrinsics F) (opt : DynamicOptics F) (p : Vec3 F) :
    (projectWithOIS K opt p).u - (projectNominal K opt.focal_scale p).u = opt.ois_dcx ∧
    (projectWithOIS K opt p).v - (projectNominal K opt.focal_scale p).v = opt.ois_dcy :=
  ⟨ois_aux ((opt.focal_scale * K.fx) * (p.x / p.z)) K.cx opt.ois_dcx,
   ois_aux ((opt.focal_scale * K.fy) * (p.y / p.z)) K.cy opt.ois_dcy⟩

/-- Pixel shift induced by a pure camera X-translation `δtx` is `(s fx) * (δtx / z)`. -/
theorem translation_shift_u_formula (K : Intrinsics F) (s x y z δtx : F) (hz : z ≠ 0) :
    (projectNominal K s ⟨x, y, z⟩).u - (projectNominal K s ⟨x - δtx, y, z⟩).u =
      (s * K.fx) * (δtx / z) :=
  calc (projectNominal K s ⟨x, y, z⟩).u - (projectNominal K s ⟨x - δtx, y, z⟩).u
      = ((s * K.fx) * (x / z) + K.cx) - ((s * K.fx) * ((x - δtx) / z) + K.cx) := rfl
    _ = (s * K.fx) * (x / z) - (s * K.fx) * ((x - δtx) / z) :=
        Fld.add_sub_add_right _ _ _
    _ = (s * K.fx) * (x / z - (x - δtx) / z) := (Fld.mul_sub _ _ _).symm
    _ = (s * K.fx) * (δtx / z) := by rw [Fld.sub_div_sub_same x δtx z hz]

/-- Unlike OIS (which shifts all depths identically), a non-zero lateral translation cannot
produce the same pixel shift at two different depths: equal shifts force equal depths. -/
theorem translation_decouples_across_depth (K : Intrinsics F) (s δtx z1 z2 : F)
    (hsf : s * K.fx ≠ 0) (hdx : δtx ≠ 0) (hz1 : z1 ≠ 0) (hz2 : z2 ≠ 0)
    (h_same_shift : (s * K.fx) * (δtx / z1) = (s * K.fx) * (δtx / z2)) :
    z1 = z2 :=
  Fld.div_left_cancel hdx hz1 hz2 (Fld.mul_left_cancel hsf h_same_shift)

end Optics

end ScannerMath
