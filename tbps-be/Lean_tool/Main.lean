-- 中文说明：
-- 这是 Lake 初始化时带的示例入口，当前检索主流程并不依赖它；
-- 真正被 Python 调用的是 `Mathlib_Construction.lean` 里的可执行目标。
import LeanTool

def main : IO Unit :=
  IO.println s!"Hello, {hello}!"
