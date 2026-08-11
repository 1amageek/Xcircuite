# DisplayDriver Architecture

状態: architecture complete for verification-only development; product specification freeze pending。

## 1. Decision

DisplayDriver を1つの巨大な module、database facet、または Agent facade として作らない。
1つの DisplayDriver IC を、既存の canonical facet と exact evidence の合成として設計する。

```mermaid
flowchart LR
  Spec["DisplayDriver specification\ncontent-addressed artifact"]
  Agent["External Agent"] --> Intent["Intent / typed diagnostic"]
  Spec --> Intent
  Intent --> Registry["Xcircuite operation registry"]
  Registry --> Candidate["One-database candidate revision"]
  Candidate --> Logic["Logic / power intent"]
  Candidate --> Circuit["Circuit / device parameters"]
  Candidate --> Layout["Layout / physical state"]
  Candidate --> Derived["Parasitic / timing / DFT"]
  Logic --> Verify["FlowRuntime verification"]
  Circuit --> Verify
  Layout --> Verify
  Derived --> Verify
  Verify --> Verdict["DisplayDriver verification verdict"]
  Verdict --> Review["Human review / approval"]
  Review --> CAS["Protected verified reference CAS"]
```

初期の完了点は `behaviorallyVerified` である。本番 PDK、foundry tool、独立 oracle が
ないため `productionQualified` と tapeout release authorization は意図的に対象外とする。

## 2. Confirmed Current Facts

以下は提案ではなく、`26.812.0` / `26.812.1` の実装で確認済みの事実である。

| Current fact | Evidence |
|---|---|
| 実行能力の正本は stage、mutation、stage-then-import を分ける immutable registry である | `Xcircuite/Sources/Xcircuite/XcircuiteOperationRegistry.swift` |
| intent と diagnostic の変換は open raw-value source を持つ translator registry へ追加できる | `Xcircuite/Sources/Xcircuite/XcircuiteDesignIntentArtifact.swift`, `XcircuitePlanningTranslatorRegistry.swift` |
| candidate は exact base revision、semantic graph、resolution evidence、operation ID、budget を固定する | `XcircuiteDesignEditScope.swift`, `XcircuiteCandidatePlan.swift` |
| candidate executor は domain plan compiler から immutable mutation plan を生成し、commit outcome を reconcile する | `XcircuiteCandidatePlanExecutor.swift` |
| verification は exact candidate/graph/input artifact を照合して FlowRuntime へ dispatch する | `XcircuiteVerificationDispatcher.swift` |
| FlowRuntime は custom executor と operation registry を注入できる | `XcircuiteFlowRuntime.swift` |
| canonical mutation は P0 domain adapter の実在する compiler と facet から自動登録される | `XcircuiteCanonicalMutationRegistrations.swift` |
| circuit mutation は CoreSpice と LVS、layout mutation は DRC と LVS、parasitic mutation は PEX を要求する | `XcircuiteCanonicalMutationVerificationContract.swift` |
| dependency lock は semantic role、exact revision/content、schema/capability、interface digest、retention identity を持ち、locator を持たない | `DesignDatabase/Sources/DesignDatabaseCore/DesignDependencyLockEntry.swift` |
| CoreSpice native MOS は Level 1/2/3 を実装し、BSIM3 Level 49 と BSIM4 Level 54 を typed unsupported にする | `CoreSpice/Sources/CoreSpiceDevices/Devices/MOSFETModelParameters.swift`, `CoreSpiceLowering/SubcircuitExpander.swift` |
| CoreSpice は DC、AC、transient、noise、parametric、Monte Carlo の結果を構造化できる | `CoreSpice/Sources/CoreSpiceParsedIR/ParsedAnalysisCommand.swift`, `CoreSpiceWaveform` |
| layout は symmetry、matching、common-centroid、interdigitation 等を canonical constraint として持つ | `semiconductor-layout/Sources/LayoutCore/LayoutConstraint.swift` |
| electrical engine は EM/IR、ERC、ESD、latch-up、aging を typed evidence として扱う | `ElectricalSignoffEngine/Sources/ElectricalSignoffCore` |
| generic CLI は workspace/database/query/diff/merge/candidate/run/review/approval/promotion を公開する | `Xcircuite/Sources/XcircuiteFlowCLISupport/XcircuiteFlowCLICommand.swift` |

## 3. Invariants to Preserve

| Invariant | DisplayDriver design consequence |
|---|---|
| Canonical state is not a workspace file | RTL、circuit、layout、derived state は exact DesignDatabase revision に置く |
| One command mutates one database and one exact base | cross-facet 開発は順序付き candidate 群に分ける |
| Capability comes only from registration | translator は未登録 action を生成しない |
| Engines produce evidence, not canonical revisions | DisplayDriver verification engine は DB を直接変更しない |
| FlowRuntime is the execution path | CoreSpice、DRC、LVS、PEX を product code から直接起動しない |
| Identity is location-independent | specification、panel model、scenario は content identity で参照する |
| Failure is typed and fail-closed | unsupported model、missing load、non-convergence、stale evidence を成功へ丸めない |
| Human approval and CAS are separate | DesignFlowKernel は policy authorization、Xcircuite は protected-reference CAS を所有する |
| Readiness is derived | `isReady` や手書きの production flag を DisplayDriver 型に持たせない |

## 4. Target Use First

以下は提案する最終 public API の利用形であり、現時点の実装ではない。

```swift
// DisplayDriverDesign owns specification semantics and pure validation.
let validatedSpecification = try DisplayDriverSpecificationValidator().validate(
    specification
)

// DisplayDriverXcircuiteIntegration contributes immutable registrations.
let displayContribution = try DisplayDriverXcircuiteContribution.make(
    specification: validatedSpecification,
    artifactReader: artifactReader
)

let operationRegistry = try XcircuiteOperationRegistry(
    stageRegistrations: standardStages + displayContribution.stageRegistrations,
    mutationRegistrations: canonicalMutations,
    stageThenImportRegistrations: standardImports,
    behavioralEvidence: verifiedBehavior,
    blockers: declaredBlockers
)

let translatorRegistry = try XcircuitePlanningTranslatorRegistry(
    translators: standardTranslators + [displayContribution.diagnosticTranslator]
)

let runtime = try XcircuiteFlowRuntime(
    descriptors: descriptors,
    healthResults: healthResults,
    executors: standardExecutors + displayContribution.executors,
    operationRegistry: operationRegistry,
    workspaceStore: workspaceStore
)
```

Agent は DisplayDriver 固有 facade を呼ばず、既存の typed lineage を使う。

```text
initialize-workspace
→ create/open database mounts
→ resolve-database-edit-context
→ translate intent or diagnostic
→ propose only registered actions
→ generate and verify candidate plan
→ execute candidate plan
→ dispatch exact FlowRuntime verification
→ review-run / approve-gate
→ promote-candidate-reference
```

verification-only lane はここで完了する。`ReleaseEngine` の production authorization を
成功させることは受入条件に含めず、qualification 不足時の typed rejection を確認する。

## 5. Responsibility and Package Boundaries

```mermaid
flowchart BT
  Foundation["CircuiteFoundation\nidentity / quantities / evidence"]
  Domain["DisplayDriverDesign\nportable specification semantics"] --> Foundation
  Verify["DisplayDriverVerificationEngine\nstimulus + metric evaluation"] --> Domain
  Verify --> CoreSpice["CoreSpice waveform contracts"]
  Integration["DisplayDriverXcircuiteIntegration\nregistrations and translators"] --> Domain
  Integration --> Verify
  Integration --> Xcircuite["Xcircuite typed composition"]
  Xcircuite --> DB["Existing P0 database integrations"]
  Studio["circuit-studio\ngeneric review UI"] --> Xcircuite
```

| Owner | Responsibility | Explicit non-responsibility |
|---|---|---|
| `DisplayDriverDesign` | specification、scenario semantics、metric/limit、pure validator、typed diagnostic | persistence、tool execution、workspace、approval |
| `DisplayDriverVerificationEngine` | digital trace から analog stimulus への決定的変換、waveform metric extraction、spec comparison、evidence generation | canonical mutation、process launch、Flow orchestration |
| `DisplayDriverXcircuiteIntegration` | stage executor/factory、diagnostic translator、evidence extractor の immutable contribution | global registration、独自 planner、DB storage |
| Existing domain packages | logic/circuit/layout/physical/parasitic/timing/DFT の canonical semantics | DisplayDriver product policy |
| `Xcircuite` | exact workspace composition、registry、candidate、verification dispatch、ledger、CAS | DisplayDriver semantic rules |
| `DesignFlowKernel` | review、approval、waiver、resume、promotion authorization | reference CAS |
| `circuit-studio` | generic diff/evidence/approval UI | product-specific canonical state |

初期実装では `DisplayDriverDesignDatabaseIntegration`、`DisplayDriverFacet`、
`DisplayDriverAgent`、`DisplayDriverReleaseEngine` を作らない。既存 facet で表現不能な
canonical state が実証された場合だけ、独立 ADR と round-trip test を条件に再検討する。

## 6. Canonical State and Dependency Topology

同じ DisplayDriver IC として一緒に承認・保持する facet は1つの DesignDatabase に置く。
PDK と standard-cell library は独立した exact dependency とする。

```text
DisplayDriver workspace
├── DisplayDriver design database              mutable target, one exact base per command
│   ├── logic.rtl / logic.gate / power intent
│   ├── circuit.structural
│   ├── layout.physical
│   ├── physical.implementation
│   ├── parasitic.corner-bound
│   ├── timing.design
│   └── dft.design
├── PDK database revision                      exact read-only dependency
├── standard-cell library database revision    exact read-only dependency
├── DisplayDriver specification artifact       exact content dependency
├── panel/load model artifact                  exact content dependency
└── verification scenario corpus               exact content dependency
```

推奨 semantic role は文字列 namespace として固定する。

| Dependency | Proposed semantic role | Interface digest covers |
|---|---|---|
| PDK revision | `technology.pdk` | process、layer、device/model、corner interface |
| Standard-cell revision | `library.standard-cell` | logic/layout/timing/power views |
| Product specification | `display-driver.specification` | validated semantic specification |
| Panel/load model | `display-driver.panel-load` | load topology、parameter envelope、terminal contract |
| Scenario corpus | `display-driver.verification-corpus` | scenario IDs、stimulus semantics、expected observations |

artifact path、provider、credential、cache location は dependency lock に入れず、workspace
availability と resolution evidence に保持する。

## 7. DisplayDriver Functional Decomposition

`DisplayDriver` は少なくとも次の責務へ分ける。LCD source driver、AMOLED data driver、
gate/row driver の違いは仕様で選択し、未選択の block を暗黙に実装しない。

```mermaid
flowchart LR
  Input["Input protocol"] --> Control["Digital interface / timing control"]
  Control --> Latch["Line memory / channel latch"]
  Latch --> Mapping["Code / gamma mapping"]
  Mapping --> DAC["Column DAC or programming path"]
  DAC --> Shift["Level shift / sample and hold"]
  Shift --> Buffer["Output buffer / switch"]
  Buffer --> Panel["Panel load model"]
  Bias["Reference / bias"] --> Mapping
  Bias --> DAC
  Bias --> Buffer
  Power["Power sequencing / monitoring"] --> Control
  Power --> Shift
  Power --> Buffer
  Gate["Optional gate / row driver"] --> Panel
  Control --> Gate
```

| Block | Canonical owner | Primary verification |
|---|---|---|
| Input protocol, timing control, latch | Logic facets | lint、simulation、equivalence、STA |
| Power intent and level boundaries | Logic power-intent + circuit | power-intent validation、illegal-state scenarios |
| Code/gamma mapping | Logic and circuit | code sweep、monotonicity、transfer error |
| DAC/programming path | Circuit | DC accuracy、DNL/INL、noise、power |
| Level shifter/sample-hold | Circuit + layout | range、settling、droop、glitch、LVS |
| Output buffer/switch | Circuit + layout | swing、slew、overshoot、load stability、DRC/LVS |
| Reference/bias | Circuit + layout | line/load regulation、startup、noise、matching |
| Power sequence/monitoring | Logic + circuit | startup/shutdown and illegal-order diagnostics |
| Optional gate/row path | Logic + circuit + layout | pulse timing、overlap、load drive、electrical limits |
| Panel/load model | Exact artifact dependency | terminal/schema validation and load-envelope coverage |

## 8. Minimal Product-Specific Contracts

### 8.1 `DisplayDriverSpecification`

各 stored property は validator または verification consumer を持つ。derived value、runtime
state、location、readiness を重複保存しない。

| Property group | Why it is required | Consumer |
|---|---|---|
| `architecture` | voltage-driven/current-programmed、source/gate inclusion を区別する | scenario validator、block coverage |
| `inputInterface` | protocol、lane/channel relationship、legal transaction を固定する | RTL verification、stimulus compiler |
| `channelTopology` | channel count、sharing/multiplexing、output identity を固定する | logic/circuit boundary validation |
| `codeDomain` | legal code rangeとresolutionを定義する | code sweep、DNL/INL、mapping checks |
| `transferRequirement` | target transfer law と許容誤差を定義する | DC/post-layout metric evaluator |
| `timingRequirement` | line/frame/update/sample windows を定義する | RTL、transient、STA |
| `voltageDomains` | legal rail/output range と sequence constraints を定義する | power intent、circuit、electrical checks |
| `loadEnvelope` | R/C/leakage/coupling の検証範囲を定義する | panel model validator、sweep generator |
| `powerNoiseLimits` | static/dynamic current と noise limits を定義する | circuit/electrical evaluator |
| `operatingEnvelope` | synthetic supply/temperature cornersを固定する | scenario expansion、evidence coverage |
| `requiredScenarioIDs` | acceptance に必要な scenario を明示する | final verdict validator |

custom gamma/transfer table の bytes は specification に複製せず、content-addressed artifact
として1回保存し、specification にはその `ArtifactReference` だけを置く。

次の property は持たせない。

| Excluded property | Correct owner |
|---|---|
| PDK path、tool path、provider ID | workspace availability/resolution evidence |
| current database revision | `XcircuiteDesignEditScope` |
| cached LSB、line rate、derived sample count | pure computed value |
| latest waveform/metric | immutable verification evidence |
| `isValid` / `isReady` / `isProduction` | validator/registry/readiness result |
| approval/release status | DesignFlowKernel / ReleaseEngine artifacts |

### 8.2 Other proposed types

| Proposed type | Owner | Existing abstraction is insufficient because |
|---|---|---|
| `DisplayDriverVerificationScenario` | `DisplayDriverDesign` | generic flow stage does not define display transaction/load/observation semantics |
| `DisplayDriverMetricDefinition` | `DisplayDriverDesign` | generic scalar metric cannot derive display-specific code/line/channel relationships |
| `DisplayDriverDiagnostic` | `DisplayDriverDesign` | Agent needs stable reason, source scenario, channel/code, and suggested objective |
| `DisplayDriverStimulusCompiler` protocol | `DisplayDriverVerificationEngine` | RTL transaction traces must be deterministically translated into analog PWL/control stimuli |
| `DisplayDriverMetricEvaluator` protocol | `DisplayDriverVerificationEngine` | waveform-to-spec comparison is product semantics, not CoreSpice responsibility |
| `DisplayDriverVerificationEvidence` | `DisplayDriverVerificationEngine` | scenario coverage and metric verdict must bind exact candidate/graph/input artifacts |
| `DisplayDriverVerificationAcceptance` | `DisplayDriverVerificationEngine` | verification-only completion must be machine-checkable without weakening generic production release rules |
| `DisplayDriverXcircuiteContribution` | integration package | custom registrations must be composed once without global state or Xcircuite product bloat |

`DisplayDriverVerificationAcceptance` は既存 lineage artifact を複製せず、それらの exact
content reference と digest を束ねて整合性を検証する evidence とする。

## 9. Exact Agent Loop

```mermaid
flowchart TD
  Intent["Specification or typed diagnostic"] --> Translate["DisplayDriver translator"]
  Translate --> Propose["Registry-filtered action proposal"]
  Propose --> Scope["Exact one-database edit scope"]
  Scope --> Plan["Canonical facet mutation plan"]
  Plan --> Commit["Candidate revision + receipt"]
  Commit --> Explore["Exact diagnostic FlowRuntime stages"]
  Explore --> Evaluate["DisplayDriver metric evidence"]
  Evaluate --> Pass{"All required gates pass?"}
  Pass -->|No| Diagnostic["Typed diagnostic"]
  Diagnostic --> Translate
  Pass -->|Yes| Full["Full required candidate verification"]
  Full --> Review["Human review / approval"]
  Review --> CAS["Verified reference CAS"]
```

初期の circuit exploration では layout がまだ対応しないため、simulation-only diagnostic run
を exact candidate に対して実行してよい。ただしこれは candidate verification pass、approval、
promotion として扱わない。promotion 前には canonical contract の CoreSpice + DRC/LVS +
必要な PEX/timing/electrical evidence を揃える。

mutation は次の優先順位で再利用する。

1. 既存 canonical facet replacement。
2. 既存 database-bound numeric repair が exact circuit state に適用できる場合はそれを使う。
3. 変換 stage が canonical IR を生成する場合だけ stage-then-import registration を追加する。
4. DisplayDriver 固有 mutation は、上記で表現不能な overlay semantics が証明された場合だけ追加する。

## 10. Verification-Only Gate Matrix

| Gate | Required scenarios and observations | Result owner |
|---|---|---|
| Specification | bounds、cross-field constraints、required artifact identities、scenario completeness | `DisplayDriverDesign` |
| RTL/control | lint、protocol transactions、line/frame latch behavior、reset、illegal ordering、equivalence | RTL/Logic engines |
| Power intent | domain crossings、isolation、legal sequence、off-domain behavior | Logic power-intent flow |
| DC transfer | all required codes/channels/corners、monotonicity、output swing、gain/offset、DNL/INL or transfer error | CoreSpice + display evaluator |
| Transient | settling before sample point、slew、overshoot/undershoot、glitch、hold droop、line update | CoreSpice + display evaluator |
| Load/crosstalk | min/typ/max load、leakage、coupling、neighbor-pattern transitions | CoreSpice + panel model |
| Power/noise | static current、dynamic current、startup current、output/reference noise | CoreSpice/electrical evidence |
| Startup/shutdown | every legal sequence plus illegal-order fail behavior | logic/circuit evaluator |
| Layout | zero required DRC violations、constraint validation、exact circuit/layout LVS | DRC/LVS engines |
| Parasitic | exact layout/corner PEX、SPEF integrity、pre/post-layout metric delta | PEX + CoreSpice |
| Timing/SI | setup/hold、line/frame deadlines、clock/crosstalk observations | TimingEngine |
| Electrical | topology-based EM/IR、ERC、ESD、latch-up、aging observations inside synthetic rule envelope | ElectricalSignoffEngine |
| Audit | exact candidate、semantic graph、resolution evidence、stage inputs/results、approval、CAS consistency | Xcircuite/DesignFlowKernel |

### Required negative scenarios

| Failure | Expected result |
|---|---|
| missing or digest-mismatched specification/panel model | typed unavailable/content-mismatch failure |
| invalid cross-field specification | pure validator failure before planning |
| unknown diagnostic or unregistered action | typed unsupported; no action is proposed |
| BSIM3/BSIM4 native execution request | typed unsupported; no Level 1 fallback |
| simulation non-convergence | structured diagnostic with exact scenario and candidate |
| stale base revision or semantic graph | candidate admission/verification rejection |
| evidence from another candidate/graph/input set | evidence binding rejection |
| DRC/LVS/PEX failure | no approval or reference promotion |
| CAS generation conflict or grant revocation | typed promotion failure and outcome reconciliation |
| production release request without qualification | expected ReleaseEngine rejection |

## 11. Synthetic Model Envelope

本番 PDK がない現在の第一 lane は、content-addressed synthetic device/model profile と
synthetic DRC/electrical rulesを使う。

| Verified in this lane | Not claimed |
|---|---|
| digital control behavior and exact lineage | foundry-qualified timing libraries |
| Level 1/2/3 MOS circuit behavior | BSIM3/BSIM4 or high-voltage compact-model accuracy |
| relative corner/load sensitivity | actual process distributions or yield |
| structural DRC/LVS and deterministic PEX | foundry signoff equivalence |
| post-layout regression within synthetic models | device stress/leakage/reliability qualification |
| Agent repair/review/resume/CAS behavior | tapeout readiness |

high-voltage/BCD output stageを synthetic low-voltage abstractionに置き換えた場合、その
abstraction identity と limitation を evidence に必須化する。実デバイスの stress、leakage、
aging が検証済みであるかのような verdict は生成しない。

## 12. Readiness Semantics

```mermaid
stateDiagram-v2
  [*] --> declared
  declared --> registered: executor + factory + translator contribution
  registered --> behaviorallyVerified: synthetic success/failure E2E evidence
  behaviorallyVerified --> productionQualified: production PDK + installed tools + independent oracle
  behaviorallyVerified --> blocked: production inputs absent
```

| Gate | Verification-only target |
|---|---|
| Registry state | relevant stages and mutation handlers are `registered` |
| Behavioral evidence | both positive and negative corpus lineage passes |
| Candidate | exact required evidence, human approval, protected verified-reference CAS |
| Production qualification | `blocked`, not failed and not silently promoted |
| ReleaseEngine tapeout authorization | expected typed rejection until external qualification exists |

generic `agent-operable-design-loop` の production release edge は弱めない。DisplayDriver の
`DisplayDriverVerificationAcceptance` は別の verification-only gate とし、両者を同じ pass
として表示しない。

## 13. Acceptance Corpora

| Corpus | Scope | Required terminal state |
|---|---|---|
| `display-driver-synthetic-functional-v1` | specification、RTL/control、pre-layout circuit、load/corner sweeps、typed failures | behavior evidence complete; no promotion claim if physical gates are absent |
| `display-driver-synthetic-post-layout-v1` | exact layout、DRC/LVS、PEX、post-layout simulation、timing/electrical、review/CAS | `DisplayDriverVerificationAcceptance.passed` and verified reference promoted |

各 corpus は少なくとも次の lineage を同じ exact identity で保持する。

```text
specification/diagnostic
→ planning problem
→ registered operation + handler version
→ exact edit scope
→ mutation plan digest
→ commit receipt + candidate revision
→ exact FlowRuntime results
→ DisplayDriver metric evidence
→ review/approval
→ protected reference CAS
```

## 14. Implementation Plan

```mermaid
flowchart LR
  Freeze["A. Specification freeze\n1–2 days"] --> Domain["B. DisplayDriverDesign\n2–4 days"]
  Domain --> Verify["C. Verification engine + bridge\n4–8 days"]
  Domain --> Baseline["D. RTL/circuit baseline\n1–2 weeks"]
  Verify --> Integrate["E. Xcircuite integration\n3–6 days"]
  Baseline --> Integrate
  Integrate --> Physical["F. Layout/DRC/LVS/PEX\n1–3 weeks"]
  Physical --> Post["G. Post-layout/timing/electrical\n4–8 days"]
  Post --> E2E["H. Agent/review E2E\n3–6 days"]

  Baseline -->|"0.5–2 days/iteration\nuntil every metric passes without regression"| Baseline
  Physical -->|"1–3 days/iteration\nuntil DRC/LVS and post-layout limits converge"| Physical
  E2E -->|"0.5–1 day/iteration\nuntil every exact lineage edge matches"| E2E
```

| Step | Deliverable | Verification condition |
|---|---|---|
| A | chosen display architecture and bounded specification | no unresolved choice changes circuit topology |
| B | portable contracts, pure validators, success/failure tests | invalid specification cannot reach planning |
| C | deterministic trace-to-stimulus bridge and metric evaluator | same exact inputs produce same artifact digests |
| D | RTL/control and structural SPICE candidates | required functional/DC/transient/load gates produce typed evidence |
| E | immutable stage/translator/extractor contribution | unregistered actions remain unavailable; no global state |
| F | canonical layout and exact physical lineage | DRC/LVS pass, PEX binds exact layout/corner |
| G | post-layout metric delta, STA/SI/electrical evidence | every required scenario passes or remains typed failed |
| H | two corpora, review, resume, CAS, negative production release | verification acceptance passes; production remains blocked |

critical path は A → B/C/D → E → F → G → H で、概算5–9週である。反復は時間や
回数上限だけでは完了とせず、表の収束条件を満たした時だけ完了とする。

## 15. Decisions Required Before Circuit Implementation

次の選択は回路 topology と verification semantics を変えるため、推測で固定しない。

| Decision | Why it changes the design |
|---|---|
| LCD voltage source driver / AMOLED voltage or current programming | DAC、output stage、transfer metric が変わる |
| source/column only / gate-row driver included | channel topology、high-voltage pulse path、timing scope が変わる |
| channel count、code width、multiplexing | memory、DAC sharing、area、line deadline が変わる |
| input protocol and pixel/line/frame timing | RTL interface、stimulus、STA constraints が変わる |
| voltage domains、output swing、power sequence | level shift、device envelope、electrical checks が変わる |
| panel load R/C/leakage/coupling envelope | buffer sizing、stability、settling、power が変わる |
| synthetic MOS model level and external ngspice availability | native verification envelope and oracle coverage が変わる |

## 16. Current-to-Ideal Change Set

| Change | Required now | Reason |
|---|---:|---|
| Add `DisplayDriverDesign` package | Yes | generic intent cannot validate product-specific transfer/timing/load invariants |
| Add `DisplayDriverVerificationEngine` package | Yes | deterministic mixed-signal stimulus and metric semantics need an owner |
| Add `DisplayDriverXcircuiteIntegration` package | Yes | compose stages/translators without modifying Xcircuite core or using global registry |
| Add DisplayDriver database facet/adapter | No | existing P0 facets already own canonical state |
| Add DisplayDriver-specific mutation framework | No | canonical replacement and numeric repair are first choice |
| Change Xcircuite core registry/planner | No | current immutable extension points are sufficient |
| Change DesignDatabase | No | exact one-database candidate and artifact dependency contracts are sufficient |
| Add circuit-studio product UI | Not initially | generic diff/evidence/review UI is the acceptance surface; specialize only after a demonstrated review gap |
| Add production PDK qualification | No | user-selected completion target is behavioral verification |

## 17. Design Completion Condition

この設計は、上記7つの topology-changing decision が specification として固定されれば
実装へ移行できる。実装完了の表現は次の条件をすべて満たす場合に限定する。

1. both corpora exercise actual registered executors and candidate commits;
2. every success and failure binds exact candidate, graph, specification, panel model, and scenario;
3. no DisplayDriver code directly mutates workspace files or launches engines outside FlowRuntime;
4. DRC/LVS/PEX/post-layout/timing/electrical evidence is reviewable and resumable;
5. protected verified-reference CAS succeeds only after human approval;
6. production qualification and tapeout release remain explicitly blocked without external evidence.
