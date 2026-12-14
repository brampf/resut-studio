# 0001 Use the public CLI from a UI-free framework

Status: implemented in the S1 checkpoint. Requirements ARC-002, ARC-003, UI-001–004.

Studio resolves the configured executable and passes arguments directly to
Foundation `Process`. Every invocation uses the same validated overrides. The
framework checks CLI SemVer and live capabilities before generating. When the
daemon is stopped, Studio can still check the CLI version and show the stopped status.
Capabilities are read after explicit startup.

The framework reads machine stdout off the UI thread. It uses JSON for short
commands and bounded JSONL records for the generation stream. It validates
machine documents against the pinned schemas before decoding their Swift types.
The reader forwards complete lines as bytes arrive. Studio keeps the
acknowledged job ID for cancellation or one attempt to resume watching. It submits
each generation once. A client timeout terminates the child CLI process. The daemon
owns admitted jobs and their durable outcomes.

The generation form uses the registered model geometry. It estimates the size
warning by comparing the requested area with the area of the advertised admissible
square. Actual admission remains an Engine decision. The request uses the profile
and precision advertised by the selected model.
