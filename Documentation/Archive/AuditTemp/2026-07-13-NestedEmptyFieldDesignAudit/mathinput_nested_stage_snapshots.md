# Nested Structure Stage Snapshots

## sqrt_empty
- serialized: `\sqrt{\placeholder{}}`

### EditorState.root
```text
template(sqrt)
  field(radicand):
    sequence
      placeholder
```

### MathFormula
```text
template(sqrt)
  field[0]:
    sequence([])
```

### FormulaDisplayDocument
```text
sqrt
  radicand:
    sequence
      placeholder(placeholder:field.radicand)
```
## fraction_empty_y
- serialized: `\frac{\placeholder{}}{y}`

### EditorState.root
```text
template(fraction)
  field(numerator):
    sequence
      placeholder
  field(denominator):
    sequence
      symbol(y)
```

### MathFormula
```text
template(fraction)
  field[0]:
    sequence([])
  field[1]:
    sequence
      symbol(y)
```

### FormulaDisplayDocument
```text
fraction
  numerator:
    sequence
      placeholder(placeholder:field.numerator)
  denominator:
    sequence
      text(symbol: y)
```
## superscript_x_empty
- serialized: `x^{\placeholder{}}`

### EditorState.root
```text
template(superscript)
  field(base):
    sequence
      symbol(x)
  field(exponent):
    sequence
      placeholder
```

### MathFormula
```text
template(superscript)
  field[0]:
    sequence
      symbol(x)
  field[1]:
    sequence([])
```

### FormulaDisplayDocument
```text
superscript
  base:
    sequence
      text(symbol: x)
  exponent:
    sequence
      placeholder(placeholder:field.exponent)
```
## absolute_empty
- serialized: `|\placeholder{}|`

### EditorState.root
```text
template(absoluteValue)
  field(content):
    sequence
      placeholder
```

### MathFormula
```text
template(absoluteValue)
  field[0]:
    sequence([])
```

### FormulaDisplayDocument
```text
absoluteValue
  content:
    sequence
      placeholder(placeholder:field.content)
```
## absolute_sqrt_empty
- serialized: `|\placeholder{}|`

### EditorState.root
```text
template(absoluteValue)
  field(content):
    sequence
      template(sqrt)
        field(radicand):
          sequence
            placeholder
```

### MathFormula
```text
template(absoluteValue)
  field[0]:
    sequence([])
```

### FormulaDisplayDocument
```text
absoluteValue
  content:
    sequence
      placeholder(placeholder:field.content)
```
## sqrt_fraction_empty_y
- serialized: `\sqrt{\frac{\placeholder{}}{y}}`

### EditorState.root
```text
template(sqrt)
  field(radicand):
    sequence
      template(fraction)
        field(numerator):
          sequence
            placeholder
        field(denominator):
          sequence
            symbol(y)
```

### MathFormula
```text
template(sqrt)
  field[0]:
    sequence
      template(fraction)
        field[0]:
          sequence([])
        field[1]:
          sequence
            symbol(y)
```

### FormulaDisplayDocument
```text
sqrt
  radicand:
    sequence
      fraction
        numerator:
          sequence
            placeholder(placeholder:field.radicand/sequence[0]/field.numerator)
        denominator:
          sequence
            text(symbol: y)
```
## fraction_sqrt_empty_y
- serialized: `\frac{\placeholder{}}{y}`

### EditorState.root
```text
template(fraction)
  field(numerator):
    sequence
      template(sqrt)
        field(radicand):
          sequence
            placeholder
  field(denominator):
    sequence
      symbol(y)
```

### MathFormula
```text
template(fraction)
  field[0]:
    sequence([])
  field[1]:
    sequence
      symbol(y)
```

### FormulaDisplayDocument
```text
fraction
  numerator:
    sequence
      placeholder(placeholder:field.numerator)
  denominator:
    sequence
      text(symbol: y)
```
## superscript_x_sqrt_empty
- serialized: `x^{\placeholder{}}`

### EditorState.root
```text
template(superscript)
  field(base):
    sequence
      symbol(x)
  field(exponent):
    sequence
      template(sqrt)
        field(radicand):
          sequence
            placeholder
```

### MathFormula
```text
template(superscript)
  field[0]:
    sequence
      symbol(x)
  field[1]:
    sequence([])
```

### FormulaDisplayDocument
```text
superscript
  base:
    sequence
      text(symbol: x)
  exponent:
    sequence
      placeholder(placeholder:field.exponent)
```
## function_sin_sqrt_empty
- serialized: `sin(\placeholder{})`

### EditorState.root
```text
template(sin)
  field(argument):
    sequence
      template(sqrt)
        field(radicand):
          sequence
            placeholder
```

### MathFormula
```text
function(sin)
  arg[0]:
    sequence([])
```

### FormulaDisplayDocument
```text
function(sin)
  arg[0]:
    sequence
      placeholder(placeholder:field.argument)
```
## deep_abs_sqrt_fraction_empty_y
- serialized: `|\sqrt{\frac{\placeholder{}}{y}}|`

### EditorState.root
```text
template(absoluteValue)
  field(content):
    sequence
      template(sqrt)
        field(radicand):
          sequence
            template(fraction)
              field(numerator):
                sequence
                  placeholder
              field(denominator):
                sequence
                  symbol(y)
```

### MathFormula
```text
template(absoluteValue)
  field[0]:
    sequence
      template(sqrt)
        field[0]:
          sequence
            template(fraction)
              field[0]:
                sequence([])
              field[1]:
                sequence
                  symbol(y)
```

### FormulaDisplayDocument
```text
absoluteValue
  content:
    sequence
      sqrt
        radicand:
          sequence
            fraction
              numerator:
                sequence
                  placeholder(placeholder:field.content/sequence[0]/field.radicand/sequence[0]/field.numerator)
              denominator:
                sequence
                  text(symbol: y)
```
## deep_sin_sqrt_fraction_empty_y
- serialized: `sin(\sqrt{\frac{\placeholder{}}{y}})`

### EditorState.root
```text
template(sin)
  field(argument):
    sequence
      template(sqrt)
        field(radicand):
          sequence
            template(fraction)
              field(numerator):
                sequence
                  placeholder
              field(denominator):
                sequence
                  symbol(y)
```

### MathFormula
```text
function(sin)
  arg[0]:
    sequence
      template(sqrt)
        field[0]:
          sequence
            template(fraction)
              field[0]:
                sequence([])
              field[1]:
                sequence
                  symbol(y)
```

### FormulaDisplayDocument
```text
function(sin)
  arg[0]:
    sequence
      sqrt
        radicand:
          sequence
            fraction
              numerator:
                sequence
                  placeholder(placeholder:field.argument/sequence[0]/field.radicand/sequence[0]/field.numerator)
              denominator:
                sequence
                  text(symbol: y)
```
## matrix_cell_sqrt_empty
- serialized: `\begin{pmatrix}\placeholder{}&y\end{pmatrix}`

### EditorState.root
```text
template(matrix(rows: 1, cols: 2))
  field(matrixCell(row: 0, col: 0)):
    sequence
      template(sqrt)
        field(radicand):
          sequence
            placeholder
  field(matrixCell(row: 0, col: 1)):
    sequence
      symbol(y)
```

### MathFormula
```text
template(matrix(rows: 1, cols: 2))
  field[0]:
    sequence([])
  field[1]:
    sequence
      symbol(y)
```

### FormulaDisplayDocument
```text
matrix
  row[0]:
    cell[0,0]:
      sequence
        placeholder(placeholder:field.matrixCell[0,0])
    cell[0,1]:
      sequence
        text(symbol: y)
```
## cases_value_fraction_empty_y
- serialized: `\begin{cases}\frac{\placeholder{}}{y}\\\\x\end{cases}`

### EditorState.root
```text
template(cases(rows: 2))
  field(rowExpression(0)):
    sequence
      template(fraction)
        field(numerator):
          sequence
            placeholder
        field(denominator):
          sequence
            symbol(y)
  field(rowExpression(1)):
    sequence
      symbol(x)
```

### MathFormula
```text
template(cases(rows: 2))
  field[0]:
    sequence
      template(fraction)
        field[0]:
          sequence([])
        field[1]:
          sequence
            symbol(y)
  field[1]:
    sequence
      symbol(x)
```

### FormulaDisplayDocument
```text
cases
  row[0]:
    cell[0,0]:
      sequence
        fraction
          numerator:
            sequence
              placeholder(placeholder:field.rowExpression[0]/sequence[0]/field.numerator)
          denominator:
            sequence
              text(symbol: y)
  row[1]:
    cell[1,0]:
      sequence
        text(symbol: x)
```
## piecewise_condition_abs_empty
- serialized: `\begin{cases}x,&\placeholder{}\\\\y,&z\end{cases}`

### EditorState.root
```text
template(piecewise(rows: 2))
  field(rowExpression(0)):
    sequence
      symbol(x)
  field(rowExpression(1)):
    sequence
      symbol(y)
  field(rowCondition(1)):
    sequence
      symbol(z)
  field(rowCondition(0)):
    sequence
      template(absoluteValue)
        field(content):
          sequence
            placeholder
```

### MathFormula
```text
template(piecewise(rows: 2))
  field[0]:
    sequence
      symbol(x)
  field[1]:
    sequence([])
  field[2]:
    sequence
      symbol(y)
  field[3]:
    sequence
      symbol(z)
```

### FormulaDisplayDocument
```text
piecewise
  row[0] expression:
    sequence
      text(symbol: x)
  row[0] condition:
    sequence
      placeholder(placeholder:field.rowCondition[0])
  row[1] expression:
    sequence
      text(symbol: y)
  row[1] condition:
    sequence
      text(symbol: z)
```
## parametric_x_sqrt_empty
- serialized: `\begin{cases}x=\placeholder{}\\y=y\end{cases},\ t\in t`

### EditorState.root
```text
template(parametricEquation2D)
  field(parametricExpression(0)):
    sequence
      template(sqrt)
        field(radicand):
          sequence
            placeholder
  field(parametricExpression(1)):
    sequence
      symbol(y)
  field(parametricRange):
    sequence
      symbol(t)
```

### MathFormula
```text
template(parametric2D)
  field[0]:
    sequence([])
  field[1]:
    sequence
      symbol(y)
  field[2]:
    sequence
      symbol(t)
```

### FormulaDisplayDocument
```text
parametric2D
  x:
    sequence
      placeholder(placeholder:field.parametricExpression[0])
  y:
    sequence
      text(symbol: y)
  range:
    sequence
      text(symbol: t)
```
