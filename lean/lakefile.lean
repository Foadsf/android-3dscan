import Lake
open Lake DSL

package scannermath where
  leanOptions := #[⟨`autoImplicit, false⟩]

@[default_target]
lean_lib ScannerMath

@[default_target]
lean_lib AxiomsCheck
