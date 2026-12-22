# Void Syntax Beautification Specification (2026-12-10)

> User feedback: the current syntax is "too ugly, not elegant or simple enough". This document describes the **target syntax**;
> each section gives the "current" and "target" forms, along with the implementation cost.

## 0. Principle

1. **Expression Priority**: Do not write something as a statement if it can be written as an expression
2. **Minimal punctuation**: omit parentheses, colons, and `return` wherever they can be omitted
3. **Consistency**: An intent has only one way of writing
4. **A block is a value** (block expression): the last expression in an `if`/`match` is its value

## 1. Function

```void
// Current: both forms coexist, and a block must use return
fn is_prime(n) { if n < 2 { return 0 } ... return 1 }
is_prime(n) => n >= 2

// Target: unify on `name(args) => expr`; block form uses `{}` with the last expression as the return value
is_prime(n) => {
    if n < 2 { 0 }
    else {
        for d in 2..n { if n % d == 0 { return 0 } }
        1
    }
}
```

Key point: **the last expression of a block automatically becomes the return value**; `return` is used only for early exit.

## 2. Compound Assignment and Increment

```void
// Current
total = total + xs[i]
counts[key] = counts[key] + 1
i = i + 1

// Target
total += xs[i]
counts[key] += 1
i += 1            // i++ / ++i are also supported
```

## 2.5 Bitwise operations (completely missing currently, omitted in the previous version)

```void
a & b     a | b     a ^ b     ~a
a << 1    a >> 1    a >>> 1        // logical right shift (unsigned)
```

Precedence: `~` > `<< >>` > `&` > `^` > `|`, all lower than comparison operators.
Compound assignment: `&= |= ^= <<= >>=`.

## 3. Logical operations (currently completely missing)

```void
if has(counts, key) && counts[key] > 3 { ... }
if !valid || retry > 3 { ... }
```

`&&`, `||`, and `!` are a **capability gap**, not merely an aesthetic issue. Precedence: `!` > comparison > `&&` > `||`.

## 4. Loop

```void
// Current
while 1 { ... if x { break } }
for i in 0..n { ... }

// Target
loop { ... if x { break } }          // unconditional infinite loop
for i in 0..n { ... }
for x in xs { ... }                   // iterate an array directly (no index needed)
```

## 5. match (the ugliest piece)

```void
// Current: every branch needs {} + return
match n {
    0 { return 0 }
    1 { return 1 }
    _ { return 2 }
}

// Target 1: expression arms (no {})
match n => { 0 => 0, 1 => 1, _ => 2 }

// Target 2: guarded arms
match n {
    0 => "zero",
    x if x < 0 => "negative",
    _ => "positive",
}
```

## 6. Strings

```void
// Current: concatenation relies on +, which is verbose
print("hello, " + name + "!")

// Target: interpolation (expanded to concatenation at compile time, with no runtime overhead)
print("hello, ${name}!")
```

## 7. Lists and Indexes

```void
xs = [3, 1, 4]           // literal (already supported)
xs[0] += 1               // compound subscript assignment
for (i, x) in xs.enumerate() { ... }   // destructuring (long-term)
```

## 8. Pipelines and chains (long-term, but most improve the viewing experience)

```void
// Current
print(len(read_file(path)))

// Target
read_file(path) |> len |> print
```

Pipelines are merely sugar for `f(g(x))`, with **zero runtime cost**, but they yield the largest improvement in readability.

## 9. Priority (based on 'cost-effectiveness')

| Feature | Benefit | Cost | Order |
|---|---|---|---|
| `&&` `\|\|` `!` | Capability + readability | 2 lexer tokens + short-circuit code generation | **1** |
| `+=` `-=` `*=` `/=` | Readability | Lexing + parse-time desugaring | **2** |
| Last block expression is the return value | Readability (removes half the `return`s) | Semantic change | 3 |
| `loop { }`, `for x in xs` | Readability | Small | 4 |
| match expression arms | Readability | Medium | 5 |
| String interpolation | Readability | Medium (lexing + concatenation expansion) | 6 |
| Pipelines `\|>` | Aesthetics | Small (desugaring) | 7 |

## 10. Rewrite 'the ugliest passages now' using the target grammar

```void
// fizzbuzz
for i in 1..16 {
    if i % 15 == 0 { print("FizzBuzz") }
    else if i % 3 == 0 { print("Fizz") }
    else if i % 5 == 0 { print("Buzz") }
    else { print(i) }
}

// prime counting
count = 0
for n in 2..100 {
    count += is_prime(n)
}

// tally
for x in xs {
    counts[x] = (has(counts, x) ? counts[x] : 0) + 1
}
```

Compared with the current form: 30% less punctuation, no `i = i + 1`, and no outer `while 1` around `if ... { break }`.

## 11. Implementation Status

| Feature | Status |
|---|---|
| Bitwise operations `& \| ^ ~ << >>` | ✅ Done (including precedence and unary `~`) |
| Type annotations `x: int` / `-> int` | ❌ Not started (the strongest review feedback) |
| `+=` family | ✅ Done (desugared to `x = x op e`) |
| `&&` `\|\|` `!` | ✅ Done (**non-short-circuiting**; see `VOID_00232` for true short-circuiting) |
| Last block expression | ❌ Not started (currently `return` is required) |
| `loop` | ⚠️ Keyword exists, not confirmed to work |
| match expression arms | ❌ |
| String interpolation | ❌ |
| Pipelines | ❌ |

**The next round starts with `+=`**: lexing is already in place (`TOKEN_PLUS_ASSIGN`, etc.); all that remains is to extend
the call sites of `parse_assignment_after_assign` to compound tokens (the first attempt found that statement dispatch
only calls it for `TOKEN_ASSIGN`).
