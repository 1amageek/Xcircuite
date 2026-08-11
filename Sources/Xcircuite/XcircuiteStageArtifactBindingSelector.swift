import DesignFlowKernel

struct XcircuiteStageArtifactBindingSelector: Sendable {
    func validate(
        _ selector: XcircuiteFlowInputReference.StageArtifact
    ) throws(XcircuiteStageArtifactBindingSelectionError) {
        do {
            try FlowIdentifierValidator().validate(selector.stageID, kind: .stageID)
        } catch {
            throw .invalidStageID(selector.stageID)
        }
        if let artifactID = selector.artifactID {
            do {
                try FlowIdentifierValidator().validate(artifactID, kind: .artifactID)
            } catch {
                throw .invalidArtifactID(artifactID)
            }
        }
        if let pathSuffix = selector.pathSuffix {
            _ = try validatedPathComponents(pathSuffix)
        }
    }

    func select(
        _ selector: XcircuiteFlowInputReference.StageArtifact,
        from artifacts: [FlowArtifactBinding]
    ) throws(XcircuiteStageArtifactBindingSelectionError) -> FlowArtifactBinding {
        try validate(selector)
        let pathSuffixComponents: [String]?
        if let pathSuffix = selector.pathSuffix {
            pathSuffixComponents = try validatedPathComponents(pathSuffix)
        } else {
            pathSuffixComponents = nil
        }
        let matches = artifacts.filter { artifact in
            if let artifactID = selector.artifactID,
               artifact.artifactID != artifactID {
                return false
            }
            if let kind = selector.kind, artifact.kind != kind {
                return false
            }
            if let format = selector.format, artifact.format != format {
                return false
            }
            if let pathSuffixComponents,
               !path(artifact.path, endsWith: pathSuffixComponents) {
                return false
            }
            return true
        }
        guard let match = matches.first else {
            throw .artifactNotFound(stageID: selector.stageID)
        }
        guard matches.count == 1 else {
            throw .artifactAmbiguous(
                stageID: selector.stageID,
                matchCount: matches.count
            )
        }
        return match
    }

    private func validatedPathComponents(
        _ path: String
    ) throws(XcircuiteStageArtifactBindingSelectionError) -> [String] {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.hasPrefix("~") else {
            throw .invalidPathSuffix(path)
        }
        let components = path.split(
            separator: "/",
            omittingEmptySubsequences: false
        ).map(String.init)
        guard !components.contains(where: { $0.isEmpty || $0 == ".." }) else {
            throw .invalidPathSuffix(path)
        }
        return components
    }

    private func path(
        _ path: String,
        endsWith suffixComponents: [String]
    ) -> Bool {
        let components = path.split(
            separator: "/",
            omittingEmptySubsequences: false
        ).map(String.init)
        guard components.count >= suffixComponents.count else {
            return false
        }
        return Array(components.suffix(suffixComponents.count))
            == suffixComponents
    }
}
