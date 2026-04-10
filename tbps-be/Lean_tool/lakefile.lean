import Lake
open Lake DSL

package Lean_tool where

require mathlib from git
  "https://github.com/leanprover-community/mathlib4.git" @
  "29dcec074de168ac2bf835a77ef68bbe069194c5"

lean_lib LeanTool where

@[default_target]
lean_exe Mathlib_Construction where
  root := `Mathlib_Construction
  srcDir := "."
