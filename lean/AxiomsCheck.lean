import ScannerMath
import Lean

/-!
# AxiomsCheck

Fails the build if any ScannerMath theorem depends on an axiom outside Lean's standard three
(propext, Quot.sound, Classical.choice) or on the placeholder-proof axiom.  Part 1 checks the
headline theorems by name (a rename breaks the build); part 2 sweeps every theorem in the
ScannerMath namespace; part 3 prints the human-readable report that CI also greps.
-/

open Lean Meta in
def allowedAxioms : List Name := [``propext, ``Quot.sound, ``Classical.choice]

open Lean Meta in
def headlineTheorems : List Name :=
  [``ScannerMath.SE3.comp_act,
   ``ScannerMath.SE3.inv_left,
   ``ScannerMath.rig_wide_chain_exact,
   ``ScannerMath.ois_shift_exact_recovery,
   ``ScannerMath.translation_shift_u_formula,
   ``ScannerMath.translation_decouples_across_depth,
   ``ScannerMath.stereo_disparity_bound,
   ``ScannerMath.stereo_depth_recovery,
   ``ScannerMath.scanline_time_mono,
   ``ScannerMath.scanline_time_bounds,
   ``ScannerMath.imu_preint_exact_zero,
   ``ScannerMath.imu_preint_translation_invariance,
   ``ScannerMath.photometric_ambient_cancel,
   ``ScannerMath.photometric_gram_psd,
   ``ScannerMath.photometric_gram_zero_implies_orth,
   ``ScannerMath.photometric_wls_uniqueness,
   ``ScannerMath.tsdf_preserves_truncation,
   ``ScannerMath.tsdf_fixed_point,
   ``ScannerMath.tsdf_zero_crossing_invariant]

open Lean Meta in
#eval show MetaM Unit from do
  for n in headlineTheorems do
    let axs ← collectAxioms n
    let bad := axs.toList.filter (fun a => !(allowedAxioms.contains a))
    unless bad.isEmpty do
      throwError "{n} depends on disallowed axioms: {bad}"

open Lean Meta in
#eval show MetaM Unit from do
  let env ← getEnv
  let mut checked : Nat := 0
  for (n, ci) in env.constants.map₁.toList do
    if (`ScannerMath).isPrefixOf n then
      match ci with
      | .thmInfo _ =>
        let axs ← collectAxioms n
        let bad := axs.toList.filter (fun a => !(allowedAxioms.contains a))
        unless bad.isEmpty do
          throwError "{n} depends on disallowed axioms: {bad}"
        checked := checked + 1
      | _ => pure ()
  if checked < 60 then
    throwError "axiom sweep saw only {checked} theorems; expected the whole development"
  logInfo m!"axiom sweep: {checked} theorems in namespace ScannerMath use only standard axioms"

#print axioms ScannerMath.SE3.comp_act
#print axioms ScannerMath.SE3.inv_left
#print axioms ScannerMath.rig_wide_chain_exact
#print axioms ScannerMath.ois_shift_exact_recovery
#print axioms ScannerMath.translation_shift_u_formula
#print axioms ScannerMath.translation_decouples_across_depth
#print axioms ScannerMath.stereo_disparity_bound
#print axioms ScannerMath.stereo_depth_recovery
#print axioms ScannerMath.scanline_time_mono
#print axioms ScannerMath.scanline_time_bounds
#print axioms ScannerMath.imu_preint_exact_zero
#print axioms ScannerMath.imu_preint_translation_invariance
#print axioms ScannerMath.photometric_ambient_cancel
#print axioms ScannerMath.photometric_gram_psd
#print axioms ScannerMath.photometric_gram_zero_implies_orth
#print axioms ScannerMath.photometric_wls_uniqueness
#print axioms ScannerMath.tsdf_preserves_truncation
#print axioms ScannerMath.tsdf_fixed_point
#print axioms ScannerMath.tsdf_zero_crossing_invariant

