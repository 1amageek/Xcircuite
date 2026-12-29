import Foundation
import Xcircuite
import DesignFlowKernel

extension XcircuiteFlowCLICommand {
    public static var usageText: String {
        helpText
    }

    public static var helpText: String {
        """
        Usage:
          xcircuite-flow initialize-workspace --project-root <path> [--pretty]
          xcircuite-flow create-database --project-root <path> --request <path> [--database-host-config <path>] [--pretty]
          xcircuite-flow open-database-mount --project-root <path> --request <path> [--database-host-config <path>] [--pretty]
          xcircuite-flow inspect-database-mounts --project-root <path> [--pretty]
          xcircuite-flow resolve-database-edit-context --project-root <path> --request <path> [--database-host-config <path>] [--pretty]
          xcircuite-flow query-database-snapshot --project-root <path> --request <path> [--database-host-config <path>] [--pretty]
          xcircuite-flow serve-database --project-root <path> --request <path> [--database-host-config <path>]
          xcircuite-flow diff-database-revisions --project-root <path> --request <path> [--database-host-config <path>] [--pretty]
          xcircuite-flow assess-database-disjoint-merge --project-root <path> --request <path> [--database-host-config <path>] [--pretty]
          xcircuite-flow publish-database-disjoint-merge --project-root <path> --request <path> [--database-host-config <path>] [--pretty]
          xcircuite-flow export-database-revision --project-root <path> --request <path> [--database-host-config <path>] [--pretty]
          xcircuite-flow retain-database-revision --project-root <path> --request <path> [--database-host-config <path>] [--pretty]
          xcircuite-flow release-database-retention --project-root <path> --request <path> [--database-host-config <path>] [--pretty]
          xcircuite-flow inspect-database-retention --project-root <path> --request <path> [--database-host-config <path>] [--pretty]
          xcircuite-flow promote-candidate-reference --project-root <path> --request <path> [--database-host-config <path>] [--pretty]
          xcircuite-flow reconcile-candidate-reference-promotion --project-root <path> --request <path> [--database-host-config <path>] [--pretty]
          xcircuite-flow inspect-release-bundle --project-root <path> --request <path> [--pretty]
          xcircuite-flow inspect-platform-capabilities [--run-id <id>] [--generated-at <timestamp>] [--test-evidence <path> --evidence-root <path> [--execute-tests]] [--pretty]
          xcircuite-flow compare-simulation-golden --golden-csv <path> --candidate-csv <path> [--max-absolute-delta <number>] [--max-relative-delta <number>] [--relative-delta-denominator-floor <number>] [--required-variable <name> ...] [--compare-variable <name> ...] [--no-interpolation] [--out <path>] [--pretty]
          xcircuite-flow assess-simulation-golden-corpus --project-root <path> --suite <path> [--transient-policy <path>] [--artifact-dir <path>] [--out <path>] [--pretty]
          xcircuite-flow run --project-root <path> --run-spec <path> --runtime-config <path> [--database-host-config <path>] [--pretty]
          xcircuite-flow resume-run --project-root <path> --run-id <id> --runtime-config <path> [--database-host-config <path>] [--pretty]
          xcircuite-flow inspect-run --project-root <path> --run-id <id> [--pretty]
          xcircuite-flow review-run --project-root <path> --run-id <id> [--pretty]
          xcircuite-flow approve-gate --project-root <path> --run-id <id> --stage-id <id> --verdict <approved|rejected> --reviewer <id> --reviewer-kind <human|agent|cli|system> [--note <text>] [--pretty]
          xcircuite-flow request-cancel --project-root <path> --run-id <id> --requested-by <id> --reason <text> [--pretty]
          xcircuite-flow progress-run --project-root <path> --run-id <id> [--since-sequence <n>] [--wait] [--timeout-ms <n>] [--poll-interval-ms <n>] [--pretty]
          xcircuite-flow attach-qualification-record --project-root <path> --runtime-config <path> --stage-id <id> --record-reference <path> [--out <path>] [--pretty]
          xcircuite-flow collect-generated-layout-signoff-corpus --project-root <path> --request <path> [--persist] [--pretty]
          xcircuite-flow validate-generated-layout-signoff-corpus --project-root <path> --report <path> [--policy <path>] [--persist] [--pretty]
          xcircuite-flow attach-generated-layout-ready-oracle-evidence --project-root <path> --report <path> --retained-signoff-report <path> [--persist] [--pretty]
          xcircuite-flow audit-generated-layout-signoff-corpus-coverage --project-root <path> --report <path> --policy <path> [--persist] [--pretty]
          xcircuite-flow assess-generated-layout-signoff-promotion --project-root <path> --validation <path> [--retained-signoff-report <path>] [--promotion-id <id>] [--persist] [--pretty]
          xcircuite-flow collect-generated-layout-failure-ladder --project-root <path> --run-id <id> [--ladder-id <id>] [--persist] [--pretty]
          xcircuite-flow audit-generated-layout-failure-ladder-coverage --project-root <path> --policy <path> --report <path> [--report <path> ...] [--persist] [--pretty]
          xcircuite-flow create-run --project-root <path> --run-id <id> --author <id> --author-kind <human|agent|cli|system> --intent <text> [--pretty]
          xcircuite-flow retain-run-input --project-root <path> --run-id <id> --input <path> --logical-id <id> --kind <artifact-kind> --format <artifact-format> [--pretty]
          xcircuite-flow list-design-operations --project-root <path> --runtime-config <path> [--pretty]
          xcircuite-flow submit-design-change --project-root <path> --run-id <id> --change <path> --runtime-config <path> [--pretty]
          xcircuite-flow execute-design-change --project-root <path> --run-id <id> (--change-artifact-id <id> | --change-path <path>) --runtime-config <path> [--database-host-config <path>] [--import-source-run-id <id>] [--physical-retention-intent <path>] [--pretty]
          xcircuite-flow verify-design-change --project-root <path> --dispatch-request <path> --runtime-config <path> [--pretty]
          xcircuite-flow run-parameter-sweep --project-root <path> --run-id <id> --sweep <path> --edit-context-request <path> --runtime-config <path> (--source-netlist-artifact-id <id> | --source-netlist-path <path>) [--max-verification-artifact-bytes <count>] [--database-host-config <path>] [--pretty]
          xcircuite-flow summarize-loop --project-root <path> --run-id <id> [--profile <path>] [--no-persist] [--pretty]
          xcircuite-flow evaluate-run-guard --project-root <path> --run-id <id> [--profile <path>] [--no-persist] [--pretty]
          xcircuite-flow compare-artifacts --project-root <path> --run-id <id> [--profile <path>] [--no-persist] [--pretty]
          xcircuite-flow inspect-toolchain-profile --runtime-config <path> [--project-root <path>] [--pretty]
          xcircuite-flow inspect-technology-catalog (--catalog-path <path> | --runtime-config <path> | --pdk-root <path>) [--catalog-path <path> ...] [--pdk-root <path> ...] [--project-root <path>] [--pretty]
          xcircuite-flow scaffold-run --project-root <path> --run-id <id> --out-run-spec <run.json> --out-runtime-config <runtime.json> [--stage <kind>[,<kind>...]] [--pretty]
          xcircuite-flow validate [--project-root <path>] [--run-spec <path>] [--runtime-config <path>] [--pretty]
          xcircuite-flow --help

        Standalone database-bound commands require --database-host-config. Its
        schema-v1 document declares one opaque authorization subject scope, the
        provider-side available grant set, one project artifact-root identity, and
        a canonically ordered set of managed-local SQLite provider profiles. Provider
        roots must be absolute and cannot reside under the project's .xcircuite
        metadata directory. The host configuration is never persisted into the
        workspace manifest or canonical design state.
        """
    }

    public static var initializeWorkspaceHelpText: String {
        """
        Usage:
          xcircuite-flow initialize-workspace --project-root <path> [--pretty]

        Idempotently creates or validates the canonical schema-v4 workspace
        manifest, then returns its schema-v1 secret-free mount projection. It does
        not create a DesignDatabase, select a provider, or persist credentials.
        """
    }

    public static var inspectDatabaseMountsHelpText: String {
        """
        Usage:
          xcircuite-flow inspect-database-mounts --project-root <path> [--pretty]

        Reads the canonical secret-free workspace manifest without opening database
        providers and returns its exact database mount declarations. The output does
        not attest provider availability, effective grants, or resolved revisions.
        """
    }

    public static var createDatabaseHelpText: String {
        """
        Usage:
          xcircuite-flow create-database --project-root <path> --request <path> [--database-host-config <path>] [--pretty]

        Creates or idempotently replays one database through the selected provider
        profile. A successful exact genesis/main result is persisted as one
        secret-free workspace mount. An unknown outcome never mutates the manifest;
        retry with the same operation identity and canonical request digest.
        """
    }

    public static var openDatabaseMountHelpText: String {
        """
        Usage:
          xcircuite-flow open-database-mount --project-root <path> --request <path> [--database-host-config <path>] [--pretty]

        Opens one authenticated workspace mount, consumes the exact main revision
        resolved while opening the session, opens that immutable snapshot, and
        returns its semantic identity, schema, dependencies, projections,
        capabilities, and effective grants after ordered cleanup.
        """
    }

    public static var queryDatabaseSnapshotHelpText: String {
        """
        Usage:
          xcircuite-flow query-database-snapshot --project-root <path> --request <path> [--database-host-config <path>] [--pretty]

        Opens the request's exact database mount and immutable revision through an
        injected authenticated host, executes one bounded DesignQueryRequest, and
        returns the exact DesignQueryPage including its keyset continuation. It
        never resolves a named reference or implicit latest revision.
        """
    }

    public static var serveDatabaseHelpText: String {
        """
        Usage:
          xcircuite-flow serve-database --project-root <path> --request <path> [--database-host-config <path>]

        Opens exactly one authenticated workspace mount and serves the versioned
        DesignDatabaseService protocol over length-prefixed standard input/output
        frames. The request fixes all frame, query-page, session-count, and timeout
        budgets. Standard output is reserved for protocol bytes. Input closure or a
        typed shutdown request closes service sessions, the database handle,
        workspace providers, and the artifact root in ownership order.
        """
    }

    public static var resolveDatabaseEditContextHelpText: String {
        """
        Usage:
          xcircuite-flow resolve-database-edit-context --project-root <path> --request <path> [--database-host-config <path>] [--pretty]

        Opens the authenticated workspace and resolves one exact base revision into
        a location-independent dependency graph, separate location/authority
        evidence, and an exact one-database edit scope. The request fixes the
        operation identity, resolution timestamp, and all resource budgets.
        """
    }

    public static var diffDatabaseRevisionsHelpText: String {
        """
        Usage:
          xcircuite-flow diff-database-revisions --project-root <path> --request <path> [--database-host-config <path>] [--pretty]

        Opens one exact authenticated database mount and delegates one bounded
        arbitrary-revision comparison to DesignDatabaseHandle.diff. Both revisions
        must belong to the mounted database; named references and implicit latest
        revisions are not accepted.
        """
    }

    public static var assessDatabaseDisjointMergeHelpText: String {
        """
        Usage:
          xcircuite-flow assess-database-disjoint-merge --project-root <path> --request <path> [--database-host-config <path>] [--pretty]

        Opens one exact authenticated database mount and delegates one bounded
        deterministic three-way merge assessment to DesignDatabaseHandle. The
        command returns either a typed conflict or a candidate that still requires
        domain semantic validation; it never publishes a merged revision.
        """
    }

    public static var publishDatabaseDisjointMergeHelpText: String {
        """
        Usage:
          xcircuite-flow publish-database-disjoint-merge --project-root <path> --request <path> [--database-host-config <path>] [--pretty]

        Publishes one deterministic two-parent candidate only after the mounted
        DesignDatabase runtime recomputes the disjoint assessment and verifies an
        exact one-parent candidate revision containing the merged semantic state.
        An unknown outcome is inspected with the same scoped operation and request
        digest; the command never promotes a named reference.
        """
    }

    public static var exportDatabaseRevisionHelpText: String {
        """
        Usage:
          xcircuite-flow export-database-revision --project-root <path> --request <path> [--database-host-config <path>] [--pretty]

        Opens one exact authenticated revision, selects a registered canonical
        domain exporter, applies the caller's bounded page budget, closes the
        snapshot and workspace session, then retains the typed JSON export in the
        selected run. It never resolves a named reference or mutates the database.
        """
    }

    public static var retainDatabaseRevisionHelpText: String {
        """
        Usage:
          xcircuite-flow retain-database-revision --project-root <path> --request <path> [--database-host-config <path>] [--pretty]

        Activates one exact revision-retention claim through the mounted database.
        Unknown outcomes are reconciled only with the same scoped operation and
        canonical request digest; the command never reissues the retain request.
        """
    }

    public static var releaseDatabaseRetentionHelpText: String {
        """
        Usage:
          xcircuite-flow release-database-retention --project-root <path> --request <path> [--database-host-config <path>] [--pretty]

        Permanently releases one exact retention claim using its expected revision
        and claim generation. Unknown outcomes are reconciled without reissuing the
        release request.
        """
    }

    public static var inspectDatabaseRetentionHelpText: String {
        """
        Usage:
          xcircuite-flow inspect-database-retention --project-root <path> --request <path> [--database-host-config <path>] [--pretty]

        Reads one caller-owned retention outcome using the exact database, subject
        scope, local operation identity, and request digest. It performs no retain
        or release mutation.
        """
    }

    public static var promoteCandidateReferenceHelpText: String {
        """
        Usage:
          xcircuite-flow promote-candidate-reference --project-root <path> --request <path> [--database-host-config <path>] [--pretty]

        Verifies retained DesignFlowKernel decision, authorization, candidate
        evidence, and approval artifacts before executing one authorized reference
        CAS through XcircuiteCandidatePromotionExecutor. A raw reference update is
        never exposed; unknown outcomes are reconciled by exact scoped operation and
        request digest and the resulting promotion record is retained in the run
        ledger.
        """
    }

    public static var reconcileCandidateReferencePromotionHelpText: String {
        """
        Usage:
          xcircuite-flow reconcile-candidate-reference-promotion --project-root <path> --request <path> [--database-host-config <path>] [--pretty]

        Re-reads one retained outcomeUnknown promotion record and its exact
        DesignFlowKernel authorization, then queries referenceStatus with the same
        scoped operation and canonical request digest. It never reissues the
        reference CAS and retains the reconciled status as a new immutable record.
        """
    }

    public static var inspectReleaseBundleHelpText: String {
        """
        Usage:
          xcircuite-flow inspect-release-bundle --project-root <path> --request <path> [--pretty]

        Integrity-verifies one exact retained ReleaseEngine bundle and every content
        identity it lists against the selected immutable run manifest. It validates
        the exact revision, approval, qualification, and active-retention inventory
        without creating approval, authorization, retention, or release state.
        """
    }

    public static var inspectPlatformCapabilitiesHelpText: String {
        """
        Usage:
          xcircuite-flow inspect-platform-capabilities [--run-id <id>] [--generated-at <timestamp>] [--project-root <path> --runtime-config <path> [--behavioral-evidence-binding <path> ...] [--production-qualification-request <path> ...] [--lineage-binding <path> ...]] [--test-evidence <path> --evidence-root <path> [--execute-tests]] [--out <path>] [--pretty]

        Builds the registry-projected action-domain snapshot and returns milestone
        readiness. Behavioral and production evidence are integrity-verified before
        registry promotion. Every --lineage-binding is audited from source intent
        through exact release and retention identities; inventory alone cannot pass
        the Agent loop gate. Persisted JSON is audit input only and cannot promote
        itself to passed. --execute-tests runs each bounded xcodebuild declaration,
        retains its transcript and execution record under --evidence-root, and
        supplies the in-process verification receipt required for test evidence.
        """
    }

    public static var summarizeLoopHelpText: String {
        """
        Usage:
          xcircuite-flow summarize-loop --project-root <path> --run-id <id> [--profile <path>] [--no-persist] [--pretty]

        Builds loop iteration and snapshot evidence from the run ledger, action log, approvals, and artifact envelopes. Persisted output is content-addressed and returned as artifact references.
        """
    }

    public static var evaluateRunGuardHelpText: String {
        """
        Usage:
          xcircuite-flow evaluate-run-guard --project-root <path> --run-id <id> [--profile <path>] [--no-persist] [--pretty]

        Builds a loop snapshot, evaluates deterministic guard detectors, and emits a structured guard result for external Agent and human review. Persisted output is content-addressed and returned as artifact references.
        """
    }

    public static var compareArtifactsHelpText: String {
        """
        Usage:
          xcircuite-flow compare-artifacts --project-root <path> --run-id <id> [--profile <path>] [--no-persist] [--pretty]

        Builds cross-artifact evaluation evidence from stage results, gates, design diff, artifact envelopes, and an optional FlowEvaluationProfile. Persisted output is content-addressed and returned as an artifact reference; the external Agent owns the next edit decision.
        """
    }

    public static var compareSimulationGoldenHelpText: String {
        """
        Usage:
          xcircuite-flow compare-simulation-golden --golden-csv <path> --candidate-csv <path> [--max-absolute-delta <number>] [--max-relative-delta <number>] [--relative-delta-denominator-floor <number>] [--required-variable <name> ...] [--compare-variable <name> ...] [--no-interpolation] [--out <path>] [--pretty]

        Compares a candidate simulation waveform CSV against a golden waveform CSV and emits a structured report with variable-level deltas, worst points, gate violations, and required-variable coverage. With --out, the report is also written to the given path.
        """
    }

    public static var assessSimulationGoldenCorpusHelpText: String {
        """
        Usage:
          xcircuite-flow assess-simulation-golden-corpus --project-root <path> --suite <path> [--transient-policy <path>] [--artifact-dir <path>] [--out <path>] [--pretty]

        Runs each SPICE netlist in a simulation golden corpus suite, compares the produced waveform against the checked-in golden waveform, writes per-case candidate waveform and comparison artifacts, and emits a corpus report with pass/fail counts and coverage tags.
        """
    }

    public static var resumeRunHelpText: String {
        """
        Usage:
          xcircuite-flow resume-run --project-root <path> --run-id <id> --runtime-config <path> [--database-host-config <path>] [--pretty]

        Loads runtime schema 8 and resumes the stored run plan. Successful profile stages require fresh preparation and exact input/configuration matching before reuse. Database-backed profiles require the configured authenticated host.
        """
    }

    public static var runHelpText: String {
        """
        Usage:
          xcircuite-flow run --project-root <path> --run-spec <path> --runtime-config <path> [--database-host-config <path>] [--pretty]

        Loads a run spec and runtime schema 8, then executes the flow. Profile stages persist immutable preparation and matched inputs before native CPU dispatch; database-backed profiles use --database-host-config for authenticated exact snapshot replay.
        """
    }

    public static var attachQualificationRecordHelpText: String {
        """
        Usage:
          xcircuite-flow attach-qualification-record --project-root <path> --runtime-config <path> --stage-id <id> --record-reference <path> [--out <path>] [--pretty]

        Attaches a ToolQualification-issued record reference to one runtime stage,
        verifies the referenced canonical record and its artifact integrity, then
        emits the updated runtime configuration.
        """
    }

    public static var scaffoldRunHelpText: String {
        """
        Usage:
          xcircuite-flow scaffold-run --project-root <path> --run-id <id> --out-run-spec <run.json> --out-runtime-config <runtime.json> [--stage <kind>[,<kind>...]] [--pretty]

        Writes a minimal valid XcircuiteFlowRunSpec + XcircuiteFlowRuntimeSpec pair
        with sequential stage IDs (001-…), placeholder input paths, and tools at
        minimumLevel "unknown" without fabricated qualification evidence. Stage kinds:
        coreSpiceSimulation, pex, postLayoutComparison (default: all three, in
        that order). Both files are decoded back through the real spec types and
        pass coverage validation before anything is written. Edit the placeholder
        paths, attach retained ToolQualification evidence, raise requirements only
        to verified levels, then run validate with the same --project-root.
        """
    }

    public static var validateHelpText: String {
        """
        Usage:
          xcircuite-flow validate [--project-root <path>] [--run-spec <path>] [--runtime-config <path>] [--pretty]

        Validates a run spec, runtime config, or both. When both are provided,
        the command also verifies that every run stage has a runtime executor.
        Add --project-root to resolve runtime technology catalogs and required files.
        """
    }

    public static var inspectToolchainProfileHelpText: String {
        """
        Usage:
          xcircuite-flow inspect-toolchain-profile --runtime-config <path> [--project-root <path>] [--pretty]

        Loads a runtime config and returns a structured toolchain profile readiness report. Unlike validate, this command returns failed readiness as JSON so Agent and CI callers can inspect missing PDK/catalog files without parsing thrown errors.
        """
    }

    public static var inspectTechnologyCatalogHelpText: String {
        """
        Usage:
          xcircuite-flow inspect-technology-catalog (--catalog-path <path> | --runtime-config <path> | --pdk-root <path>) [--catalog-path <path> ...] [--pdk-root <path> ...] [--project-root <path>] [--pretty]

        Loads one or more technology catalogs and returns entry-level required-file inventory. When --runtime-config is provided, the command also inspects toolchainProfile.technologyCatalogPath when present. When --pdk-root is provided, bounded catalog discovery runs under that root and relative required files can resolve from the PDK root when they are not present next to the catalog.
        """
    }

    public static var collectGeneratedLayoutSignoffCorpusHelpText: String {
        """
        Usage:
          xcircuite-flow collect-generated-layout-signoff-corpus --project-root <path> --request <path> [--persist] [--pretty]

        Loads a generated-layout signoff corpus request, collects run-ledger and review-bundle artifact refs for layout, DRC, LVS, PEX, simulation, and post-layout stages, and returns a corpus report with expected verdicts, coverage tags, oracle readiness, and SHA-256 / byte-count artifact refs. With --persist, the suite spec and report are written under .xcircuite/validation/generated-layout-signoff/<suite-id>/.
        """
    }

    public static var validateGeneratedLayoutSignoffCorpusHelpText: String {
        """
        Usage:
          xcircuite-flow validate-generated-layout-signoff-corpus --project-root <path> --report <path> [--policy <path>] [--persist] [--pretty]

        Loads a generated-layout signoff corpus report and applies a validation policy for case count, coverage, required stage families, oracle readiness, artifact hashes, byte counts, and integrity status. With --persist, the policy and validation result are written under .xcircuite/validation/generated-layout-signoff/<suite-id>/.
        """
    }

    public static var attachGeneratedLayoutReadyOracleEvidenceHelpText: String {
        """
        Usage:
          xcircuite-flow attach-generated-layout-ready-oracle-evidence --project-root <path> --report <path> --retained-signoff-report <path> [--persist] [--pretty]

        Loads a generated-layout signoff corpus report plus a retained signoff report, then attaches DRC/LVS/PEX ready-oracle evidence refs from passing retained external-oracle lanes. With --persist, the evidence-backed corpus report is written under .xcircuite/validation/generated-layout-signoff/<suite-id>/corpus-report-ready-oracle-evidence.json.
        """
    }

    public static var auditGeneratedLayoutSignoffCorpusCoverageHelpText: String {
        """
        Usage:
          xcircuite-flow audit-generated-layout-signoff-corpus-coverage --project-root <path> --report <path> --policy <path> [--persist] [--pretty]

        Loads a generated-layout signoff corpus report and an explicit coverage audit policy, then returns missing coverage tags, source artifact formats, signoff artifacts, stage families, and ready-oracle evidence requirements. With --persist, the policy and audit are written under .xcircuite/validation/generated-layout-signoff/<suite-id>/.
        """
    }

    public static var assessGeneratedLayoutSignoffPromotionHelpText: String {
        """
        Usage:
          xcircuite-flow assess-generated-layout-signoff-promotion --project-root <path> --validation <path> [--retained-signoff-report <path>] [--promotion-id <id>] [--persist] [--pretty]

        Loads a generated-layout corpus validation result and an optional retained signoff report, then emits a promotion assessment that separates local generated-layout corpus validation, case-level oracle readiness, retained DRC/LVS/PEX external-oracle infrastructure readiness, and production blockers. With --persist, the assessment is written under .xcircuite/validation/generated-layout-signoff/<suite-id>/promotion-assessment.json.
        """
    }

    public static var collectGeneratedLayoutFailureLadderHelpText: String {
        """
        Usage:
          xcircuite-flow collect-generated-layout-failure-ladder --project-root <path> --run-id <id> [--ladder-id <id>] [--persist] [--pretty]

        Loads a generated-layout signoff run, finds the first failed, blocked, incomplete, or integrity-failed ladder node, and returns typed diagnostics, source artifact refs, affected downstream stages, and retry evidence for Agent and human review. With --persist, the report is written under .xcircuite/runs/<run-id>/reports/generated-layout-failure-ladder-<ladder-id>.json and registered with <ladder-id> as its artifact ID.
        """
    }

    public static var auditGeneratedLayoutFailureLadderCoverageHelpText: String {
        """
        Usage:
          xcircuite-flow audit-generated-layout-failure-ladder-coverage --project-root <path> --policy <path> --report <path> [--report <path> ...] [--persist] [--pretty]

        Loads one or more generated-layout failure ladder reports plus an explicit coverage audit policy, then returns missing first-failing families, evidence artifacts, and diagnostic-code coverage. With --persist, the policy and audit are written under .xcircuite/assessments/generated-layout-failure-ladder/<audit-id>/.
        """
    }

    public static var createRunHelpText: String {
        """
        Usage:
          xcircuite-flow create-run --project-root <path> --run-id <id> --author <id> --author-kind <human|agent|cli|system> --intent <text> [--pretty]

        Creates an empty run that records the work of one author. The author kind has no
        default, so an agent is never recorded as a person.
        """
    }

    public static var retainRunInputHelpText: String {
        """
        Usage:
          xcircuite-flow retain-run-input --project-root <path> --run-id <id> --input <path> --logical-id <id> --kind <artifact-kind> --format <artifact-format> [--pretty]

        Copies one authored file into the run as an immutable input and prints its exact
        binding. A design change or a parameter sweep names the file by that binding.
        """
    }

    public static var listDesignOperationsHelpText: String {
        """
        Usage:
          xcircuite-flow list-design-operations --project-root <path> --runtime-config <path> [--pretty]

        Lists every operation that has a registered executable handler, with the handler
        version, input schema, target facets, required verification and any blocker. The
        list is ordered by identifier and recommends nothing.
        """
    }

    public static var submitDesignChangeHelpText: String {
        """
        Usage:
          xcircuite-flow submit-design-change --project-root <path> --run-id <id> --change <path> --runtime-config <path> [--pretty]

        Admits one design change written by an agent or a person and retains its exact
        bytes. Unknown or repeated keys, an unregistered operation, another handler
        version or input schema, different verification requirements, and a missing or
        altered input artifact are rejected before anything is stored.
        """
    }

    public static var executeDesignChangeHelpText: String {
        """
        Usage:
          xcircuite-flow execute-design-change --project-root <path> --run-id <id> (--change-artifact-id <id> | --change-path <path>) --runtime-config <path> [--database-host-config <path>] [--import-source-run-id <id>] [--physical-retention-intent <path>] [--pretty]

        Applies one retained design change exactly as written and commits it as a candidate
        revision. Main is unchanged. A trusted injected host or --database-host-config is
        required; without either the command exits with code 69.

        A stage-then-import operation requires --import-source-run-id and resolves its
        succeeded stage result and every referenced artifact from that terminal run.

        A physical implementation change requires --physical-retention-intent. Its
        schema-v1 JSON supplies targetMountID, operationID, claimID, reason and
        evidenceDigest naming the retained design-change bytes. The mount must grant
        retain and inspect-own-operation-outcome. protectionStatus is reported
        separately from mutation success; a rejected or unresolved retention remains
        unprotected and preserves the mutation evidence.
        """
    }

    public static var verifyDesignChangeHelpText: String {
        """
        Usage:
          xcircuite-flow verify-design-change --project-root <path> --dispatch-request <path> --runtime-config <path> [--pretty]

        Loads one typed XcircuiteVerificationDispatchRequest that binds the exact commit
        execution, stage inputs, candidate revision and dependency graph digest. Every
        required stage runs through the configured runtime. Stale or mismatched evidence
        is rejected and one immutable evidence binding is retained.
        """
    }

    public static var runParameterSweepHelpText: String {
        """
        Usage:
          xcircuite-flow run-parameter-sweep --project-root <path> --run-id <id> --sweep <path> --edit-context-request <path> --runtime-config <path> (--source-netlist-artifact-id <id> | --source-netlist-path <path>) [--max-verification-artifact-bytes <count>] [--database-host-config <path>] [--pretty]

        Evaluates the points listed in --sweep, in order, against one exact base revision.
        The document holds schemaVersion, author, points and completionRule, which is
        run-all or stop-after-first-pass. An invalid point rejects the whole request
        before the first child run. A point equal to the base is reported as unchanged.
        An unknown commit outcome stops the sweep. Points are never generated, reordered,
        merged or added. A trusted injected host or --database-host-config is required.
        """
    }

}
