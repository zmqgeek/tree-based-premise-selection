import Lake
open Lake DSL

-- 中文说明：
-- 这里定义 Lean_tool 工程，并把 `Mathlib_Construction` 作为默认可执行文件。
package Lean_tool where

require mathlib from git
  "https://github.com/leanprover-community/mathlib4.git" @
  "29dcec074de168ac2bf835a77ef68bbe069194c5"

lean_lib LeanTool where

@[default_target]
lean_exe Mathlib_Construction where
  root := `Mathlib_Construction
  srcDir := "."
