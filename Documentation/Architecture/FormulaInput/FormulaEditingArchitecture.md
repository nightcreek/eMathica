# Formula Editing Architecture

Status: current long-term behavior specification  
Scope: eMathica mathematical formula editing semantics  
Authority: this document defines user-visible editing behavior; it does not
change the MathInput AST or prescribe a renderer implementation.

## 1. Mathematical Editing Model

Formula editing is semantic editing, not string editing. The editor state is
the combination of:

```text
Mathematical AST
        +
Editor State
        +
Cursor Position
```

The responsibilities are separated as follows:

| Layer | Responsibility |
| --- | --- |
| Mathematical AST | Mathematical meaning and structural relationships. |
| Editor State | Cursor, selection, active placeholders, and editing mode. |
| FormulaDisplayDocument | A display projection of semantic content and editor markers. |
| EditableMathBox | A display/editing projection consumed by layout and rendering. |
| Renderer | Drawing only; it never interprets or mutates editing state. |

The AST is the semantic source of truth. LaTeX, display markup, box trees, and
rendered pixels are projections and must not become a second editing model.

## 2. Mathematical Semantic Input Rules

Every input path must normalize into a mathematical semantic node before it
enters the editor AST. This applies equally to the formula keyboard, hardware
keyboard, paste, LaTeX/source input, and programmatic structure commands.

| Input forms | Normalized semantic form |
| --- | --- |
| `/`, `÷`, `\\frac{}{}` | `frac(numerator, denominator)` |
| `sin`, `\\sin`, `sin()` | `sin(argument)` |
| `cos`, `\\cos`, `cos()` | `cos(argument)` |
| `log`, `ln`, `log_e`, `lg`, `log_10` | `log(argument, base)` according to canonicalization |
| `exp` | `exp(argument)` |
| `√`, `sqrt`, `\\sqrt{}` | `sqrt(radicand)` |
| `x^2`, `x^{2}` | `pow(base, exponent)` |
| `x_1`, `x_{1}` | `subscript(base, subscript)` |

The following are not valid final semantic representations:

```text
raw "/"
raw "√"
raw "sin"
```

Literal characters remain valid inside a semantic symbol or number node. They
must not be used to represent a structure that has a corresponding semantic
node.

## Mathematical Semantic Input Grammar

This grammar defines the semantic language accepted by eMathica's input
normalization layer. It describes mathematical meaning and editor behavior; it
is not a LaTeX string grammar and it does not require the AST to be serialized
as text.

### Canonicalization model

Every mathematical input follows three distinct layers:

    Input Alias
          ↓
    Canonical Semantic AST
          ↓
    Display Representation

Input aliases are accepted spellings. The canonical AST stores mathematical
meaning, not the spelling chosen by the user. The display representation is
selected later by the presentation and renderer policy. These layers must not
be conflated.

For example, ln(x) may normalize to log(x, e), while the display policy chooses
to show ln(x). The AST does not need to store the display spelling.

### AST naming and representation

Node names use stable, LaTeX-like mathematical vocabulary:

- **frac**, **sqrt**, **pow**
- **sin**, **cos**, **arcsin**, **arccos**, **arctan**, **log**, **exp**
- **add**, **sub**, **neg**, **mul**, **cdot**, **times**, **div**

The names describe semantic constructors. For example, a fraction is:

    frac(numerator, denominator)

It is not the literal source string:

    \frac{x}{y}

Likewise, multiplication is represented by mul(x, y) rather than by a
class-style wrapper name or by a string containing an operator glyph.

### 1. Atomic types

The grammar has four basic atomic categories:

- **number** — an integer numeric literal.
- **decimal** — a numeric literal containing a decimal separator.
- **variable** — a user or system symbol that can participate in expressions.
- **constant** — a catalogued mathematical constant such as π, e, or i.

The period is always the decimal separator in numeric input:

    2.5

is one decimal value. It is never interpreted as implicit multiplication
between 2 and 5. A standalone period or an incomplete decimal remains an
editor input state until it becomes a valid decimal or is removed.

### Symbol vocabulary

These symbols have semantic meanings and must not be lowered to ordinary text:

| Input | Semantic node |
| --- | --- |
| . | decimal separator |
| ⋅ | cdot |
| × | times |
| % | percent |
| ' | derivative |

The symbol is normalized at the semantic boundary. Its glyph, localized
presentation, and keyboard label are separate display concerns.

### 2. Operator grammar

The core operator vocabulary is:

| Input meaning | Semantic form |
| --- | --- |
| addition | add(a, b) |
| subtraction | sub(a, b) |
| unary minus | neg(a) |
| multiplication | mul(a, b) |
| centered dot | cdot(a, b) |
| multiplication sign | times(a, b) |
| division | div(a, b) |
| exponentiation | pow(a, b) |

sub and neg are different operations. For:

    -a^2

the required interpretation is:

    neg(
        pow(a, 2)
    )

It must not become pow(neg(a), 2). Explicit grouping changes the meaning:

    (-a)^2

has pow(group(neg(a)), 2) semantics.

Unless a future specification overrides a particular operator, precedence is
ordered from highest to lowest as follows:

1. postfix structures such as percent and derivative;
2. exponentiation (pow), right associative;
3. unary negation (neg);
4. explicit and implicit multiplication, centered dot, multiplication sign,
   and division;
5. addition and subtraction;
6. relations and membership;
7. contextual separators such as comma and colon.

Parentheses and other delimiters always bind their enclosed semantic structure
before the surrounding operators are considered.

### 3. Implicit multiplication rules

Implicit multiplication is a semantic operation, not a missing character.
The same rule applies to 2a, ax, and function-looking input such as asin(x):
they are semantic candidates, not permission for the parser to guess.

1. Adjacent coordinate-style variables are multiplied by default:

       xy

   normalizes to mul(x, y) when x and y are separate variable symbols.

2. A number followed by a resolved function is multiplication:

       2sin(x)

   normalizes to mul(2, sin(x)).

3. An unknown variable after a number must not be silently guessed. For:

       2a

   the editor presents the relevant candidate, such as slide(a), and does not
   emit mul(2, a) until the user selects that interpretation.

4. Multi-character input is ambiguous when it can be one symbol or several
   multiplied symbols. For:

       ax

   the candidate presentation may include slide(a) and slide(ax).

5. Function-looking input is also ambiguous when several interpretations are
   valid. For:

       asin(x)

   candidates may include slide(a) and func=asin()/arcsin(). The function
   candidate is one semantic choice with two accepted input spellings, not two
   different functions.

slide(...) and func=... above are UI candidate labels, not AST nodes. The
normalizer must not choose an interpretation merely because it is convenient
for the parser. The selected candidate is then normalized into the canonical
semantic AST described below.

### 4. Function resolution

Function resolution follows this order:

1. built-in canonical function and alias resolution;
2. an existing user-defined function;
3. an existing variable binding;
4. an unresolved candidate set requiring user choice.

Built-in functions are recognized before user bindings. For example, sin(x)
must be normalized as sin(x) even if a variable named sin is present.

If a(x) = x^2 already exists, a(x) is normalized directly as a function
application. If a is only a variable, the input remains ambiguous between
variable use and application until the applicable context resolves it. Unknown
input exposes candidates rather than silently creating a function.

Resolved functions use semantic forms such as:

    sin(x)

or, for a user-defined name:

    func(a, x)

The function name and argument fields remain structurally distinct for
editing, cursor navigation, and deletion.

#### 4.1 Function aliases

Function aliases are input spellings, not separate mathematical functions.
Alias normalization happens before AST creation. Once the user selects a
function structure, the alias is discarded and only the canonical semantic
identity remains:

| Input alias | Canonical semantic function |
| --- | --- |
| asin | arcsin |
| acos | arccos |
| atan | arctan |

For example:

    asin(x)

normalizes to the single canonical structure:

    arcsin(x)

The backend AST and frontend display both use arcsin(x). The alias asin is not
retained as semantic metadata and must not reappear in saved content or display.
The same rule applies to acos/arccos and atan/arctan: the canonical function is
the only semantic representation.

#### 4.2 Logarithm canonicalization

Logarithm spellings are canonicalized by their mathematical base. The AST uses
one log semantic form with an argument and an optional or explicit base:

| Input | Canonical semantic AST | Preferred display |
| --- | --- | --- |
| ln(x) | log(x, e) | ln(x) |
| log_e(x) | log(x, e) | ln(x) |
| lg(x) | log(x, 10) | lg(x) |
| log_10(x) | log(x, 10) | lg(x) |

The AST must not contain separate ln or lg semantic nodes. Those names are
input aliases or display choices.

An unqualified log(x) retains the default-base meaning:

    log(x, default)

Here default is a semantic indication that the base is not explicitly
specified; it must not be silently rewritten to log(x, 10). The applicable
mathematical domain or user configuration may define the default base. Its
display remains log(x).

Arbitrary-base logarithms use the same structure:

    log_b(x)  ->  log(x, b)
    log_2(x)  ->  log(x, 2)

The display layer may render these as log_b(x) and log_2(x), respectively,
without creating additional AST function identities.

### 5. Parentheses and delimiters

The user-visible delimiters are (), [], and paired ||. Braces are not a
user-facing grouping delimiter:

    {}

is reserved for internal LaTeX-like argument notation and structural
serialization. It must not become a normal editor delimiter.

#### 5.1 Parentheses

Parentheses serve three contextual roles:

- ordinary grouping;
- a function argument list;
- a two-dimensional point.

Typing ( creates a paired editor structure:

    ()

The auto-pairing or auto-wrapping behavior stops at a comma or an equals sign;
the editor must not wrap unrelated following input across those boundaries.
The surrounding semantic context decides whether (a+b) is a group, (x,y) is a
point, or f(x) is a function argument.

#### 5.2 Square brackets

Square brackets represent a list:

    [1,2,3]

normalizes to:

    list(
        1,
        2,
        3
    )

The list owns its element fields and comma separators. It is not an ordinary
group with visually different delimiters.

#### 5.3 Absolute-value bars

A paired | delimiter represents absolute value:

    |x|

normalizes to abs(x). The same syntax must not be interpreted as a set-builder
delimiter. Set-builder notation using { x | ... } is outside this language.

The absolute-value delimiter and the editor cursor are unrelated concepts. For:

    abs(x)

the AST contains only the abs structure. A cursor inside its argument is
editor state, for example:

    EditorState.cursor = inside abs argument

The blinking cursor is a front-end projection of that state. It is never
stored as the | character, as an AST child, or as mathematical content.

### 6. Collection and set model

Collections are represented through predicates and set operations rather than
by a dedicated set-builder node. There is no setBuilder semantic node in the
language. eMathica does not accept:

    {x | x>0}

as user-facing set-builder input. A predicate such as:

    x > 0

denotes the collection of values satisfying the predicate x > 0 when used in a
collection context. Intersections and unions are semantic operations:

    (x>-1) ∩ (x<0)

normalizes to an intersection of the two predicate expressions, while:

    (x<0) ∪ (x>1)

normalizes to their union.

Relational operators such as >, <, ≥, and ≤ produce predicate structures.
They are not implicit multiplication and must retain their relational meaning.

### 7. Comma rules

Comma interpretation is contextual:

- inside [], comma separates list elements;
- inside (), comma may separate point coordinates or function arguments;
- after a resolved function name, comma separates that function's arguments.

Examples:

    (x,y)

is a point:

    point(x, y)

whereas a resolved f(x,y) is a function application with two arguments. If
the function name is not resolved, the editor presents candidates such as
slide(f) and func=f(x,y) rather than guessing.

Nested point lists preserve both structures:

    [(1,2),(3,4)]

normalizes to:

    list(
        point(1, 2),
        point(3, 4)
    )

### 8. Colon rules

A colon is a naming or definition operator, never a ratio operator.

    a:3

normalizes to:

    define(a, 3)

Collection definitions use the same boundary:

    A:x>0

normalizes to a named predicate definition. Ratio notation must use the
fraction or division operations instead of colon.

### 9. fraction input

The input forms /, ÷, the LaTeX-like frac form, and the structural frac
command all normalize to frac.

fraction insertion is cursor-aware. Given:

    a|+b+c

inserting / produces:

    frac(
        a,
        placeholder
    )+b+c

The operand immediately before the cursor becomes the numerator, a denominator
placeholder is created, and the cursor moves into that placeholder. Operand
selection is semantic and must not be implemented as a character-count
heuristic.

#### 9.1 frac and div boundary

The editor structure for /, ÷, and the frac command is always:

    frac(numerator, denominator)

frac represents an editable mathematical structure and supplies the fields
needed for mathematical layout. div is reserved for a computational or CAS
lowering of binary division:

    Editor AST:  frac(a, b)
    CAS lowering: div(a, b)

The editing specification must not substitute div for frac merely because both
represent division mathematically. Renderer and cursor behavior operate on the
editable frac structure.

### 10. Postfix structures

Postfix operators create semantic wrappers.

For percent:

    50%

normalizes to:

    percent(50)

It must not be rewritten to div(50, 100) merely for convenience.

For a first derivative:

    f'

normalizes to:

    derivative(f, 1)

The derivative wrapper retains its relationship to the differentiated
expression so that later order or variable fields can be added structurally.

### 11. Command structures

Complex structures are created by dedicated semantic commands or structural
keyboard actions. They must not depend on broad parser guesses.

The command family includes:

- matrix;
- sum;
- integral;
- limit.

Matrix and other advanced structures are not inferred from ordinary nested
list syntax. For example:

    [[1,2],[3,4]]

may be a nested list, a matrix, or another data structure. It must not be
silently classified as matrix. A semantic command or structure-keyboard action
creates a matrix with explicit row and cell fields.

For example, a sum command creates a structure with explicit fields:

    sum(
        variable,
        lower,
        upper,
        expression
    )

Each command structure must define its fields, placeholder lifecycle, cursor
traversal order, and deletion behavior before it is exposed to input. Canonical
source input may be accepted at an ingress boundary, but it must normalize to
the same command structure. The ordering is:

    Semantic Structure First
             ↓
    User Editing Behavior Second
             ↓
    Layout Third

### 12. Intervals

An interval is a collection structure, not an ordinary group. For:

    x∈(0,1)

the required semantic form is:

    membership(
        x,
        interval(0, 1)
    )

The parentheses in interval(0,1) delimit interval endpoints in this context;
they do not create a generic group node.

### 13. Ambiguity resolution principle

The normalizer must not guess user intent when more than one semantic reading
is valid. This applies to:

- variable versus function;
- multiplication versus a multi-character variable name;
- grouping versus a function argument;
- point versus a multi-argument function;
- ordinary structure versus a command structure.

The required flow is:

    Input
      ↓
    Candidate semantic interpretations
      ↓
    User choice or unambiguous context
      ↓
    Determinate semantic AST

Candidate labels are editor/UI state. Once the user chooses, only the
determinate semantic AST enters FormulaDisplayDocument and the downstream
EditableMathBox pipeline.

## 4. Semantic Insertion Rules

Structural keys are editing operations, not ordinary character insertion. An
operation receives the current AST and cursor position, then returns the new
AST together with the new cursor position.

### 4.1 fraction insertion

Given:

```text
y=ax+b|
```

inserting `/` or `÷` produces:

```text
y=ax+\\frac{b}{|}
```

The operation:

1. Finds the operand immediately to the left of the cursor.
2. Moves that operand into the fraction numerator.
3. Creates an empty denominator field.
4. Places the cursor in the denominator field.

If no operand is available, the numerator is an empty field and the cursor
enters the denominator according to the same structure contract.

### 4.2 Function insertion

Inserting a function name such as `sin` creates:

```text
sin(|)
```

The function name remains one semantic identity. An argument field is created
and the cursor enters it. Typing `s`, `i`, `n` through an ordinary keyboard
must normalize to the same function structure when the input normalizer
recognizes the complete name.

### 4.3 power and subscript insertion

Given `x|`, inserting `^` creates:

```text
x^{|}
```

Inserting `_` creates:

```text
x_{|}
```

The base remains the existing semantic operand. The new exponent or subscript
field is a placeholder and receives the cursor.

### 4.4 radical insertion

Inserting `sqrt` or the radical command creates:

```text
\\sqrt{|}
```

The radicand field is semantic content, not a literal `√` symbol followed by a
row of text.

### 4.5 Group insertion

Inserting a group creates a delimited semantic structure:

```text
(|)
```

The delimiters belong to the group node. They are not independent symbols for
editing purposes, although they may have independent visual glyphs.

## 5. Semantic Deletion Rules

Deletion follows the invariant:

```text
Delete Content First
Collapse Empty Structure Second
```

Backspace and forward-delete operate on the semantic cursor position. They do
not delete a character range from a rendered or serialized string.

### 5.1 function deletion

The function is editable through its name and argument:

```text
sin(|)  ->  sin|
sin|    ->  si|
si|     ->  s|
s|      ->  |
```

The function must not be treated as an indivisible, undeletable token.

### 5.2 fraction deletion

For an empty fraction:

```text
\\frac{}{}|  ->  |
```

When deleting from the denominator, its content is removed first. Once the
structure has no meaningful content or active field, the fraction collapses:

```text
\\frac{}{x}|  ->  \\frac{}{|}  ->  |
```

When the numerator contains content and the denominator is empty, deleting the
empty structure leaves the numerator in place:

```text
\\frac{x}{}|  ->  x|
```

The exact visual placeholder shown during an intermediate state belongs to the
editor projection, not to the semantic meaning of an empty field.

### 5.3 radical deletion

```text
\\sqrt{x}|  ->  \\sqrt{|}  ->  |
\\sqrt{}|  ->  |
```

The radicand is deleted before the radical wrapper collapses.

### 5.4 power and subscript deletion

```text
x^{2}|  ->  x^{|}  ->  x|
x_{1}|  ->  x_{|}  ->  x|
```

The base is preserved while the script field still contains content or an
active placeholder.

### 5.5 Group deletion

An empty group collapses as one semantic wrapper:

```text
(|)  ->  |
```

Content is deleted before the group delimiters are removed:

```text
(a+b|)  ->  (a+|)
```

Delimiter behavior at a boundary must preserve the group invariant; deleting a
delimiter must not silently turn grouped content into an unrelated raw string.

## 6. Cursor Behavior Rules

The cursor belongs to `EditorState`. It is never inferred from a glyph frame or
from a serialized LaTeX offset.

The cursor may enter every editable semantic field:

- fraction numerator;
- fraction denominator;
- power exponent;
- subscript;
- function argument;
- radical content;
- group content;
- an active placeholder.

For a fraction, horizontal navigation crosses fields in mathematical order:

```text
\\frac{|}{}  --move right-->  \\frac{}{|}
```

Continuing past the final field leaves the fraction at its parent insertion
boundary. The same rule applies to scripts, function arguments, radicals, and
nested structures: navigation enters the nearest editable child, traverses
that child, then returns to the parent boundary.

Cursor movement must preserve semantic paths. A cursor position identifies a
node/field and an offset within that field; it is not merely an integer offset
in a flattened string.

## 7. Placeholder Lifecycle

A placeholder is an editor-state marker for an empty semantic field. It is not
a normal character and must not be persisted as mathematical content.

```text
Created
   ↓
Active
   ↓
Filled
   ↓
Empty
   ↓
Removed
```

Rules:

- Structural insertion creates the required placeholder automatically.
- The first compatible input replaces the active placeholder rather than
  appending beside it.
- Deleting the field's content may leave an active empty placeholder while the
  structure remains editable.
- When an empty structure collapses, its placeholder and cursor marker are
  removed with the structure.
- Preview mode may hide cursor markers and empty placeholders; edit mode may
  display them as editor affordances.
- Placeholder visibility must never change the underlying mathematical meaning.

## 8. Selection Rules

Selection is semantic and structural. It is defined by two editor anchors, not
by character indices in a LaTeX or display string.

The selection model must be able to select:

- a fraction numerator or denominator;
- a function argument;
- a power or subscript field;
- a radical radicand;
- grouped content;
- a complete semantic structure when the selection spans its boundaries.

When a selection covers a complete operand, a subsequent structural operation
may use that operand as its input (for example, converting the selection into a
fraction numerator). Selection rendering is a projection of editor state and
must not become a second source of semantic truth.

## 9. AST and Editor-State Relationship

The AST stores semantic nodes and their child relationships. Editor state stores
transient interaction data:

- cursor anchor and structural path;
- selection anchors, when present;
- active placeholder identity;
- editing mode and visibility state;
- undo/redo snapshots or equivalent editor history.

Undo and redo restore semantic editing snapshots, including the cursor and
selection state when the product contract requires it. They do not operate on
raw LaTeX strings, rendered text, or `EditableMathBox` frames.

`FormulaDisplayDocument` may contain cursor, placeholder, or insertion-marker
projections for display. These markers must remain traceable to editor state and
must not be mistaken for AST nodes with mathematical meaning.

## 10. Renderer and Layout Boundary

The editor produces semantic state and display projections. Layout consumes the
resulting `EditableMathBox` tree, and the renderer consumes `LayoutResult`.

```text
MathInput AST + Editor State
            ↓
FormulaDisplayDocument
            ↓
EditableMathBox
            ↓
EditableMathLayoutEngine
            ↓
EditableMathLayoutResult
            ↓
EditableMathRenderer
```

Neither layout nor rendering may:

- infer semantic structure from glyphs;
- mutate the AST or cursor;
- implement insertion or deletion rules;
- treat raw LaTeX as the editing model.

## 11. Future Structural Extensions

Future structures such as matrices, integrals, sums, limits, and cases must be
introduced in this order:

```text
Semantic Structure First
        ↓
User Editing Behavior Second
        ↓
Layout and Rendering Third
```

Each extension must define its fields, cursor traversal order, placeholder
lifecycle, deletion/collapse behavior, and selection boundaries before it is
exposed as a keyboard action or renderer feature.
