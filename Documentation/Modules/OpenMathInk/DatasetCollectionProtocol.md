# OpenMathInk Dataset Collection Protocol

## Label authority

`InkSampleLabel` preserves three distinct values:

- `rawLaTeX`: exactly the collector-entered label;
- `canonicalLaTeX`: an optional canonical form supplied by a corpus or host adapter;
- `mathInput`: an optional opaque MathInput-compatible payload.

`InkLabelCanonicalizing` is the only canonicalization boundary in DatasetCore.
The package does not parse LaTeX, interpret MathInput AST bytes, or choose a
canonical mathematical representation itself.

## Prompted collection

`InkPromptCorpus` is a versioned, persistable collection of stable prompt IDs.
Each `InkPrompt` carries the expected canonical label, category, tags,
difficulty, and corpus version. A prompted sample records the prompt ID and
corpus version in `InkSampleProvenance`; validation rejects unknown prompts,
corpus-version disagreement, and canonical-label mismatch.

The starter `foundationV1` corpus includes all collection categories, but it is
not a closed training corpus. Programs can ship or persist their own corpus
without changing sample format.

## Provenance and privacy

Only non-identifying provenance is stored: prompt ID, corpus version, an
anonymous random writer/session ID, device category, orientation, and a
collection timestamp. Stroke/point counts and duration are derived from the
sample rather than duplicated. Do not place a person name, account ID, email,
or other personal identifier in the anonymous writer/session field.

## Dataset manifest and splits

`InkDatasetStore` keeps `manifest.json` at the dataset root. It carries a
dataset ID, schema version, optional corpus version, sample count, and creation
and update timestamps. `prompt-corpus.json` is persisted separately, and
exports can also include `splits.json`.

`InkWriterAwareSplitGenerator` deterministically assigns an entire anonymous
writer/session group to train, validation, or test. It never duplicates sample
files. Samples without a writer/session ID receive a one-sample deterministic
group. `InkDatasetValidator` detects duplicate IDs and writer leakage.

## Backward compatibility

Existing samples continue to decode because all protocol additions to sample
labels and metadata are optional. The original manifest shape can also decode:
missing dataset ID, corpus version, and update time receive safe defaults. New
manifests use schema version 2.
