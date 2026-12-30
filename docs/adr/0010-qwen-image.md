# 0010 Use the selected model’s grid and show local terms

S15 extends [ADR 0009](0009-cached-models.md) for the revision-1
[public contract](../../tests/fixtures/engine/v1/SOURCE.md).

## Discovery

Engine 0.4.0 added optional model license fields to five responses. Engine
0.5.0 and the 0.6.0 candidate keep the same revision-1 schemas. Studio
accepts Engine `>=0.3.0, <0.7.0` with CLI and discovery revision 1. The prerelease
rule requires a final release for the first patch of each minor line.
Discover models from Engine inventory. Engine 0.4.0 adds base Qwen to the
three models available in 0.3.x. Earlier captures retain their original
version fields.

## Dimensions

Each live axis has its own bounds and multiple. Apply the hard area cap
after rounding. The memory estimate stays advisory. While stopped, the
exact Qwen pin can use its published grid, area limit and fixed steps.
Keep the existing conservative preset list for older models. Check the
live pin and dimensions at creation and again at final discovery before
writing a request file.

Preserve saved settings by revision. On a first switch between grids,
carry only dimensions. Round halfway values upward. If rounding crosses
the cap, try a single smaller grid step before scaling both axes down.
Use the same reconciliation for saved settings, history and reuse of
effective settings. Never alter the original history entry or its
reproducible request. Typed corrections require a user action.

## Local setup and time

The repository identity rules out managed acquisition, even if a plan
claims support. Only the exact validated pin gets a command and license
link. Use the full pinned download documented by Engine 0.4.0. File filters
can omit required metadata even when the weights download successfully.
Studio never executes text from a diagnostic. Keep the Engine’s full
notice available and show the restriction before creation without
recording acceptance.

Revision 1 defines steps and indeterminate progress. Stage names are
open identifiers. Use step counts to recognize drawing, excluding known
setup and finishing stages. Keep the identifier as the sample boundary
so times from different stages never mix. The elapsed clock
starts with Create. The Engine’s queue and job timeouts remain
authoritative.

## Turbo

The owner approved Turbo as the recommended Qwen model on 2026-12-29.
List it ahead of base when the Engine advertises both. Turbo requires
Engine 0.5.0. Each revision has its own settings,
history identity, license link and fixed step count. The Turbo command
uses the publisher's documented `assets/*` exclusion for preview
images. The base command requests the full snapshot.
