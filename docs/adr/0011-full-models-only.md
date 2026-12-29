# 0011 Full models only

The owner approved S16 on 2026-12-29 (“Ja, entfernen”). This supersedes
the smaller-version creation, readiness, selection and history guidance in
[ADR 0009](0009-cached-models.md) under UI-014 and UI-015.

Studio generates with BF16 from the shared Hugging Face cache or an
existing private BF16 store. It sends BF16 explicitly with the profile
reported for that version. A model with only reduced versions needs the
normal download or publisher setup. Models shows the size of each private
version and offers targeted removal. Shared cache removal remains a
separate action. Older history shows its recorded precision and warns
that the image can differ when its settings are recalled in BF16.

Macs with little memory lose the lower-memory option in Studio. For
FLUX.2 klein, the reference memory figures are about 14.1 GB in BF16,
10.6 GB in 8-bit and 8.8 GB in 4-bit. On 2026-12-29 the owner also
approved removing reduced-precision generation and creation from the
Engine (E7) and Benchmark. Engine 0.3 and 0.4 can still create these
versions through the CLI. Engine 0.5.0 retains inventory and removal.

Engine 0.5.0 reports the private leftovers with state `error` in
`model list`, `model inspect` and `capabilities`. Studio keeps them
visible for removal and bases readiness and repair on the full model.
The Engine contract stays at revision 1.
