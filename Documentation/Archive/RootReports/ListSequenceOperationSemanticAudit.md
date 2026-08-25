# List and Sequence Operation Semantic Audit

## Scope and evidence

This is a read-only audit of the current `SharedLibraries` implementation.
No production source, test, or runtime behavior was changed.

Primary evidence:

- `EMathicaMathCore/.../SemanticCore/Expr.swift`
- `EMathicaMathCore/.../CASCore/CASEvaluation.swift`
- `EMathicaMathCore/.../SemanticCore/SequenceSemanticIR.swift`
- `EMathicaMathCore/.../SemanticCore/SequenceDefinition.swift`
- `EMathicaMathCore/.../SemanticCore/SequenceExpansion.swift`
- `EMathicaWorkspaceKit/.../StructuredInput/CollectionSemanticRouting.swift`
- `EMathicaWorkspaceKit/.../Suggestion/SequenceSuggestionProvider.swift`
- `CollectionFoundationTests`, `SequenceSemanticIRTests`, and `SequenceExpansionTests`

## 1. Current architecture

```text
[1,2,3]
  -> MathNodeSemanticLowering
  -> SemanticValue.expr(Expr.collection(FiniteCollection))
  -> CASEvaluator

[1,2,3,...]
  -> MathNodeSemanticLowering
  -> SemanticValue.sequence(SequenceSemanticIR.preview)
  -> suggestion / explicit sequence creation

SequenceDefinition(a_n = f(n))
  -> explicit finite SequenceExpansionRequest
  -> SequenceExpansionEngine
  -> FiniteCollection
  -> optional MathObject.collection

binary structured operation
  -> SemanticOperationBuilder
  -> OperationSemanticResolver
  -> Expr or SetDefinition
```

`CollectionSemanticRouter` only identifies the destination (`expression`,
`list`, `sequence`, or `set`). It does not evaluate or dispatch collection
operations.

## 2. List model: `Expr.collection` / `FiniteCollection`

### Representation and identity

`FiniteCollection` wraps `[Expr]`, and `Expr.collection(FiniteCollection)` is
the only current List semantic representation. Its documented contract is a
finite, ordered collection; array equality/hash/Codable preserve both order
and duplicate elements. Therefore `[1,1,2]` differs from `[1,2,1]` and no
deduplication is performed. Empty and mixed-element lists are valid.

This is List semantics, not Set semantics:

| Property | `Expr.collection` | `SetDefinition` |
| --- | --- | --- |
| Order | Preserved | Not a semantic property |
| Duplicate elements | Preserved | Collapsed only where set semantics apply |
| Value form | Finite `[Expr]` | Set algebra / predicates / spaces |
| Evaluation | CAS collection rules | `SetEvaluator` |

### Existing List operations

`CASEvaluator` is the owner of List evaluation after an expression has already
been constructed.

| Operation | Current behavior | Boundary |
| --- | --- | --- |
| `+` | Element-wise for equal-length lists; one non-list operand is broadcast | Length mismatch is a failure; multiple non-list operands are unsupported |
| `*` | Element-wise for equal-length lists; one non-list operand is broadcast | Same length rule; List times tuple/vector has a dedicated scaling path |
| `-` | Lowers as `add(lhs, negate(rhs))`, but collection negation has no element-wise evaluator | Usually remains unevaluated for List operands |
| `/` | No List division rule | Only numeric division is evaluated; List cases remain unevaluated |
| `^` | No List power rule | Only numeric base/exponent cases are evaluated |
| `sum(list)` | Folds with `Expr.add`; empty list is `0` | Requires an exactly evaluated List |
| `product(list)` | Folds with `Expr.multiply`; empty list is `1` | Requires an exactly evaluated List |
| `length(list)` / `count(list)` | Exact finite element count | Requires an exactly evaluated List |
| `concat(left,right)` | Concatenates two exactly evaluated Lists, preserving order/duplicates | Not a general binary algebra operation |
| `⊕` | Lowers to `Expr.function(.custom("concat"), ...)` | It evaluates only when both operands are exact Lists |

Normalizing and substituting recurse into list elements without changing list
structure. `ExpressionSimplifier` currently returns a collection unchanged;
it does not simplify individual elements on its own.

The existing test suite covers list construction, Codable, nesting, element
categories, pointwise add/multiply, broadcasting, mismatched lengths,
concatenation, aggregate functions, substitution, and collection/vector
multiplication. It does not define List subtraction, division, exponentiation,
indexing, slicing, comparison, or lazy behavior.

## 3. Sequence model

### Two separate stages

`SequenceSemanticIR` is transient semantic intent. It stores either:

- `preview(prefix:hasEllipsis:)`, or
- `formula(variable:expression:)`.

It also carries an optional domain and a `candidate`/`confirmed` status. The
type explicitly has no evaluator, recurrence model, infinite expansion, or
CAS semantics.

`SequenceDefinition` is a persistent user object: name, index symbol, formula,
and domain. It is stored as a `.sequence` `MathObject`, but it is not an
`Expr` case and is not exposed as a `CASEvaluation` value.

### Evaluation and expansion

The only implemented sequence execution is explicit, eager finite expansion:

```text
SequenceDefinition + finite integer range + nonzero step
  -> substitute index symbol for each integer
  -> ExpressionSimplifier + finite power simplification
  -> FiniteCollection
```

`SequenceExpansionEngine` rejects an invalid direction or zero step and does
not recurse, memoize, evaluate an infinite domain, or retain a lazy stream.
The resulting `FiniteCollection` may be inserted as a separate `.collection`
workspace object. This conversion is deliberate and is not an implicit
coercion during ordinary semantic lowering.

### Indexing and arithmetic

There is no first-class sequence indexing operation. Input such as `a_n` is a
symbol-shaped *candidate* recognized by `SequenceSuggestionProvider`; it is
not a lookup/evaluation of `a[n]`. There is likewise no Sequence addition,
subtraction, multiplication, division, concatenation, or scalar arithmetic.

`SemanticValue.sequence` cannot satisfy the current resolver's expression
operand requirement. Consequently a direct operation involving a sequence IR
is diagnosed as unsupported rather than being expanded or coerced to a List.

## 4. Current binary-operator ownership

| Operator | List operands | Sequence operands | Scalar `Expr` operands | Current owner |
| --- | --- | --- | --- | --- |
| `+` | Builds `Expr.add`; CAS has List pointwise/broadcast rules | Resolver has no Sequence rule | Builds `Expr.add` | Resolver constructs; CAS evaluates |
| `-` | Builds add/negate; no List-negation rule | Unsupported | Builds add/negate | Resolver constructs; CAS evaluates ordinary scalar case |
| `*` | Builds `Expr.multiply`; CAS has pointwise/broadcast/vector rules | Unsupported | Builds `Expr.multiply` | Resolver constructs; CAS evaluates |
| `/` | Builds `Expr.divide`; List case unevaluated | Unsupported | Builds `Expr.divide` | Resolver constructs; CAS evaluates numeric case |
| `^` | Builds `Expr.power`; List case unevaluated | Unsupported | Builds `Expr.power` | Resolver constructs; CAS evaluates numeric case |
| `⊕` | Builds `custom("concat")`; exact List pair concatenates | Unsupported | Builds the same custom function but normally remains unevaluated | Resolver constructs; CAS handles exact List pair |

Set operators are intentionally separate: `∪`, `∩`, and `\\` are resolved to
`SetDefinition` / `SetExpression`, never to `Expr.collection`.

## 5. Recommended future architecture

### Recommendation: Option A — extend `OperationSemanticResolver` with policies

Keep one pure MathCore operation-dispatch boundary, but add narrowly scoped
policy components behind `OperationSemanticResolver` rather than creating a
WorkspaceKit router or a second top-level dispatcher.

```text
MathNodeSemanticLowering
  -> SemanticOperationBuilder
  -> OperationSemanticResolver
       -> scalar Expr policy
       -> List policy (FiniteCollection / Expr.collection)
       -> Set policy (existing SetDefinition / SetExpression)
       -> Sequence policy (future lazy sequence semantics)
  -> SemanticValue
```

Why this is preferable:

1. Operand categories are already visible in `SemanticOperand`; no MathNode,
   raw text, Workspace, CAS execution, or renderer dependency is needed.
2. The resolver remains the single decision point for an ambiguous operator
   such as `+` or `⊕`.
3. List and Sequence rules can be independently conservative without making
   `CollectionSemanticRouter` an evaluator or duplicating Set dispatch.
4. CAS remains responsible for evaluation of an already-created `Expr`; it
   should not decide whether a source-level operand was a List or Sequence.

The policies should return existing semantic values plus diagnostics only.
They should not invoke `CASEvaluator`, `SequenceExpansionEngine`, or workspace
object lookup. For a future sequence algebra, introduce an explicit lazy
sequence-operation semantic form first; do not silently expand a sequence into
a finite list just to satisfy an operator.

## 6. Suggested migration order

1. Specify List semantics for `-`, `/`, `^`, broadcasting, and `⊕`, including
   exact diagnostic behavior and length/dimension compatibility.
2. Add resolver-level List policy tests that distinguish construction from CAS
   evaluation.
3. Define a first-class lazy sequence operation/result model and explicit
   indexing contract before allowing any sequence operand in the resolver.
4. Add a conservative Sequence policy: unsupported until an operation has an
   explicit symbolic/lazy meaning.
5. Only then migrate individual direct lowering branches; retain legacy
   character-stream fallbacks and parity tests during the transition.

## 7. Migration risks and non-goals

- Do not equate `FiniteCollection` with a Set: order and duplicates are part of
  current List identity.
- Do not make `⊕` mean List concatenation before validating both operand
  categories; it is currently a generic custom function at lowering time.
- Do not infer a finite expansion for a sequence from an arithmetic expression;
  bounds, direction, and step are explicit user choices.
- Do not move collection CAS evaluation into WorkspaceKit or move sequence
  suggestion/UI logic into MathCore.
- Do not treat the current `a_n` candidate as a resolved sequence reference or
  indexing syntax.
- No source code was changed by this audit.
