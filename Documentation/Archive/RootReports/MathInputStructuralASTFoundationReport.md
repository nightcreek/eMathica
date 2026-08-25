# Phase 5K-5B — MathInput Structural AST Foundation

## Scope

本阶段只增强 MathInput 的语法结构保留能力。没有新增 Set/List/Sequence 语义判断，也没有修改 CAS、SetEvaluator、Plane Renderer、Sampling 或 SetArtifact。

## Architecture

```mermaid
flowchart TD
    U[User input] --> P[MathInput SimpleMathParser]
    P --> A[MathNode sequence / template / syntax]
    A --> S[MathNodeStructuralParser]
    S --> R[SourceSerializer / LatexMathRenderer]
    S --> F[MathFormulaProjection]
    F --> D[FormulaDisplay projection]
    S --> L[SemanticLowering compatibility view]
    L --> V[Existing semantic classification]
```

`MathNode.syntax` 是新增的语法容器，包含：

- `bracketCollection([MathNode])`
- `binaryOperator(operatorSymbol:lhs:rhs:)`
- `ellipsis(String)`，保留 `...` 或 `…`
- `specialSymbol(String)`，例如 `∪`、`∩`、`∧`、`∨`、`¬`

这些节点不表达集合、列表或序列的数学类型。它们只保留用户输入的结构和符号。

## Modified / added files

### Added

- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathNodeStructuralParser.swift`
  - 在既有字符/模板 AST 上建立 bracket、binary operator、ellipsis 和 special-symbol 结构。
- `SharedLibraries/EMathicaMathInputKit/Tests/EMathicaMathInputCoreTests/MathInputStructuralASTTests.swift`
  - AST 结构、Codable round trip、序列化和 FormulaDisplay projection 覆盖。

### Modified

- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift`
  - 新增 `MathNodeSyntax` 和 `MathNode.syntax`。
  - 新增 syntax-only convenience constructors、debug 输出、编辑空值判断和 `flattenedForSemanticLowering` 兼容视图。
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Serialization/MathEditorSerialization.swift`
  - Parser 输出结构化节点。
  - 支持 `\cup`、`\cap`、`\setminus`、`\land`、`\lor`、`\lnot`、`\ldots` 等语法命令。
  - Latex/source/compute serializer 保留结构节点。
  - source mode 将单反斜线作为 difference operator 保留。
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/MathFormulaProjection.swift`
  - 将 bracket syntax 投影为既有 brackets template，将 binary/special/ellipsis 投影为既有 FormulaDisplay 可消费的结构。
- `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Engine/MathEditorEngine.swift`
  - 为 syntax node 增加既有脚本基底校验的穷举兼容分支。
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/MathNodeSemanticLowering.swift`
  - lowering 入口消费 `flattenedForSemanticLowering`，因此继续由 SemanticLowering 负责 Set/List/Sequence 分类；没有新增语义规则。
- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Keyboard/FormulaEditorView.swift`
  - 结构节点作为一个语法 token 显示，并保留 token 级命中区域。

## Preserved examples

```text
[1,2,3]
→ sequence([
     syntax(bracketCollection([1, ,, 2, ,, 3]))
  ])

A∪B
→ sequence([
     syntax(binaryOperator("∪", lhs: A, rhs: B))
  ])

[1,2,3,...]
→ bracketCollection(..., syntax(ellipsis("...")))
```

The semantic layer can call `flattenedForSemanticLowering` and receives the legacy character/operator stream (`[`, `]`, commas, operator text, and ellipsis text). This is a compatibility adapter, not a Set classification step.

## Codable and compatibility

- Existing `MathNode` enum cases remain unchanged; `syntax` is additive.
- Synthesized Codable decoding continues to read old documents containing only the original cases.
- New documents can persist syntax nodes and decode them losslessly.
- `MathFormula` and FormulaDisplay public protocols were not expanded. Projection reuses existing sequence, operator, template, and raw-latex cases, avoiding a second display AST.
- Imported structural nodes are currently atomic for editor cursor navigation. Future structural editing can add child cursor paths without changing semantic ownership.

## Test / build result

- `swift build` for `SharedLibraries/EMathicaMathInputKit`: source modules compiled, including the new AST parser, serializer and projection.
- `swift build` for `SharedLibraries/EMathicaWorkspaceKit`: completed successfully after the semantic compatibility adapter and editor token case were added.
- `swift test --filter MathInputStructuralASTTests`: test compilation is currently blocked by pre-existing unrelated test/API mismatches in `FormulaDisplayBridgeTests.swift` and `MathFormulaProjectionTests.swift` (their `MathTemplateFormula.fields` and `TemplateNode.fields` calls still use the old array-shaped API). No diagnostic was emitted from the new structural test file before the existing test target failed.

## Migration impact

No CAS, Set, Plane, Sampling, persistence document schema, or artifact lifecycle migration is required. The only semantic-layer change is an explicit flattening boundary so existing lowering behavior remains stable while MathInput begins preserving syntax structure.

