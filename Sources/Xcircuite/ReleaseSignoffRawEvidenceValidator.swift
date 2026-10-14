import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import DRCEngine
import Foundation
import LVSEngine
import PEXEngine
import TimingCore
import ToolQualification

struct ReleaseSignoffRawEvidenceValidator: Sendable {
    func validateTiming(
        provenance: ExecutionProvenance,
        resultArtifacts: [ArtifactReference],
        qualificationScope: ToolQualificationScope,
        rawEvidence: [FlowArtifactBinding],
        reading artifacts: any FlowArtifactPersisting
    ) async throws {
        try requireQualifiedProducer(
            provenance.producer,
            qualificationScope: qualificationScope
        )
        guard provenance.invocation != nil,
              provenance.environment != nil,
              !resultArtifacts.isEmpty,
              Set(resultArtifacts).count == resultArtifacts.count,
              Set(resultArtifacts) == Set(rawEvidence.map(\.reference)) else {
            throw violation("timing raw evidence must exactly match the canonical result artifacts")
        }
        try validateProducerBoundArtifacts(rawEvidence, producer: provenance.producer)
        for artifact in rawEvidence {
            _ = try await artifacts.loadArtifactContent(for: artifact)
        }
    }

    func validatePEX(
        _ result: PEXRunResult,
        request: PEXRunRequest,
        qualificationScope: ToolQualificationScope,
        qualifiedProcessProfile: FlowArtifactBinding?,
        qualifiedRuleDeck: FlowArtifactBinding?,
        manifestArtifact: FlowArtifactBinding?,
        rawEvidence: [FlowArtifactBinding],
        reading artifacts: any FlowArtifactPersisting
    ) async throws {
        let producer = result.provenance.producer
        try requireQualifiedProducer(producer, qualificationScope: qualificationScope)
        guard result.status == .success,
              result.artifactManifest.version == PEXArtifactManifest.currentVersion,
              result.artifactManifest.status == .success,
              result.artifactManifest.provenance == result.provenance,
              result.artifactManifest.runID == result.runID,
              result.artifactManifest.requestHash == result.requestHash,
              let manifestArtifact,
              rawEvidence.contains(manifestArtifact) else {
            throw violation("PEX raw evidence requires a successful canonical manifest")
        }
        let retainedManifest = try await retainedArtifact(
            manifestArtifact,
            matching: result.manifestURL,
            producer: producer,
            reading: artifacts
        )
        guard try PEXArtifactStore.encodeManifest(result.artifactManifest) == retainedManifest.data else {
            throw violation("retained PEX manifest does not equal the canonical persisted result manifest")
        }
        let expectedArtifacts = Set(result.artifacts + [manifestArtifact.reference])
        guard Set(rawEvidence).count == rawEvidence.count,
              Set(rawEvidence.map(\.reference)) == expectedArtifacts,
              Set(result.artifactManifest.artifacts.map(\.id)).count == result.artifactManifest.artifacts.count else {
            throw violation("PEX raw evidence does not exactly cover the canonical manifest artifacts")
        }
        let records = result.artifactManifest.artifacts.filter { $0.reference != nil }
        for record in records {
            guard rawEvidence.contains(where: {
                $0.reference == record.reference && $0.producer == record.producer
            }), record.descriptor.role != .output || record.producer == producer else {
                throw violation("PEX raw evidence must preserve each manifest reference and its actual producer")
            }
        }
        guard rawEvidence.allSatisfy({ binding in
            binding == manifestArtifact || records.contains {
                $0.reference == binding.reference && $0.producer == binding.producer
            }
        }) else {
            throw violation("PEX raw evidence contains a producer absent from its canonical manifest record")
        }
        let numericalReferences = Set(records.filter {
            $0.matches(kind: .parasiticIR)
                || ($0.matches(kind: .processEvidence)
                    && $0.relativePath.segments.last == NativePEXTopologyEvidence.artifactFileName)
        }.compactMap(\.reference))
        var retained: [ArtifactReference: Data] = [:]
        for artifact in rawEvidence {
            let data = try await artifacts.loadArtifactContent(for: artifact)
            if request.backendSelection.backendID == "native", numericalReferences.contains(artifact.reference) {
                retained[artifact.reference] = data
            }
        }
        if request.backendSelection.backendID == "native" {
            try await validateNativePEXQualification(
                result, request: request, scope: qualificationScope,
                qualifiedProcessProfile: qualifiedProcessProfile, qualifiedRuleDeck: qualifiedRuleDeck,
                retained: retained, reading: artifacts
            )
        }
    }

    private func validateNativePEXQualification(
        _ result: PEXRunResult,
        request: PEXRunRequest,
        scope: ToolQualificationScope,
        qualifiedProcessProfile: FlowArtifactBinding?,
        qualifiedRuleDeck: FlowArtifactBinding?,
        retained: [ArtifactReference: Data],
        reading artifacts: any FlowArtifactPersisting
    ) async throws {
        guard let profile = request.processProfile,
              profile.profileID == scope.processProfileID,
              profile.requiredViewPaths[PEXProcessProfileReference.qualificationProfileViewRole] != nil,
              let qualifiedProcessProfile,
              qualifiedProcessProfile.digest.algorithm == .sha256,
              qualifiedProcessProfile.digest.hexadecimalValue == scope.processProfileDigest else {
            throw violation("native PEX qualification requires the exact process profile identity and reserved source view")
        }
        _ = try await artifacts.loadArtifactContent(for: qualifiedProcessProfile)
        let resolver = PEXArtifactResolver(
            manifestURL: result.manifestURL,
            runDirectory: result.manifestURL.deletingLastPathComponent(),
            manifest: result.artifactManifest
        )
        let profileRecord: PEXArtifactRecord
        do {
            profileRecord = try resolver.processProfileInputRecord(
                for: .requiredView(PEXProcessProfileReference.qualificationProfileViewRole)
            )
        } catch {
            throw violation("native PEX qualification requires exactly one captured process profile source view")
        }
        guard profileRecord.matches(kind: .processProfileViewInput),
              let profileReference = profileRecord.reference,
              profileReference.id == qualifiedProcessProfile.reference.id else {
            throw violation("native PEX captured process profile does not match the qualified source bytes")
        }
        guard let qualifiedRuleDeck,
              qualifiedRuleDeck.digest.algorithm == .sha256,
              qualifiedRuleDeck.digest.hexadecimalValue == scope.deckDigest else {
            throw violation("native PEX qualification requires its exact retained rule-deck catalog")
        }
        let catalogBytes = try await artifacts.loadArtifactContent(for: qualifiedRuleDeck)
        let catalog = try decode(TechnologyIR.self, from: catalogBytes)
        guard let nativeInput = request.nativeInput else {
            throw violation("native PEX qualification requires declared calibration identities")
        }
        guard result.artifactManifest.backendID == request.backendSelection.backendID else {
            throw violation("native PEX manifest backend does not match the retained request")
        }
        let requestedIDs = Set(request.corners.map(\.id))
        guard !requestedIDs.isEmpty, requestedIDs.count == request.corners.count,
              result.cornerResults.count == request.corners.count,
              Set(result.cornerResults.map(\.cornerID)) == requestedIDs else {
            throw violation("native PEX qualification requires exactly the requested completed corners")
        }
        var modelCalibrationIDs = Set<ArtifactID>()
        for corner in request.corners {
            guard let completed = result.cornerResults.first(where: { $0.cornerID == corner.id }),
                  completed.status == .success, let ir = completed.ir, ir.cornerID == corner.id else {
                throw violation("native PEX qualification requires a successful canonical IR for every corner")
            }
            let irRecords = resolver.records(kind: .parasiticIR, cornerID: corner.id, availability: .available)
            guard irRecords.count == 1, let irReference = irRecords.first?.reference,
                  let irBytes = retained[irReference],
                  try decode(ParasiticIR.self, from: irBytes) == ir else {
                throw violation("native PEX canonical IR does not equal its retained per-corner output")
            }
            let topologyRecords = resolver.records(kind: .processEvidence, cornerID: corner.id, availability: .available)
                .filter { $0.relativePath.segments.last == NativePEXTopologyEvidence.artifactFileName }
            guard topologyRecords.count == 1, let record = topologyRecords.first,
                  record.stage == .backendExecution,
                  record.producer == result.provenance.producer,
                  let reference = record.reference, let bytes = retained[reference] else {
                throw violation("native PEX qualification requires exactly one retained topology record per corner")
            }
            let topology = try decode(NativePEXTopologyEvidence.self, from: bytes)
            guard topology.executionIdentity.producer == result.provenance.producer,
                  result.artifactManifest.backendExecutions.contains(topology.executionIdentity),
                  topology.executionIdentity.invocation == result.provenance.invocation,
                  topology.executionIdentity.environment == result.provenance.environment,
                  topology.image.digest == topology.executionIdentity.binaryDigest,
                  topology.image.digest.hexadecimalValue == scope.binaryDigest else {
                throw violation("native PEX topology execution identity does not match canonical provenance")
            }
            guard topology.model.cornerID == corner.id,
                  topology.model.law.rawValue == scope.algorithmVersion,
                  ir.metadata["nativeLaw"] == topology.model.law.rawValue else {
                throw violation("native PEX executed law does not match the qualified algorithm and canonical IR")
            }
            do {
                let qualifiedModel = try catalog.electricalModel(for: corner)
                try topology.model.validate(in: catalog)
                guard try qualifiedModel.domainDigest() == topology.model.domainDigest() else {
                    throw violation("native PEX executed model is absent from the qualified rule-deck catalog")
                }
            } catch let error as ReleaseSignoffEvidenceAssemblyError {
                throw error
            } catch {
                throw violation("native PEX qualified rule-deck catalog cannot admit the executed corner model")
            }
            modelCalibrationIDs.formUnion(topology.model.calibrationArtifacts)
        }
        let declaredIDs = nativeInput.calibrations.map(\.artifactID)
        let captured = resolver.records(kind: .calibrationInput, availability: .available)
        let capturedIDs = captured.compactMap { $0.reference?.id }
        guard Set(declaredIDs).count == declaredIDs.count,
              capturedIDs.count == captured.count,
              Set(capturedIDs).count == capturedIDs.count,
              Set(declaredIDs) == Set(capturedIDs),
              modelCalibrationIDs.isSubset(of: Set(capturedIDs)) else {
            throw violation("native PEX model calibration identities do not exactly match declared and captured inputs")
        }
    }

    func validateDRC(
        _ execution: DRCExecutionResult,
        qualificationScope: ToolQualificationScope,
        manifestArtifact: FlowArtifactBinding?,
        reportArtifact: FlowArtifactBinding?,
        rawEvidence: [FlowArtifactBinding],
        reading artifacts: any FlowArtifactPersisting
    ) async throws {
        let producer = execution.provenance.producer
        try validateProducerBoundArtifacts(rawEvidence, producer: producer)
        guard let manifestURL = execution.artifactManifestURL,
              let reportURL = execution.reportURL,
              let manifestArtifact,
              let reportArtifact,
              rawEvidence.contains(manifestArtifact),
              rawEvidence.contains(reportArtifact) else {
            throw violation("DRC release evidence requires raw report and manifest URLs")
        }
        let retainedManifest = try await retainedArtifact(
            manifestArtifact,
            matching: manifestURL,
            producer: producer,
            reading: artifacts
        )
        let manifest = try decode(DRCArtifactManifest.self, from: retainedManifest.data)
        guard manifest.schemaVersion == DRCArtifactManifest.currentSchemaVersion,
              manifest.producer == producer,
              manifest.backendID == execution.result.backendID,
              manifest.backendIdentity == execution.result.backendIdentity,
              manifest.toolName == execution.result.toolName,
              manifest.completed == execution.result.completed,
              manifest.passed == execution.result.passed,
              manifest.verdict == execution.result.verdict,
              manifest.completed,
              manifest.passed,
              manifest.verdict == .passed,
              manifest.runID == execution.artifactRunID,
              manifest.runID != nil,
              manifest.requestSHA256 != nil,
              manifest.requestEnvironmentSHA256 != nil,
              manifest.artifactRootSHA256 != nil else {
            throw violation("DRC manifest identity, commitments, or release verdict do not match the canonical result")
        }
        try requireQualifiedProducer(producer, qualificationScope: qualificationScope)
        try validateManifestRecord(
            id: "manifest",
            path: manifestURL,
            records: manifest.outputs,
            manifestBinding: retainedManifest.binding
        )
        try await validateOutputCoverage(
            manifest.outputs,
            required: [("report", .report)],
            reportURL: reportURL,
            reportArtifact: reportArtifact,
            artifacts: rawEvidence,
            producer: producer,
            reading: artifacts
        )
        try validateDRCInputCoverage(
            manifest.inputs,
            provenanceInputs: execution.provenance.inputs
        )

        let onDiskData = try readOnDiskArtifact(manifestURL)
        guard onDiskData == retainedManifest.data else {
            throw violation("retained DRC manifest differs from the engine manifest on disk")
        }
        let issues = try DRCArtifactManifestVerifier().verify(
            manifestURL: manifestURL,
            requireSignature: execution.request.options.requireSignedArtifacts,
            trustedPublicKey: execution.request.options.trustedArtifactPublicKey
        )
        guard issues.isEmpty else {
            throw violation(
                "DRC manifest integrity verification failed: "
                    + issues.map(\.code).sorted().joined(separator: ", ")
            )
        }
    }

    func validateLVS(
        _ execution: LVSExecutionResult,
        qualificationScope: ToolQualificationScope,
        manifestArtifact: FlowArtifactBinding?,
        reportArtifact: FlowArtifactBinding?,
        rawEvidence: [FlowArtifactBinding],
        reading artifacts: any FlowArtifactPersisting
    ) async throws {
        let producer = execution.provenance.producer
        try validateProducerBoundArtifacts(rawEvidence, producer: producer)
        guard let manifestURL = execution.artifactManifestURL,
              let reportURL = execution.reportURL,
              let manifestArtifact,
              let reportArtifact,
              rawEvidence.contains(manifestArtifact),
              rawEvidence.contains(reportArtifact) else {
            throw violation("LVS release evidence requires raw report and manifest URLs")
        }
        let retainedManifest = try await retainedArtifact(
            manifestArtifact,
            matching: manifestURL,
            producer: producer,
            reading: artifacts
        )
        let manifest = try decode(LVSArtifactManifest.self, from: retainedManifest.data)
        let normalizedDigest = try LVSNormalizedResultDigester().digest(execution)
        guard manifest.schemaVersion == LVSArtifactManifest.currentSchemaVersion,
              manifest.producer == producer,
              manifest.backendID == execution.result.backendID,
              manifest.toolName == execution.result.toolName,
              manifest.executionStatus == execution.result.executionStatus,
              manifest.verdict == execution.result.verdict,
              manifest.readiness == execution.result.readiness,
              manifest.blockingReasons == execution.result.blockingReasons,
              manifest.executionStatus == .completed,
              manifest.verdict == .match,
              manifest.readiness == .ready,
              manifest.blockingReasons.isEmpty,
              manifest.normalizedResultDigest?.caseInsensitiveCompare(normalizedDigest) == .orderedSame else {
            throw violation("LVS manifest identity, normalized result, or release verdict do not match the canonical result")
        }
        try requireQualifiedProducer(producer, qualificationScope: qualificationScope)
        try validateLVSImplementationIdentity(
            manifest.implementationIdentity,
            request: execution.request,
            producer: producer,
            qualificationScope: qualificationScope
        )
        guard manifest.outputs.allSatisfy({
            $0.sourceReference == nil && $0.derivedReference == nil
        }) else {
            throw violation("LVS output manifest records must not claim input or derived artifact identities")
        }
        try validateManifestRecord(
            id: "manifest",
            path: manifestURL,
            records: manifest.outputs,
            manifestBinding: retainedManifest.binding
        )
        try await validateOutputCoverage(
            manifest.outputs,
            required: [("report", .report)],
            reportURL: reportURL,
            reportArtifact: reportArtifact,
            artifacts: rawEvidence,
            producer: producer,
            reading: artifacts
        )
        try validateLVSInputCoverage(
            manifest.inputs,
            provenanceInputs: execution.provenance.inputs,
            allowsDerivedLayoutNetlist: execution.request.layoutGDSURL != nil
        )
        let onDiskData = try readOnDiskArtifact(manifestURL)
        guard onDiskData == retainedManifest.data else {
            throw violation("retained LVS manifest differs from the engine manifest on disk")
        }
        try validateManifestFiles(
            manifest.inputs + manifest.outputs,
            relativeTo: manifestURL.deletingLastPathComponent()
        )
    }

    private func validateProducerBoundArtifacts(
        _ references: [FlowArtifactBinding],
        producer: ProducerIdentity
    ) throws {
        guard !references.isEmpty,
              Set(references).count == references.count,
              references.allSatisfy({ $0.producer == producer }) else {
            throw violation("raw signoff artifacts must be unique and retain the execution producer")
        }
    }

    private func retainedArtifact(
        _ binding: FlowArtifactBinding,
        matching url: URL,
        producer: ProducerIdentity,
        reading artifacts: any FlowArtifactPersisting
    ) async throws -> (binding: FlowArtifactBinding, data: Data) {
        guard binding.producer == producer,
              binding.reference.digest.algorithm == .sha256,
              binding.reference.byteCount > 0 else {
            throw violation("raw artifact \(url.lastPathComponent) has an invalid retained reference")
        }
        let data = try await artifacts.loadArtifactContent(for: binding)
        let sourceData = try readOnDiskArtifact(url)
        guard data == sourceData,
              binding.reference.byteCount == UInt64(data.count),
              try SHA256ContentDigester().digest(data: data) == binding.reference.digest else {
            throw violation("raw artifact \(url.lastPathComponent) does not match its explicit retained reference")
        }
        return (binding, data)
    }

    private func validateManifestRecord<Record>(
        id: String,
        path: URL,
        records: [Record],
        manifestBinding: FlowArtifactBinding
    ) throws where Record: RawManifestRecord {
        let matches = records.filter { $0.recordID == id && $0.isManifest }
        let recordedURL = try matches.first.map {
            try containedManifestURL(
                $0.recordPath,
                relativeTo: path.deletingLastPathComponent()
            )
        }
        guard matches.count == 1, let record = matches.first,
              record.byteCountValue == nil,
              record.sha256Value == nil,
              recordedURL?.standardizedFileURL == path.standardizedFileURL,
              manifestBinding.role == .output,
              manifestBinding.kind == .report,
              manifestBinding.format == .json else {
            throw violation("manifest must contain one unhashed self record bound to the retained manifest")
        }
    }

    private func validateOutputCoverage<Record>(
        _ records: [Record],
        required: [(String, Record.KindValue)],
        reportURL: URL,
        reportArtifact: FlowArtifactBinding,
        artifacts: [FlowArtifactBinding],
        producer: ProducerIdentity,
        reading persistence: any FlowArtifactPersisting
    ) async throws where Record: RawManifestRecord {
        guard Set(records.map(\.recordID)).count == records.count else {
            throw violation("raw artifact manifest contains duplicate output record IDs")
        }
        for requirement in required {
            let matches = records.filter {
                $0.recordID == requirement.0 && $0.kindValue == requirement.1
            }
            let recordedReportURL = try matches.first.map {
                try containedManifestURL(
                    $0.recordPath,
                    relativeTo: reportURL.deletingLastPathComponent()
                )
            }
            guard matches.count == 1, let record = matches.first,
                  recordedReportURL?.standardizedFileURL == reportURL.standardizedFileURL,
                  record.sha256Value?.caseInsensitiveCompare(
                      reportArtifact.reference.digest.hexadecimalValue
                  ) == .orderedSame,
                  record.byteCountValue == Int(reportArtifact.reference.byteCount),
                  (record.byteCountValue ?? 0) > 0 else {
                throw violation("raw artifact manifest is missing required output \(requirement.0)")
            }
        }
        _ = try await retainedArtifact(
            reportArtifact,
            matching: reportURL,
            producer: producer,
            reading: persistence
        )
        for record in records where !record.isManifest {
            guard let count = record.byteCountValue,
                  count >= 0,
                  let sha256 = record.sha256Value,
                  isSHA256(sha256) else {
                throw violation("manifest output \(record.recordID) has incomplete integrity identity")
            }
            let matches = artifacts.filter {
                $0.producer == producer
                    && $0.reference.digest.algorithm == .sha256
                    && $0.reference.digest.hexadecimalValue.caseInsensitiveCompare(sha256) == .orderedSame
                    && $0.reference.byteCount == UInt64(count)
            }
            guard matches.count == 1, let reference = matches.first else {
                throw violation("manifest output \(record.recordID) is not uniquely retained in release evidence")
            }
            _ = try await persistence.loadArtifactContent(for: reference)
        }
    }

    func validateDRCInputCoverage(
        _ records: [DRCArtifactRecord],
        provenanceInputs: [ArtifactReference]
    ) throws {
        guard Set(records.map(\.id)).count == records.count else {
            throw violation("DRC manifest contains duplicate input record IDs")
        }
        let references = try records.map { record -> ArtifactReference in
            guard let reference = record.sourceReference,
                  reference.descriptor.role == .input,
                  drcSourceKind(for: record.kind) == reference.descriptor.kind,
                  recordMatchesReference(record, reference: reference) else {
                throw violation("DRC manifest input \(record.id) does not retain its exact source artifact identity")
            }
            return reference
        }
        guard Set(references).count == references.count,
              Set(provenanceInputs).count == provenanceInputs.count,
              Set(references) == Set(provenanceInputs) else {
            throw violation("DRC manifest inputs do not exactly cover execution provenance inputs")
        }
    }

    func validateLVSInputCoverage(
        _ records: [LVSArtifactRecord],
        provenanceInputs: [ArtifactReference],
        allowsDerivedLayoutNetlist: Bool
    ) throws {
        guard Set(records.map(\.id)).count == records.count else {
            throw violation("LVS manifest contains duplicate input record IDs")
        }
        let references = try records.map { record -> ArtifactReference in
            switch (record.sourceReference, record.derivedReference) {
            case let (.some(source), .none):
                guard source.descriptor.role == .input,
                      lvsSourceKind(for: record.kind) == source.descriptor.kind,
                      recordMatchesReference(record, reference: source) else {
                    throw violation("LVS manifest input \(record.id) does not retain its exact source artifact identity")
                }
                return source
            case let (.none, .some(derived)):
                guard allowsDerivedLayoutNetlist,
                      record.kind == .layoutNetlist,
                      derived.descriptor.role == .output,
                      derived.descriptor.kind == .netlist,
                      recordMatchesReference(record, reference: derived) else {
                    throw violation("LVS manifest input \(record.id) has an invalid derived layout-netlist identity")
                }
                return derived
            case (.some(_), .some(_)), (.none, .none):
                throw violation("LVS manifest input \(record.id) must identify exactly one source or derived artifact")
            }
        }
        guard Set(references).count == references.count,
              Set(provenanceInputs).count == provenanceInputs.count,
              Set(references) == Set(provenanceInputs) else {
            throw violation("LVS manifest inputs do not exactly cover execution provenance inputs")
        }
    }

    private func recordMatchesReference(
        _ record: DRCArtifactRecord,
        reference: ArtifactReference
    ) -> Bool {
        guard let byteCount = record.byteCount,
              byteCount >= 0,
              let sha256 = record.sha256 else {
            return false
        }
        return reference.digest.algorithm == .sha256
            && reference.digest.hexadecimalValue.caseInsensitiveCompare(sha256) == .orderedSame
            && reference.byteCount == UInt64(byteCount)
    }

    private func recordMatchesReference(
        _ record: LVSArtifactRecord,
        reference: ArtifactReference
    ) -> Bool {
        guard let byteCount = record.byteCount,
              byteCount >= 0,
              let sha256 = record.sha256 else {
            return false
        }
        return reference.digest.algorithm == .sha256
            && reference.digest.hexadecimalValue.caseInsensitiveCompare(sha256) == .orderedSame
            && reference.byteCount == UInt64(byteCount)
    }

    private func drcSourceKind(for kind: DRCArtifactRecord.Kind) -> ArtifactKind? {
        switch kind {
        case .layout: .layout
        case .technology: .technology
        case .waiver: .constraint
        case .report, .log, .manifest: nil
        }
    }

    private func lvsSourceKind(for kind: LVSArtifactRecord.Kind) -> ArtifactKind? {
        switch kind {
        case .layout: .layout
        case .layoutNetlist, .schematicNetlist, .sourceDependency: .netlist
        case .technology, .extractionProfile: .technology
        case .extractionDeck: .ruleDeck
        case .waiver, .modelEquivalence, .terminalEquivalence, .devicePolicy: .constraint
        case .report, .log, .manifest, .correspondence, .extractionReport, .transformLedger: nil
        }
    }

    private func validateLVSImplementationIdentity(
        _ identity: LVSImplementationIdentity?,
        request: LVSRequest,
        producer: ProducerIdentity,
        qualificationScope: ToolQualificationScope
    ) throws {
        let requiresIdentity = request.processProfileID != nil || request.extractionDeckURL != nil
        guard !requiresIdentity || identity != nil else {
            throw violation("LVS process-aware release evidence requires implementation identity")
        }
        guard let identity else {
            return
        }
        guard identity.isComplete,
              identity.implementationID == producer.identifier,
              identity.binaryDigest.caseInsensitiveCompare(producer.build ?? "") == .orderedSame,
              identity.algorithmVersion == qualificationScope.algorithmVersion,
              identity.processProfileID == qualificationScope.processProfileID,
              identity.deckDigest.caseInsensitiveCompare(qualificationScope.deckDigest) == .orderedSame else {
            throw violation("LVS implementation identity does not match execution and qualification scope")
        }
    }

    private func requireQualifiedProducer(
        _ producer: ProducerIdentity,
        qualificationScope: ToolQualificationScope
    ) throws {
        guard producer.identifier == qualificationScope.implementationID,
              producer.version == qualificationScope.toolVersion,
              producer.build?.caseInsensitiveCompare(qualificationScope.binaryDigest) == .orderedSame else {
            throw violation("raw evidence producer does not match the qualified implementation")
        }
    }

    private func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw violation("could not decode raw \(String(describing: type)): \(error.localizedDescription)")
        }
    }

    private func readOnDiskArtifact(_ url: URL) throws -> Data {
        do {
            return try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            throw violation("could not re-read raw artifact \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    private func isSHA256(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { byte in
            (byte >= 48 && byte <= 57)
                || (byte >= 65 && byte <= 70)
                || (byte >= 97 && byte <= 102)
        }
    }

    private func validateManifestFiles<Record>(
        _ records: [Record],
        relativeTo baseDirectory: URL
    ) throws where Record: RawManifestRecord {
        var recordIDs = Set<String>()
        for record in records {
            guard recordIDs.insert(record.recordID).inserted else {
                throw violation("raw artifact manifest contains duplicate record ID \(record.recordID)")
            }
            guard !record.recordPath.isEmpty else {
                throw violation("raw artifact manifest contains an empty path")
            }
            if record.isManifest {
                guard record.recordID == "manifest",
                      record.byteCountValue == nil,
                      record.sha256Value == nil else {
                    throw violation("raw artifact manifest self record is invalid")
                }
                continue
            }
            guard let byteCount = record.byteCountValue,
                  byteCount >= 0,
                  let sha256 = record.sha256Value,
                  isSHA256(sha256) else {
                throw violation("manifest record \(record.recordID) has incomplete integrity identity")
            }
            let url = try containedManifestURL(record.recordPath, relativeTo: baseDirectory)
            let data = try readOnDiskArtifact(url)
            guard data.count == byteCount,
                  try SHA256ContentDigester().digest(data: data).hexadecimalValue
                    .caseInsensitiveCompare(sha256) == .orderedSame else {
                throw violation("manifest record \(record.recordID) failed on-disk integrity verification")
            }
        }
    }

    private func containedManifestURL(_ path: String, relativeTo baseDirectory: URL) throws -> URL {
        guard !path.hasPrefix("/"),
              !path.split(separator: "/", omittingEmptySubsequences: false).contains("..") else {
            throw violation("manifest artifact path escapes its run directory: \(path)")
        }
        let resolvedBase = baseDirectory.resolvingSymlinksInPath().standardizedFileURL
        let candidate = baseDirectory.appending(path: path).standardizedFileURL
        let resolvedCandidate = candidate.resolvingSymlinksInPath().standardizedFileURL
        let basePath = resolvedBase.path(percentEncoded: false)
        let candidatePath = resolvedCandidate.path(percentEncoded: false)
        guard candidatePath.hasPrefix(basePath + "/") else {
            throw violation("manifest artifact path escapes its run directory: \(path)")
        }
        return resolvedCandidate
    }

    private func violation(_ message: String) -> ReleaseSignoffEvidenceAssemblyError {
        .resultContractViolation(message)
    }
}

private protocol RawManifestRecord {
    associatedtype KindValue: Equatable

    var recordID: String { get }
    var recordPath: String { get }
    var byteCountValue: Int? { get }
    var sha256Value: String? { get }
    var kindValue: KindValue { get }
    var isManifest: Bool { get }
}

extension DRCArtifactRecord: RawManifestRecord {
    fileprivate var recordID: String { id }
    fileprivate var recordPath: String { path }
    fileprivate var byteCountValue: Int? { byteCount }
    fileprivate var sha256Value: String? { sha256 }
    fileprivate var kindValue: Kind { kind }
    fileprivate var isManifest: Bool { kind == .manifest }
}

extension LVSArtifactRecord: RawManifestRecord {
    fileprivate var recordID: String { id }
    fileprivate var recordPath: String { path }
    fileprivate var byteCountValue: Int? { byteCount }
    fileprivate var sha256Value: String? { sha256 }
    fileprivate var kindValue: Kind { kind }
    fileprivate var isManifest: Bool { kind == .manifest }
}
