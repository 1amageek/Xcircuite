import DesignFlowKernel

extension XcircuiteWorkspaceStore {
    /// Updates the canonical top-design identity while preserving the project identifier and display name.
    public func updateTopDesignName(_ topDesignName: String) throws {
        try updateProjectManifest { manifest in
            manifest.identity = FlowProjectIdentity(
                projectID: manifest.identity.projectID,
                displayName: manifest.identity.displayName,
                topDesignName: topDesignName
            )
        }
    }
}
