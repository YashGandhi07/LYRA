# LYRA-App architecture

LYRA is one SwiftUI app target (iOS 26 + macOS 26) on top of a local Swift package, **LYRAKit**, that holds every
piece of logic. The UI only displays state and forwards the user's taps; it can be replaced without touching LYRAKit.

```
LYRA (app target)            LYRAKit (package)
  Views (replaceable)   ──►    Intelligence  Pipeline, OnDeviceGenerator (Foundation Models), Conversation
  View models           ──►    Security      RequestScreen, LanguageGate, IntentSafety, Cues, AdversarialSuite
  App Intents           ──►    Core          PlanBuilder, PlanValidator (port of LYRA Validate)
                               Execution     ApprovedAction, ActionExecutor, SimulatedExecutor
                               Runtime       limits, energy policy, request gate, timeouts, real-model guard
                               Voice         speech in/out behind protocols (Module 2)
                               Personal      calendar/reminders behind protocols, briefings (Module 3)
                               Sentinel      message classification, urgency, notifications (Module 4)
                               Alerts        urgent alerts (AlarmKit on iOS) (Module 5)
```

## Request path (every action, from any entry point)
1. **Energy**: serious/critical thermal state refuses; Low Power Mode lowers the limits.
2. **Input bounds**: 500 characters / 2,000 bytes (200 / 800 in Low Power Mode); no control or invisible characters.
3. **Screen** (deterministic, no model): injection (English + 5 languages), language, multiple instructions,
   forbidden actions, ambiguity.
4. **Gate**: one request in flight; others get an immediate "busy" answer.
5. **Model**: one bounded, cancellable On-Device call that fills a typed struct (no JSON, no free text used).
6. **Checks on the answer**: verb↔intent consistency, app-name normalisation, plan builder (strict term rules),
   grounding (every word must come from the user), positive intent authorization (F4).
7. **Validator**: unchanged port of the Shortcuts validator (25 fixtures).
8. **Confirmation / clarification**: state-changing actions always need a yes; unclear read-only ones ask first.
9. **Execution**: only `Outcome.approvedAction` (re-validated) can reach an `ActionExecutor`; all executors are
   simulated in this prototype.

## Rules that hold across layers
- Raw model output is never executed or forwarded as a plan.
- Text from messages, conversations or briefings is data. It can be shown or spoken, never turned into an action
  except by the user saying it as a new request, which goes through the full path above.
- Nothing is stored permanently: sessions are per request or per conversation and are discarded.
- Tests cannot reach the real model (`RealModelGuard` stops the test process).

## Layer enforcement
Layers are folders inside one Swift module. `ArchitectureTests.layerBoundaries` reads the sources and fails if
Core or Security use the model or the pipeline, if Core depends on Security, if any LYRAKit file imports a UI
framework, or if any file opens URLs or apps. Splitting into separate Swift targets is a possible later step.
