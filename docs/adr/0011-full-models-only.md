# 0011 Full models only

Requirements UI-014 and UI-015. Decided by the owner on 2026-12-29.

Studio creates images only with the published full models (`bf16`). Macs with little memory lose an option. Older Engines
could make 8-bit and 4-bit copies. Studio still lists them so that they can be removed. History restores only the prompt unless
the exact revision is ready in full. If it is ready, Studio restores compatible settings. For an 8-bit or 4-bit entry,
it also locks the seed and warns that the full model may produce a different image.
