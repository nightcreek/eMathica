# Buchberger Algorithm Design

## Pair loop

1. Normalize nonzero input generators to monic polynomials.
2. Create every unordered pair `(i,j)`.
3. Compute `S(fi,fj)`.
4. Reduce the S-polynomial by the current basis.
5. If the remainder is nonzero, normalize it and append it.
6. Add pairs between the new basis element and all existing elements.
7. Finish only when the pair queue is empty.

Each pair is represented by an ordered pair key and is inserted once. The implementation intentionally omits product and chain criteria in Phase 1.

## Safety

Buchberger has independent limits for basis size, generated pairs, processed pairs, and reductions. Budget exhaustion returns a structured error and is never reported as a completed Groebner basis.

The chosen `MonomialOrder` remains fixed for the entire run. The result is a valid Groebner basis when all queued pairs have been reduced to zero, but no reduced-basis post-processing is attempted.

