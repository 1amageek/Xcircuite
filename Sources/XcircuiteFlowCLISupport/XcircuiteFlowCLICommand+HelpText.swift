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
          xcircuite-flow approve-gate --project-root <path> --run-id <id> --stage-id <id> --verdict <approved|rejected> --reviewer <id> [--reviewer-kind <human|agent|cli|system>] [--note <text>] [--pretty]
          xcircuite-flow request-cancel --project-root <path> --run-id <id> --requested-by <id> --reason <text> [--pretty]
          xcircuite-flow progress-run --project-root <path> --run-id <id> [--since-sequence <n>] [--wait] [--timeout-ms <n>] [--poll-interval-ms <n>] [--pretty]
          xcircuite-flow attach-qualification-record --project-root <path> --runtime-config <path> --stage-id <id> --record-reference <path> [--out <path>] [--pretty]
          xcircuite-flow generate-planning-problem --project-root <path> --run-id <id> --source <source> [--runtime-config <path>] [--summary-artifact-id <id>] [--summary-path <path>] [--layout-artifact-id <id>] [--layout-path <path>] [--layout-netlist-path <path>] [--schematic-netlist-path <path>] [--source-netlist-path <path>] [--technology-artifact-id <id>] [--technology-path <path>] [--metric-report-path <path>] [--repair-hint-artifact-id <id>] [--repair-hint-path <path>] [--action-domain-artifact-id <id>] [--action-domain-path <path>] [--pretty]
          xcircuite-flow collect-generated-layout-signoff-corpus --project-root <path> --request <path> [--persist] [--pretty]
          xcircuite-flow validate-generated-layout-signoff-corpus --project-root <path> --report <path> [--policy <path>] [--persist] [--pretty]
          xcircuite-flow attach-generated-layout-ready-oracle-evidence --project-root <path> --report <path> --retained-signoff-report <path> [--persist] [--pretty]
          xcircuite-flow audit-generated-layout-signoff-corpus-coverage --project-root <path> --report <path> --policy <path> [--persist] [--pretty]
          xcircuite-flow assess-generated-layout-signoff-promotion --project-root <path> --validation <path> [--retained-signoff-report <path>] [--promotion-id <id>] [--persist] [--pretty]
          xcircuite-flow collect-generated-layout-failure-ladder --project-root <path> --run-id <id> [--ladder-id <id>] [--persist] [--pretty]
          xcircuite-flow audit-generated-layout-failure-ladder-coverage --project-root <path> --policy <path> --report <path> [--report <path> ...] [--persist] [--pretty]
          xcircuite-flow audit-problem-translation --project-root <path> --run-id <id> [--problem-artifact-id <id>] [--problem-path <path>] [--pretty]
          xcircuite-flow validate-planning-problem --project-root <path> --run-id <id> [--problem-artifact-id <id>] [--problem-path <path>] [--action-domain-artifact-id <id>] [--action-domain-path <path>] [--pretty]
          xcircuite-flow generate-candidate-plan --project-root <path> --run-id <id> [--problem-artifact-id <id>] [--problem-path <path>] [--rejected-plans-artifact-id <id>] [--rejected-plans-path <path>] [--metric-threshold-profile-artifact-id <id>] [--metric-threshold-profile-path <path>] [--cost-calibration-artifact-id <id>] [--cost-calibration-path <path>] [--pareto-candidates-artifact-id <id>] [--pareto-candidates-path <path>] [--strategy <name>] [--calibration-policy <disabled|cp7-feedback>] [--pretty]
          xcircuite-flow run-symbolic-planner-family --project-root <path> --run-id <id> [--family-run-id <id>] [--problem-artifact-id <id>] [--problem-path <path>] [--rejected-plans-artifact-id <id>] [--rejected-plans-path <path>] [--metric-threshold-profile-artifact-id <id>] [--metric-threshold-profile-path <path>] [--cost-calibration-artifact-id <id>] [--cost-calibration-path <path>] [--pareto-candidates-artifact-id <id>] [--pareto-candidates-path <path>] [--strategy <name> ...] [--calibration-policy <disabled|cp7-feedback>] [--selection-policy <name>] [--pretty]
          xcircuite-flow export-symbolic-planner-problem --project-root <path> --run-id <id> [--problem-artifact-id <id>] [--problem-path <path>] [--action-domain-artifact-id <id>] [--action-domain-path <path>] [--pretty]
          xcircuite-flow run-symbolic-planner-solver --project-root <path> --run-id <id> --executable-path <path> [--arg <value> ...] [--timeout-seconds <seconds>] [--domain-artifact-id <id>] [--domain-path <path>] [--problem-artifact-id <id>] [--problem-path <path>] [--pddl-export-artifact-id <id>] [--pddl-export-path <path>] [--working-directory-path <path>] [--solver-plan-output-path <path>] [--no-import] [--pretty]
          xcircuite-flow validate-symbolic-planner-solver --project-root <path> --run-id <id> --executable-path <path> [--tool-id <id>] [--arg <value> ...] [--timeout-seconds <seconds>] [--expected-action-id <id> ...] [--allow-missing-goal-coverage] [--require-optimality] [--max-solver-cost <number>] [--require-native-certificate] [--certificate-artifact-id <id>] [--certificate-path <path>] [--certificate-format <auto|generic-json|generic-text|fast-downward-text|metric-ff-text|optic-text|madagascar-text>] [--require-proof-validation] [--proof-artifact-id <id>] [--proof-path <path>] [--proof-checker-executable-path <path>] [--proof-checker-arg <value> ...] [--proof-checker-timeout-seconds <seconds>] [--proof-checker-working-directory-path <path>] [--policy-id <id>] [--domain-artifact-id <id>] [--domain-path <path>] [--problem-artifact-id <id>] [--problem-path <path>] [--pddl-export-artifact-id <id>] [--pddl-export-path <path>] [--working-directory-path <path>] [--solver-plan-output-path <path>] [--pretty]
          xcircuite-flow discover-installed-symbolic-planner-solvers --project-root <path> --run-id <id> [--lane-id <id>] [--search-path <path> ...] [--selection-policy <id>] [--promote-selected-plan] [--allow-failing-validation-promotion] [--skip-promotion-verification] [--batch-spec-output-path <path>] [--pretty]
          xcircuite-flow run-symbolic-planner-solver-family --project-root <path> --spec <path> [--comparison-id <id>] [--no-promote] [--allow-failing-validation-promotion] [--skip-promotion-verification] [--pretty]
          xcircuite-flow compare-symbolic-planner-solver-family --project-root <path> --run-id <id> [--comparison-id <id>] [--validation-artifact-id <id> ...] [--validation-path <path> ...] [--selection-policy <id>] [--pretty]
          xcircuite-flow promote-symbolic-planner-solver-family-selection --project-root <path> --run-id <id> [--comparison-id <id>] [--comparison-artifact-id <id>] [--comparison-path <path>] [--candidate-index <n>] [--allow-failing-validation] [--skip-verification] [--pretty]
          xcircuite-flow assess-symbolic-planner-solver-corpus --project-root <path> --suite-spec <path> [--pretty]
          xcircuite-flow assess-symbolic-planner-solver-corpus --project-root <path> --suite-id <id> --executable-path <path> [--tool-id <id>] [--arg <value> ...] [--timeout-seconds <seconds>] [--policy-id <id>] [--required-coverage-tag <tag> ...] [--case-coverage <case-id:tag[,tag]> ...] [--allow-missing-goal-coverage] [--require-optimality] [--max-solver-cost <number>] [--require-proof-validation] [--proof-checker-executable-path <path>] [--proof-checker-arg <value> ...] [--proof-checker-timeout-seconds <seconds>] [--proof-checker-working-directory-path <path>] [--case-proof <case-id:path> ...] --case <run-id:expected-action-ids> [--case <run-id:expected-action-ids> ...] [--pretty]
          xcircuite-flow symbolic-planner-feature-matrix [--pretty]
          xcircuite-flow import-symbolic-planner-plan --project-root <path> --run-id <id> [--problem-artifact-id <id>] [--problem-path <path>] [--pddl-export-artifact-id <id>] [--pddl-export-path <path>] [--solver-plan-artifact-id <id>] [--solver-plan-path <path>] [--pretty]
          xcircuite-flow generate-parameter-candidates --project-root <path> --run-id <id> [--problem-artifact-id <id>] [--problem-path <path>] [--rejected-plans-artifact-id <id>] [--rejected-plans-path <path>] [--previous-parameter-candidates-artifact-id <id>] [--previous-parameter-candidates-path <path>] [--metric-threshold-profile-artifact-id <id>] [--metric-threshold-profile-path <path>] [--cost-calibration-artifact-id <id>] [--cost-calibration-path <path>] [--pareto-candidates-artifact-id <id>] [--pareto-candidates-path <path>] [--strategy <name>] [--max-candidates <count>] [--pretty]
          xcircuite-flow synthesize-parameter-candidate-plan --project-root <path> --run-id <id> [--problem-artifact-id <id>] [--problem-path <path>] [--parameter-candidates-artifact-id <id>] [--parameter-candidates-path <path>] [--rejected-plans-artifact-id <id>] [--rejected-plans-path <path>] [--candidate-id <id>] [--rank <n>] [--strategy <name>] [--include-rejected-candidates] [--pretty]
          xcircuite-flow approve-candidate-plan-risk --project-root <path> --run-id <id> --approval-id <id> --reviewer <name> [--reviewer-kind agent|human|cli|system] [--decision approved|rejected] [--note <text>] [--pretty]
          xcircuite-flow verify-candidate-plan --project-root <path> --dispatch-request <path> --runtime-config <path> [--pretty]
          xcircuite-flow execute-candidate-plan --project-root <path> --run-id <id> (--candidate-plan-artifact-id <id> | --candidate-plan-path <path>) --runtime-config <path> [--database-host-config <path>] [--import-source-run-id <id>] [--actor <id>] [--pretty]
          xcircuite-flow run-numeric-repair-loop --project-root <path> --run-id <id> --edit-context-request <path> --runtime-config <path> (--source-netlist-artifact-id <id> | --source-netlist-path <path>) [--problem-artifact-id <id>] [--problem-path <path>] [--candidate-strategy <name>] [--max-candidates <count>] [--max-iterations <count>] [--max-verification-artifact-bytes <count>] [--actor <id>] [--database-host-config <path>] [--pretty]
          xcircuite-flow generate-improvement-artifacts --project-root <path> --run-id <id> [--problem-artifact-id <id>] [--problem-path <path>] [--numeric-repair-loop-artifact-id <id>] [--numeric-repair-loop-path <path>] [--generated-at <timestamp>] [--pretty]
          xcircuite-flow assess-verified-improvement-corpus --project-root <path> --suite-spec <path> [--persist] [--pretty]
          xcircuite-flow run-selected-suggested-action --project-root <path> --run-id <id> [--action-id <id>] [--database-host-config <path>]
          xcircuite-flow summarize-loop --project-root <path> --run-id <id> [--profile <path>] [--no-persist] [--pretty]
          xcircuite-flow evaluate-run-guard --project-root <path> --run-id <id> [--profile <path>] [--no-persist] [--pretty]
          xcircuite-flow compare-artifacts --project-root <path> --run-id <id> [--profile <path>] [--no-persist] [--pretty]
          xcircuite-flow write-opamp-evaluation-profile --out <path> [--profile-id <id>] [--pretty]
          xcircuite-flow write-opamp-spec --out <path> [--spec-id <id>] [--supply-v <number>] [--load-cap-f <number>] [--gain-db <number>] [--ugb-hz <number>] [--phase-margin-deg <number>] [--slew-rate-v-per-s <number>] [--pretty]
          xcircuite-flow list-opamp-topologies --spec <path> [--pretty]
          xcircuite-flow size-opamp --spec <path> [--technology <path>] [--topology <twoStageMiller|foldedCascode|telescopicCascode>] [--project-root <path> --run-id <id>] [--no-persist] [--pretty]
          xcircuite-flow validate-opamp-simulation-decks --deck-set <path> [--mode <parseOnly|executeCoreSpice>|--execute] [--out <path>] [--project-root <path> --run-id <id> --persist] [--pretty]
          xcircuite-flow run-opamp-simulation-decks --deck-set <path> [--output-variable <name|auto>] [--out <path>] [--project-root <path> --run-id <id> --persist] [--pretty]
          xcircuite-flow extract-opamp-waveform-metrics --analysis <ac-open-loop|tran-positive-step|tran-negative-step|noise-input-referred> --waveform <path> [--output-variable <name|auto>] [--out <path>] [--project-root <path> --run-id <id> --persist] [--pretty]
          xcircuite-flow merge-opamp-metric-extractions --extraction <path> [--extraction <path> ...] [--out <path>] [--project-root <path> --run-id <id> --persist] [--pretty]
          xcircuite-flow evaluate-opamp --spec <path> (--cross-artifact-evaluation <path> | --sizing-result <path> | --simulation-metric-report <path> | --simulation-run-summary <path> | --simulation-measurements <path> | --opamp-metric-extraction <path>) [--out <path>] [--project-root <path> --run-id <id> --persist] [--pretty]
          xcircuite-flow compare-opamp-post-layout --spec <path> --pre-report <path> --post-report <path> [--out <path>] [--project-root <path> --run-id <id> --persist] [--pretty]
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

    public static var writeOpAmpEvaluationProfileHelpText: String {
        """
        Usage:
          xcircuite-flow write-opamp-evaluation-profile --out <path> [--profile-id <id>] [--pretty]

        Writes an FlowEvaluationProfile for op-amp design evaluation channels and required artifact roles. The profile is evaluation material, not a fixed design loop.
        """
    }

    public static var writeOpAmpSpecHelpText: String {
        """
        Usage:
          xcircuite-flow write-opamp-spec --out <path> [--spec-id <id>] [--supply-v <number>] [--load-cap-f <number>] [--gain-db <number>] [--ugb-hz <number>] [--phase-margin-deg <number>] [--slew-rate-v-per-s <number>] [--pretty]

        Writes a first-class OpAmpSpec JSON file with gain, bandwidth, stability, slew, CMRR, PSRR, noise, offset, power, swing, and common-mode requirements.
        """
    }

    public static var listOpAmpTopologiesHelpText: String {
        """
        Usage:
          xcircuite-flow list-opamp-topologies --spec <path> [--pretty]

        Ranks two-stage Miller, folded cascode, and telescopic cascode topology candidates against an OpAmpSpec and returns structured capability diagnostics.
        """
    }

    public static var sizeOpAmpHelpText: String {
        """
        Usage:
          xcircuite-flow size-opamp --spec <path> [--technology <path>] [--topology <twoStageMiller|foldedCascode|telescopicCascode>] [--project-root <path> --run-id <id>] [--no-persist] [--pretty]

        Generates an initial gm/Id sizing result, SPICE netlist, estimated metrics, and analog layout constraint plan. By default the command persists opamp artifacts under .xcircuite/runs/<run-id>/opamp/.
        """
    }

    public static var validateOpAmpSimulationDecksHelpText: String {
        """
        Usage:
          xcircuite-flow validate-opamp-simulation-decks --deck-set <path> [--mode <parseOnly|executeCoreSpice>|--execute] [--out <path>] [--project-root <path> --run-id <id> --persist] [--pretty]

        Parses an OpAmpSimulationDeckSet and, in executeCoreSpice mode, runs every deck through CoreSpiceSimulationEngine while checking required direct measurements and waveform-post-processing contracts.
        """
    }

    public static var runOpAmpSimulationDecksHelpText: String {
        """
        Usage:
          xcircuite-flow run-opamp-simulation-decks --deck-set <path> [--output-variable <name|auto>] [--out <path>] [--project-root <path> --run-id <id> --persist] [--pretty]

        Executes every runnable deck in an OpAmpSimulationDeckSet through CoreSpiceSimulationEngine, writes waveform evidence when persisted, extracts direct and waveform-derived metrics, and emits a merged op-amp metric extraction for evaluation. The output variable defaults to auto-detection from waveform voltage names.
        """
    }

    public static var extractOpAmpWaveformMetricsHelpText: String {
        """
        Usage:
          xcircuite-flow extract-opamp-waveform-metrics --analysis <ac-open-loop|tran-positive-step|tran-negative-step|noise-input-referred> --waveform <path> [--output-variable <name|auto>] [--out <path>] [--project-root <path> --run-id <id> --persist] [--pretty]

        Extracts op-amp metrics from CoreSpice waveform CSV artifacts. AC waveforms produce gain, unity-gain frequency, and phase-margin material when available; transient waveforms produce slew and settling metrics; noise waveforms produce input-referred-noise metrics. The output variable defaults to auto-detection from waveform voltage names.
        """
    }

    public static var mergeOpAmpMetricExtractionsHelpText: String {
        """
        Usage:
          xcircuite-flow merge-opamp-metric-extractions --extraction <path> [--extraction <path> ...] [--out <path>] [--project-root <path> --run-id <id> --persist] [--pretty]

        Merges multiple op-amp metric extraction artifacts into one evaluation-ready artifact. Duplicate metrics are resolved by input order and conflicting values are retained as structured diagnostics.
        """
    }

    public static var evaluateOpAmpHelpText: String {
        """
        Usage:
          xcircuite-flow evaluate-opamp --spec <path> (--cross-artifact-evaluation <path> | --sizing-result <path> | --simulation-metric-report <path> | --simulation-run-summary <path> | --simulation-measurements <path> | --opamp-metric-extraction <path>) [--out <path>] [--project-root <path> --run-id <id> --persist] [--pretty]

        Evaluates op-amp metrics against an OpAmpSpec and emits pass/fail/missing results with failure classifications and suggested next actions for an external Agent or developer. Simulation metric reports, simulation run summaries, measurements.json artifacts, op-amp waveform metric extraction artifacts, and merged op-amp metric extraction artifacts are mapped into first-class op-amp metrics before evaluation.
        """
    }

    public static var compareOpAmpPostLayoutHelpText: String {
        """
        Usage:
          xcircuite-flow compare-opamp-post-layout --spec <path> --pre-report <path> --post-report <path> [--out <path>] [--project-root <path> --run-id <id> --persist] [--pretty]

        Compares pre-layout and post-layout op-amp evaluation reports and classifies PEX-driven regressions such as gain loss, stability loss, slew degradation, noise growth, and offset drift.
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

    public static var generatePlanningProblemHelpText: String {
        """
        Usage:
          xcircuite-flow generate-planning-problem --project-root <path> --run-id <id> --source <source> [--runtime-config <path>] [--summary-artifact-id <id>] [--summary-path <path>] [--layout-artifact-id <id>] [--layout-path <path>] [--layout-netlist-path <path>] [--schematic-netlist-path <path>] [--source-netlist-path <path>] [--technology-artifact-id <id>] [--technology-path <path>] [--metric-report-path <path>] [--repair-hint-artifact-id <id>] [--repair-hint-path <path>] [--action-domain-artifact-id <id>] [--action-domain-path <path>] [--pretty]

        Sources: initial-design-intent, drc-summary, lvs-summary, pex-summary,
        simulation-diagnostic, logic-diagnostic, rtl-diagnostic, dft-diagnostic,
        physical-diagnostic, timing-diagnostic, electrical-diagnostic, and
        release-diagnostic. The source artifact is integrity-verified and retained
        by exact content identity. When --runtime-config is supplied, only
        executable operations from its immutable registry are attached. The same
        registry projection is retained as the exact action-domain snapshot before
        the planning problem is published, and every attached action is checked
        against its registration kind, handler version, and handler identity. If
        the registry is empty, blocked, mismatched, or has no operation matching the
        draft, the command fails with a typed error and does not persist an
        unexecutable planning problem.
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

        Loads a generated-layout corpus validation result and an optional retained signoff report, then emits a promotion assessment that separates local generated-layout corpus validation, case-level oracle readiness, retained DRC/LVS/PEX external-oracle infrastructure readiness, production blockers, and suggested next actions. With --persist, the assessment is written under .xcircuite/validation/generated-layout-signoff/<suite-id>/promotion-assessment.json.
        """
    }

    public static var collectGeneratedLayoutFailureLadderHelpText: String {
        """
        Usage:
          xcircuite-flow collect-generated-layout-failure-ladder --project-root <path> --run-id <id> [--ladder-id <id>] [--persist] [--pretty]

        Loads a generated-layout signoff run, finds the first failed, blocked, incomplete, or integrity-failed ladder node, and returns typed diagnostics, source artifact refs, affected downstream stages, retry evidence, and suggested candidate actions for Agent and human review. With --persist, the report is written under .xcircuite/runs/<run-id>/reports/generated-layout-failure-ladder-<ladder-id>.json and registered with <ladder-id> as its artifact ID.
        """
    }

    public static var auditGeneratedLayoutFailureLadderCoverageHelpText: String {
        """
        Usage:
          xcircuite-flow audit-generated-layout-failure-ladder-coverage --project-root <path> --policy <path> --report <path> [--report <path> ...] [--persist] [--pretty]

        Loads one or more generated-layout failure ladder reports plus an explicit coverage audit policy, then returns missing first-failing families, suggested actions, evidence artifacts, and diagnostic-code coverage. With --persist, the policy and audit are written under .xcircuite/assessments/generated-layout-failure-ladder/<audit-id>/.
        """
    }

    public static var validatePlanningProblemHelpText: String {
        """
        Usage:
          xcircuite-flow validate-planning-problem --project-root <path> --run-id <id> [--problem-artifact-id <id>] [--problem-path <path>] [--action-domain-artifact-id <id>] [--action-domain-path <path>] [--pretty]

        Loads planning/problem.json and planning/action-domain-snapshot.json, validates the translated planning problem before plan generation, and writes planning/problem-validation.json.
        """
    }

    public static var auditProblemTranslationHelpText: String {
        """
        Usage:
          xcircuite-flow audit-problem-translation --project-root <path> --run-id <id> [--problem-artifact-id <id>] [--problem-path <path>] [--pretty]

        Loads planning/problem.json and its retained registry-projected action-domain snapshot, audits source diagnostic and human-intent clause coverage across objectives, constraints, goal atoms, candidate actions, verification gates, and candidate-produced goal effects, then writes planning/problem-translation-audit.json. A missing or integrity-invalid snapshot is a typed failure; this command never synthesizes an empty capability snapshot.
        """
    }

    public static var generateCandidatePlanHelpText: String {
        """
        Usage:
          xcircuite-flow generate-candidate-plan --project-root <path> --run-id <id> [--problem-artifact-id <id>] [--problem-path <path>] [--rejected-plans-artifact-id <id>] [--rejected-plans-path <path>] [--metric-threshold-profile-artifact-id <id>] [--metric-threshold-profile-path <path>] [--cost-calibration-artifact-id <id>] [--cost-calibration-path <path>] [--pareto-candidates-artifact-id <id>] [--pareto-candidates-path <path>] [--strategy <name>] [--calibration-policy <disabled|cp7-feedback>] [--pretty]

        Loads planning/problem.json, its retained registry-projected action-domain snapshot, and optional rejected-plan and CP7 calibration artifacts, then writes planning/candidate-plan.json and planning/symbolic-planner-trace.json for planner, executor, and review consumption. Every candidate action must bind to an executable mutation registration in the retained snapshot. Missing, integrity-invalid, or unexecutable bindings fail without generating a candidate. With --calibration-policy cp7-feedback, CP7 artifacts in the request or run manifest select a calibrated symbolic strategy and are recorded in the policy trace.
        """
    }

    public static var runSymbolicPlannerFamilyHelpText: String {
        """
        Usage:
          xcircuite-flow run-symbolic-planner-family --project-root <path> --run-id <id> [--family-run-id <id>] [--problem-artifact-id <id>] [--problem-path <path>] [--rejected-plans-artifact-id <id>] [--rejected-plans-path <path>] [--metric-threshold-profile-artifact-id <id>] [--metric-threshold-profile-path <path>] [--cost-calibration-artifact-id <id>] [--cost-calibration-path <path>] [--pareto-candidates-artifact-id <id>] [--pareto-candidates-path <path>] [--strategy <name> ...] [--calibration-policy <disabled|cp7-feedback>] [--selection-policy prefer-ready-then-goal-coverage-then-score] [--pretty]

        Runs multiple symbolic candidate-plan strategies over the same planning problem, retained registry-projected action-domain snapshot, and evidence. It writes per-strategy candidate plan and trace artifacts under planning/symbolic-planner/family/<family-run-id>/, writes a family-run summary artifact, and promotes the selected candidate to planning/candidate-plan.json plus planning/symbolic-planner-trace.json. Missing or unexecutable operation bindings fail before family selection.
        """
    }

    public static var exportSymbolicPlannerProblemHelpText: String {
        """
        Usage:
          xcircuite-flow export-symbolic-planner-problem --project-root <path> --run-id <id> [--problem-artifact-id <id>] [--problem-path <path>] [--action-domain-artifact-id <id>] [--action-domain-path <path>] [--pretty]

        Loads planning/problem.json and the exact retained planning/action-domain-snapshot.json, then writes PDDL-compatible symbolic planner domain/problem files plus a mapping artifact for external solver integration. Operations not marked as executable candidate mutations are excluded with typed diagnostics, and a missing snapshot is never synthesized.
        """
    }

    public static var runSymbolicPlannerSolverHelpText: String {
        """
        Usage:
          xcircuite-flow run-symbolic-planner-solver --project-root <path> --run-id <id> --executable-path <path> [--arg <value> ...] [--timeout-seconds <seconds>] [--domain-artifact-id <id>] [--domain-path <path>] [--problem-artifact-id <id>] [--problem-path <path>] [--pddl-export-artifact-id <id>] [--pddl-export-path <path>] [--working-directory-path <path>] [--solver-plan-output-path <path>] [--no-import] [--pretty]

        Runs an external PDDL-compatible symbolic planner with timeout and process-tree cleanup, writes solver stdout/stderr/run-report artifacts, preserves the solver plan, and imports it into planning/candidate-plan.json unless --no-import is set.
        Supported argument placeholders: {domain}, {problem}, {solverPlan}.
        """
    }

    public static var validateSymbolicPlannerSolverHelpText: String {
        """
        Usage:
          xcircuite-flow validate-symbolic-planner-solver --project-root <path> --run-id <id> --executable-path <path> [--tool-id <id>] [--arg <value> ...] [--timeout-seconds <seconds>] [--expected-action-id <id> ...] [--allow-missing-goal-coverage] [--require-optimality] [--max-solver-cost <number>] [--require-native-certificate] [--certificate-artifact-id <id>] [--certificate-path <path>] [--certificate-format <auto|generic-json|generic-text|fast-downward-text|metric-ff-text|optic-text|madagascar-text>] [--require-proof-validation] [--proof-artifact-id <id>] [--proof-path <path>] [--proof-checker-executable-path <path>] [--proof-checker-arg <value> ...] [--proof-checker-timeout-seconds <seconds>] [--proof-checker-working-directory-path <path>] [--policy-id <id>] [--domain-artifact-id <id>] [--domain-path <path>] [--problem-artifact-id <id>] [--problem-path <path>] [--pddl-export-artifact-id <id>] [--pddl-export-path <path>] [--working-directory-path <path>] [--solver-plan-output-path <path>] [--pretty]

        Runs an external symbolic planner on the run's PDDL artifacts, imports the solver plan, verifies goal coverage, optionally parses a native solver certificate from an explicit certificate artifact/path or the solver stdout artifact, validates a solver proof artifact with an external checker, and writes planning/symbolic-planner/solver-certificate.json plus solver-validation.json. The result is domain validation evidence, not a tool qualification decision.
        """
    }

    public static var discoverInstalledSymbolicPlannerSolversHelpText: String {
        """
        Usage:
          xcircuite-flow discover-installed-symbolic-planner-solvers --project-root <path> --run-id <id> [--lane-id <id>] [--search-path <path> ...] [--selection-policy <id>] [--promote-selected-plan] [--allow-failing-validation-promotion] [--skip-promotion-verification] [--batch-spec-output-path <path>] [--pretty]

        Discovers installed symbolic planner binaries for known solver families, writes planning/symbolic-planner/installed-solver-lane.json, and returns a batch request containing only available candidates so Agent/CI can run solver-family validation when binaries are present.
        """
    }

    public static var runSymbolicPlannerSolverFamilyHelpText: String {
        """
        Usage:
          xcircuite-flow run-symbolic-planner-solver-family --project-root <path> --spec <path> [--comparison-id <id>] [--no-promote] [--allow-failing-validation-promotion] [--skip-promotion-verification] [--pretty]

        Loads a solver-family batch spec, validates each external symbolic planner against the requested domain constraints, snapshots candidate certificates under planning/symbolic-planner/solver-family/<comparison-id>/candidates/<candidate-id>/, compares the resulting certificates, optionally promotes the selected plan, writes solver-family-batch.json, and returns all comparison/promotion artifacts.
        """
    }

    public static var compareSymbolicPlannerSolverFamilyHelpText: String {
        """
        Usage:
          xcircuite-flow compare-symbolic-planner-solver-family --project-root <path> --run-id <id> [--comparison-id <id>] [--validation-artifact-id <id> ...] [--validation-path <path> ...] [--selection-policy <id>] [--pretty]

        Compares existing symbolic planner solver validation certificates, scores domain correctness and replay evidence, writes planning/symbolic-planner/solver-family/<comparison-id>/solver-family-comparison.json, and returns the selected certificate with score components.
        """
    }

    public static var promoteSymbolicPlannerSolverFamilySelectionHelpText: String {
        """
        Usage:
          xcircuite-flow promote-symbolic-planner-solver-family-selection --project-root <path> --run-id <id> [--comparison-id <id>] [--comparison-artifact-id <id>] [--comparison-path <path>] [--candidate-index <n>] [--allow-failing-validation] [--skip-verification] [--pretty]

        Promotes the selected solver-family validation certificate into canonical planning/candidate-plan.json, optionally re-promotes replay evidence, verifies the promoted candidate plan, writes planning/symbolic-planner/solver-family/<comparison-id>/solver-family-promotion.json, and returns the promotion artifact.
        """
    }

    public static var assessSymbolicPlannerSolverCorpusHelpText: String {
        """
        Usage:
          xcircuite-flow assess-symbolic-planner-solver-corpus --project-root <path> --suite-spec <path> [--pretty]
          xcircuite-flow assess-symbolic-planner-solver-corpus --project-root <path> --suite-id <id> --executable-path <path> [--tool-id <id>] [--arg <value> ...] [--timeout-seconds <seconds>] [--policy-id <id>] [--required-coverage-tag <tag> ...] [--case-coverage <case-id:tag[,tag]> ...] [--allow-missing-goal-coverage] [--require-optimality] [--max-solver-cost <number>] [--require-proof-validation] [--proof-checker-executable-path <path>] [--proof-checker-arg <value> ...] [--proof-checker-timeout-seconds <seconds>] [--proof-checker-working-directory-path <path>] [--case-proof <case-id:path> ...] --case <run-id:expected-action-ids> [--case <run-id:expected-action-ids> ...] [--pretty]

        Runs symbolic planner validation across multiple prepared run cases, writes per-run solver validation artifacts, writes .xcircuite/assessments/symbolic-planner/<suite-id>/solver-corpus-assessment-suite.json and solver-corpus-assessment.json, checks required coverage tags against passing cases, and returns aggregate domain assessment evidence. Tool qualification records are issued and validated only by ToolQualification.
        """
    }

    public static var symbolicPlannerFeatureMatrixHelpText: String {
        """
        Usage:
          xcircuite-flow symbolic-planner-feature-matrix [--pretty]

        Emits the symbolic planner feature matrix with implemented and planned coverage tags, required corpus trust tags, current evidence, and remaining work.
        """
    }

    public static var importSymbolicPlannerPlanHelpText: String {
        """
        Usage:
          xcircuite-flow import-symbolic-planner-plan --project-root <path> --run-id <id> [--problem-artifact-id <id>] [--problem-path <path>] [--pddl-export-artifact-id <id>] [--pddl-export-path <path>] [--solver-plan-artifact-id <id>] [--solver-plan-path <path>] [--pretty]

        Loads a PDDL-compatible solver plan and planning/symbolic-planner/pddl-export.json, maps PDDL action names back to typed candidate actions, writes planning/symbolic-planner/solver-plan.txt, and writes planning/candidate-plan.json for normal verification.
        """
    }

    public static var generateParameterCandidatesHelpText: String {
        """
        Usage:
          xcircuite-flow generate-parameter-candidates --project-root <path> --run-id <id> [--problem-artifact-id <id>] [--problem-path <path>] [--rejected-plans-artifact-id <id>] [--rejected-plans-path <path>] [--previous-parameter-candidates-artifact-id <id>] [--previous-parameter-candidates-path <path>] [--metric-threshold-profile-artifact-id <id>] [--metric-threshold-profile-path <path>] [--cost-calibration-artifact-id <id>] [--cost-calibration-path <path>] [--pareto-candidates-artifact-id <id>] [--pareto-candidates-path <path>] [--strategy <name>] [--max-candidates <count>] [--pretty]

        Loads planning/problem.json and writes planning/parameter-candidates.jsonl plus planning/parameter-candidate-search-trace.json with bounded numeric candidates, search provenance, adaptive-bounded-refinement ordering, feedback-aware-bounded-refinement learning from rejected plan history, and calibrated-feedback-aware-bounded-refinement ranking from CP7 threshold/cost/Pareto artifacts when available.
        """
    }

    public static var synthesizeParameterCandidatePlanHelpText: String {
        """
        Usage:
          xcircuite-flow synthesize-parameter-candidate-plan --project-root <path> --run-id <id> [--problem-artifact-id <id>] [--problem-path <path>] [--parameter-candidates-artifact-id <id>] [--parameter-candidates-path <path>] [--rejected-plans-artifact-id <id>] [--rejected-plans-path <path>] [--candidate-id <id>] [--rank <n>] [--strategy <name>] [--include-rejected-candidates] [--pretty]

        Loads planning/problem.json and planning/parameter-candidates.jsonl, selects a bounded parameter candidate, applies costModel feedback weighting terms, avoids rejected candidates recorded in planning/rejected-plans.jsonl unless explicitly included, and writes planning/candidate-plan.json plus planning/parameter-candidate-selection-trace.json.
        """
    }

    public static var verifyCandidatePlanHelpText: String {
        """
        Usage:
          xcircuite-flow verify-candidate-plan --project-root <path> --dispatch-request <path> --runtime-config <path> [--pretty]

        Loads one typed XcircuiteVerificationDispatchRequest that binds the exact
        candidate commit execution, commit receipt artifact, stage inputs, candidate
        revision, dependency graph digest, and FlowRuntime request. Every required
        verification stage is dispatched through the configured XcircuiteFlowRuntime.
        The command rejects stale or mismatched evidence and persists one immutable
        FlowCandidateEvidenceBinding artifact. It never invokes a verification engine
        directly and never falls back to schema-v1 workspace-file plan verification.
        """
    }

    public static var approveCandidatePlanRiskHelpText: String {
        """
        Usage:
          xcircuite-flow approve-candidate-plan-risk --project-root <path> --run-id <id> --approval-id <id> --reviewer <name> [--reviewer-kind agent|human|cli|system] [--decision approved|rejected] [--note <text>] [--pretty]

        Writes .xcircuite/runs/<run-id>/approvals/<approval-id>.json using the shared FlowApprovalRecord schema. Database-bound candidate verification, review, and promotion consume approvals only when they bind the exact retained candidate evidence.
        """
    }

    public static var executeCandidatePlanHelpText: String {
        """
        Usage:
          xcircuite-flow execute-candidate-plan --project-root <path> --run-id <id> (--candidate-plan-artifact-id <id> | --candidate-plan-path <path>) --runtime-config <path> [--database-host-config <path>] [--import-source-run-id <id>] [--physical-retention-intent <path>] [--actor <id>] [--pretty]

        Legacy workspace-file mutation is unavailable. Candidate execution requires
        a schema v2 plan and a database-bound host runtime that supplies the exact
        mount, authorization subject scope, and DesignDatabaseHandle. The runtime
        spec supplies the executable operation registry. A stage-then-import
        operation requires --import-source-run-id and resolves its unique
        succeeded stage result and every referenced artifact from that immutable
        terminal source run before compiling the database plan.
        Physical implementation mutations also require --physical-retention-intent.
        Its schema-v1 JSON supplies targetMountID, operationID, claimID, reason and
        evidenceDigest naming the retained candidate-plan bytes. The authenticated
        mount must grant retain and inspect-own-operation-outcome. After commit
        persistence, the exact receipt revision is retained; raw intent, request,
        typed outcome and action lineage are saved before shutdown. Physical output
        reports protectionStatus separately from mutation success. Rejected or
        unresolved retention remains unprotected and preserves the mutation evidence.
        An injected host executes and retains the mutation plan, reconciled commit
        outcome, exact import evidence, and run-action lineage; a standalone
        standalone process composes that host from --database-host-config. If neither
        a trusted library host nor that configuration is supplied, it fails with exit
        code 69 and does not mutate workspace design files.
        """
    }

    public static var runNumericRepairLoopHelpText: String {
        """
        Usage:
          xcircuite-flow run-numeric-repair-loop --project-root <path> --run-id <id> --edit-context-request <path> --runtime-config <path> (--source-netlist-artifact-id <id> | --source-netlist-path <path>) [--problem-artifact-id <id>] [--problem-path <path>] [--candidate-strategy <name>] [--max-candidates <count>] [--max-iterations <count>] [--max-verification-artifact-bytes <count>] [--actor <id>] [--database-host-config <path>] [--pretty]

        Resolves one authenticated mount and exact base revision from the schema-v1
        edit-context request. Each bounded candidate is compiled by the registered
        circuit mutation handler, submitted as an independent immutable database
        candidate, and verified through the configured FlowRuntime simulation and
        LVS stages. The command persists candidate plans, mutation plans, commit
        receipts, revision diffs, typed verification evidence or rejection, and a
        project-level loop record. It never updates a workspace netlist as canonical
        design state. A trusted injected host or --database-host-config is required.
        """
    }

    public static var generateImprovementArtifactsHelpText: String {
        """
        Usage:
          xcircuite-flow generate-improvement-artifacts --project-root <path> --run-id <id> [--problem-artifact-id <id>] [--problem-path <path>] [--numeric-repair-loop-artifact-id <id>] [--numeric-repair-loop-path <path>] [--generated-at <timestamp>] [--pretty]

        Loads planning/numeric-repair-loop.json and the planning problem when available, then writes CP7 metric threshold, cost calibration, Pareto candidate, and improvement-loop artifacts into the run manifest.
        """
    }

    public static var assessVerifiedImprovementCorpusHelpText: String {
        """
        Usage:
          xcircuite-flow assess-verified-improvement-corpus --project-root <path> --suite-spec <path> [--persist] [--pretty]

        Loads a verified improvement corpus suite, checks DRC/LVS/PEX/numeric loop outcomes against expected status, accepted/rejected results, diagnostics, failed gates, design diffs, and plan verification artifacts. With --persist, writes corpus-suite.json and corpus-report.json under .xcircuite/assessments/verified-improvement/<suite-id>/.
        """
    }

    public static var runSelectedSuggestedActionHelpText: String {
        """
        Usage:
          xcircuite-flow run-selected-suggested-action --project-root <path> --run-id <id> [--action-id <id>] [--database-host-config <path>]

        Loads the latest ready review.selectSuggestedAction record from actions.jsonl, verifies its run binding, projects the typed semantic operation into this project's xcircuite-flow invocation, and dispatches it through the typed CLI handler.
        """
    }
}
