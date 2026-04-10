/-
中文说明：
这个文件是 Lean 侧的数据抽取入口。它负责把用户输入的 theorem/header/proof state
解析成 Lean `Expr`，再转换成项目自己的 `YourExpr` JSON，供 Python 检索端使用。
-/

import Mathlib
import Lean
import Lean.Meta
import Lean.Elab.Term
import Lean.Elab.Command
import Lean.Data.Json
open Lean Elab Term Meta Json

-- 输入归一化：去掉 proof state 里的 `⊢` 前缀。
def normalizeInput (input : String) : String :=
  let trimmed := input.trim
  if trimmed.startsWith "⊢" then
    trimmed.drop 1 |>.trim
  else
    trimmed

def decodeEscapedNewlines (input : String) : String :=
  input.replace "\\n" "\n"

-- 对 proof state 中的局部上下文，先解析成更结构化的声明信息。
structure LocalDeclSpec where
  userName : String
  typeStr  : String
  deriving Inhabited

def trimTrailingEmptyLines : List String → List String
  | [] => []
  | line :: rest =>
      let trimmedRest := trimTrailingEmptyLines rest
      if trimmedRest.isEmpty && line.trim.isEmpty then [] else line :: trimmedRest

def parseLocalDeclLine? (line : String) : Option LocalDeclSpec :=
  match line.splitOn " : " with
  | [] | [_] => none
  | name :: tyParts =>
      let userName := name.trim
      let typeStr := String.intercalate " : " tyParts |>.trim
      if userName.isEmpty || typeStr.isEmpty then none else some { userName, typeStr }

def isIgnorableProofStateLine (line : String) : Bool :=
  line.startsWith "case " || line == "no goals"

-- 某些 pretty-printed 名字里会出现特殊字符，这里统一改写，避免后续 parser 出问题。
def needsSanitization (name : String) : Bool :=
  name.contains '✝'

def insertRenamingByLength (item : String × String) : List (String × String) → List (String × String)
  | [] => [item]
  | head :: tail =>
      if item.fst.length >= head.fst.length then
        item :: head :: tail
      else
        head :: insertRenamingByLength item tail

def sortRenamingsByLength (items : List (String × String)) : List (String × String) :=
  items.foldr insertRenamingByLength []

def normalizePrettyPrintedExpr (input : String) : String :=
  input.replace "univ.pi" "Set.pi Set.univ"

def applyRenamings (input : String) (renamings : List (String × String)) : String :=
  let renamed := renamings.foldl (fun acc (oldName, newName) => acc.replace oldName newName) input
  normalizePrettyPrintedExpr renamed

def sanitizeProofState (decls : List LocalDeclSpec) (goal : String) : List LocalDeclSpec × String :=
  let renamings :=
    decls.enum.foldl
      (fun acc (idx, decl) =>
        if needsSanitization decl.userName then
          acc.concat (decl.userName, s!"_ctx{idx}")
        else
          acc)
      []
      |> sortRenamingsByLength
  let sanitizeDecl (decl : LocalDeclSpec) : LocalDeclSpec :=
    let userName :=
      match renamings.find? (fun (oldName, _) => oldName == decl.userName) with
      | some (_, newName) => newName
      | none => decl.userName
    let typeStr := applyRenamings decl.typeStr renamings
    { userName, typeStr }
  let decls := decls.map sanitizeDecl
  let goal := applyRenamings goal renamings
  (decls, goal)

def normalizeTypeLine (typeStr : String) : String :=
  let ty := typeStr.replace "Type u_" "Type _"
  ty.replace "Sort u_" "Sort _"

-- 下面这些辅助函数用来把 theorem header 形如
-- `(a b : Nat) : a + b = b + a`
-- 这类输入改写成 parser 更容易处理的 `∀ ...` 形式。
def closingBracket? (c : Char) : Option Char :=
  match c with
  | '(' => some ')'
  | '{' => some '}'
  | '[' => some ']'
  | _ => none

def dropLeadingSpaces : List Char → List Char
  | c :: cs => if c.isWhitespace then dropLeadingSpaces cs else c :: cs
  | [] => []

partial def consumeBracketed? (chars : List Char) : Option (String × List Char) :=
  match chars with
  | opening :: rest =>
      match closingBracket? opening with
      | none => none
      | some closing =>
          let rec loop (remaining : List Char) (depth : Nat) (acc : List Char) : Option (String × List Char) :=
            match remaining with
            | [] => none
            | c :: cs =>
                let depth :=
                  if c == opening then depth + 1
                  else if c == closing then depth - 1
                  else depth
                let acc := c :: acc
                if c == closing && depth == 0 then
                  some (String.mk acc.reverse, cs)
                else
                  loop cs depth acc
          loop rest 1 [opening]
  | [] => none

partial def theoremHeaderToForall? (input : String) : Option String := do
  let chars := input.trim.data
  let rec parseBinders (remaining : List Char) (acc : List String) : Option String :=
    let remaining := dropLeadingSpaces remaining
    match remaining with
    | [] => none
    | ':' :: tail =>
        if acc.isEmpty then
          none
        else
          let goal := String.mk (dropLeadingSpaces tail) |>.trim
          if goal.isEmpty then none else some ("∀ " ++ String.intercalate " " acc.reverse ++ ", " ++ goal)
    | c :: _ =>
        match closingBracket? c with
        | none => none
        | some _ =>
            match consumeBracketed? remaining with
            | none => none
            | some (binder, tail) => parseBinders tail (binder :: acc)
  parseBinders chars []

def headConstName? (e : Expr) : Option Name :=
  match e.getAppFn with
  | Expr.const declName _ => some declName
  | _ => none

def isClassType (e : Expr) : CoreM Bool := do
  let env ← getEnv
  match headConstName? e with
  | some declName => pure <| Lean.isClass env declName
  | none => pure false

-- 核心 parser：把字符串解析成 Lean `Expr`。
def parseStringToExpr (input : String) : TermElabM Expr := do
  let env ← getEnv
  match Lean.Parser.runParserCategory env `term input with
  | Except.ok stx => withAutoBoundImplicit do
      withReader ({ · with ignoreTCFailures := true }) do
        elabTerm stx none
  | Except.error err => throwError s!"parser error: {err}"

-- 如果 proof state 里有局部上下文，这里先把局部声明灌进 elaboration 环境。
partial def withLocalDeclSpecs (decls : List LocalDeclSpec) (k : TermElabM Json) : TermElabM Json := do
  match decls with
  | [] => k
  | decl :: rest =>
      let typeExpr ← parseStringToExpr (normalizeTypeLine decl.typeStr)
      let binderInfo := if (← isClassType typeExpr) then BinderInfo.instImplicit else BinderInfo.default
      withLocalDecl (Name.mkSimple decl.userName) binderInfo typeExpr fun _ =>
        withLocalDeclSpecs rest k

-- proof state 允许多行输入：
-- 若干局部假设 + 一行以 `⊢` 开头的目标。
def splitProofState (input : String) : Except String (List LocalDeclSpec × String) := do
  let decoded := decodeEscapedNewlines input
  let lines := trimTrailingEmptyLines (decoded.splitOn "\n")
  if lines.isEmpty then
    throw "input_expr.txt is empty"
  let mut decls : List LocalDeclSpec := []
  let mut goal? : Option String := none
  for line in lines do
    let trimmed := line.trim
    if trimmed.isEmpty then
      pure ()
    else if isIgnorableProofStateLine trimmed then
      pure ()
    else if trimmed.startsWith "⊢" then
      goal? := some (normalizeInput trimmed)
    else
      match parseLocalDeclLine? trimmed with
      | some decl => decls := decls.concat decl
      | none => throw s!"invalid local context line: {trimmed}"
  let some goal := goal?
    | throw "missing goal line starting with ⊢"
  pure <| sanitizeProofState decls goal

/-- 自定义表达式结构：Python 端会按这个 JSON 结构反序列化。 -/
inductive YourExpr where
  | bvar (deBruijnIndex : Nat)
  | fvar (fvarId : String)
  | mvar (mvarId : String)
  | sort (u : String)
  | const (declName : String) (us : List String)
  | app (fn : YourExpr) (arg : YourExpr)
  | lam (binderName : String) (binderType : YourExpr) (body : YourExpr) (binderInfo : String)
  | forallE (binderName : String) (binderType : YourExpr) (body : YourExpr) (binderInfo : String)
  | letE (declName : String) (type : YourExpr) (value : YourExpr) (body : YourExpr) (nonDep : Bool)
  | lit (literal : String)
  | mdata (data : String) (expr : YourExpr)
  | proj (typeName : String) (idx : Nat) (struct : YourExpr)
  deriving ToJson, FromJson, Repr, Inhabited

structure Frame where
  node         : Expr
  childResults : Array YourExpr
  remaining    : List Expr
  deriving Inhabited

-- 获取 `Expr` 的直接子节点，供后面的迭代式遍历使用。
def getChildren (e : Expr) : List Expr :=
  match e with
  | Expr.app f a               => [f, a]
  | Expr.lam _ t b _           => [t, b]
  | Expr.forallE _ t b _       => [t, b]
  | Expr.letE _ t v b _        => [t, v, b]
  | Expr.mdata _ e             => [e]
  | Expr.proj _ _ s            => [s]
  | _                          => []

-- 把已经转换好的子节点重新拼回自定义 `YourExpr`。
def reconstruct (e : Expr) (children : List YourExpr) : YourExpr :=
  match e with
  | Expr.bvar idx              => YourExpr.bvar idx
  | Expr.fvar fvarId           => YourExpr.fvar ((repr fvarId).pretty)
  | Expr.mvar mvarId           => YourExpr.mvar ((repr mvarId).pretty)
  | Expr.sort lvl              => YourExpr.sort ((repr lvl).pretty)
  | Expr.const n us            => YourExpr.const (n.toString) (us.map (fun u => (repr u).pretty))
  | Expr.app _ _ =>
      match children with
      | [f', a'] => YourExpr.app f' a'
      | _        => panic "Unexpected children count in app"
  | Expr.lam bn _ _ bi =>
      match children with
      | [t', b'] => YourExpr.lam (bn.toString) t' b' ((repr bi).pretty)
      | _        => panic "Unexpected children count in lam"
  | Expr.forallE bn _ _ bi =>
      match children with
      | [t', b'] => YourExpr.forallE (bn.toString) t' b' ((repr bi).pretty)
      | _        => panic "Unexpected children count in forallE"
  | Expr.letE dn _ _ _ nd =>
      match children with
      | [t', v', b'] => YourExpr.letE (dn.toString) t' v' b' nd
      | _            => panic "Unexpected children count in letE"
  | Expr.lit lit              => YourExpr.lit ((repr lit).pretty)
  | Expr.mdata data _ =>
      match children with
      | [e'] => YourExpr.mdata ((repr data).pretty) e'
      | _    => panic "Unexpected children count in mdata"
  | Expr.proj tn idx _  =>
      match children with
      | [s'] => YourExpr.proj (tn.toString) idx s'
      | _    => panic "Unexpected children count in proj"

-- 迭代式而非递归式地转换表达式，避免超深表达式直接爆栈。
partial def exprToYourExprIter (e : Expr) (maxDepth : Nat := 1000) : MetaM YourExpr := do
  let mut stack : List Frame := []
  stack := [{ node := e, childResults := #[], remaining := getChildren e }]
  while !stack.isEmpty do
    if stack.length > maxDepth then
      throwError "Iteration depth exceeded threshold"
    let top := stack.head!
    match top.remaining with
    | child :: rest =>
        stack := { top with remaining := rest } :: stack.tail!
        stack := { node := child, childResults := #[], remaining := getChildren child } :: stack
    | [] =>
        let result := reconstruct top.node (top.childResults.toList)
        stack := stack.tail!
        if stack.isEmpty then
          return result
        else
          let parent := stack.head!
          let updatedParent := { parent with childResults := parent.childResults.push result }
          stack := updatedParent :: stack.tail!
  unreachable!

def parseSingleExprWithFallback (inputStr : String) : TermElabM (String × Expr) := do
  let normalized := normalizeInput inputStr
  try
    let e ← parseStringToExpr normalized
    pure (normalized, e)
  catch _ =>
    match theoremHeaderToForall? normalized with
    | some rewritten =>
        let e ← parseStringToExpr rewritten
        pure (rewritten, e)
    | none => throwError "parser error: unsupported theorem header format; use a term like `∀ ...`, a theorem header, or a proof state with `⊢`"

-- 处理单条 theorem/term 输入。
def processSingleProp (inputStr : String) : TermElabM Json := do
  let (normalized, e) ← parseSingleExprWithFallback inputStr
  let e := (← instantiateMVars e)
  let dbgStr := e.dbgToString
  let yourExpr ← exprToYourExprIter e 1000
  let resultJson : Json := Json.mkObj [
    ("input_str", Json.str normalized),
    ("expr_dbg", Json.str dbgStr),
    ("your_expr", toJson yourExpr),
    ("expr_cse_json", Json.null)
  ]
  pure resultJson

-- 处理 proof state 输入；会先恢复局部上下文，再解析目标。
def processProofState (inputStr : String) : TermElabM Json := do
  let (decls, goal) ←
    match splitProofState inputStr with
    | .ok result => pure result
    | .error err => throwError err
  withLocalDeclSpecs decls do
    let e ← parseStringToExpr goal
    let e := (← instantiateMVars e)
    let dbgStr := e.dbgToString
    let yourExpr ← exprToYourExprIter e 1000
    let resultJson : Json := Json.mkObj [
      ("input_str", Json.str goal),
      ("expr_dbg", Json.str dbgStr),
      ("your_expr", toJson yourExpr),
      ("expr_cse_json", Json.null)
    ]
    pure resultJson


syntax (name := parseAndWriteCmd) "parse_and_write " str str : command

-- 命令层包装：从文件读取输入，解析，再把 JSON 写到输出文件。
elab_rules : command
| `(parse_and_write $inS:str $outS:str) => do
  let inPath  : String := inS.getString
  let outPath : String := outS.getString
  let inputStr ← IO.FS.readFile inPath
  let inputStr := inputStr.trim
  let json ← Lean.Elab.Command.runTermElabM (fun _ =>
    if inputStr.contains '⊢' then processProofState inputStr else processSingleProp inputStr)
  logInfo m!"[parse_and_write] input = {inPath}, output = {outPath}"
  IO.FS.writeFile outPath (toString json)


-- 通过临时 Lean 文件调用当前模块，方便被外部脚本以子进程方式驱动。
def runViaLeanSubprocess (inPath outPath : String) : IO Unit := do
  let tmp : System.FilePath := (System.FilePath.mk ".__parse_and_write_tmp").withExtension "lean"
  let thisModule := "Mathlib_Construction"
  let content :=
s!"import {thisModule}
open Matroid
set_option maxRecDepth 100000
parse_and_write \"{inPath}\" \"{outPath}\"
"
  IO.FS.writeFile tmp content

  let lake := if System.Platform.isWindows then "lake.exe" else "lake"
  let child ← IO.Process.spawn {
    cmd := lake,
    args := #["env", "lean", tmp.toString],
    stdout := .inherit, stderr := .inherit
  }
  let code ← child.wait

  try IO.FS.removeFile tmp catch _ => pure ()
  if code != 0 then
    throw <| IO.userError s!"`lake env lean` exit code {code}"

-- Python 默认调用的主入口：从 `input_expr.txt` 生成 `expr_output.json`。
def main : IO Unit := do
  let inFile  := "input_expr.txt"
  let outFile := "expr_output.json"
  IO.println s!"[runner] generating {outFile} from {inFile}..."
  runViaLeanSubprocess inFile outFile
  IO.println s!"[runner] done: {outFile}"
