struct WaveformCSVGridAligner: Sendable {
    func align(
        reference: WaveformCSV,
        candidate: WaveformCSV,
        sweepTolerance: Double
    ) -> WaveformCSVGridAlignment {
        guard isMonotonic(reference.sweepValues), isMonotonic(candidate.sweepValues) else {
            return WaveformCSVGridAlignment(
                points: [],
                usesInterpolation: false,
                diagnostics: ["Sweep values must be monotonic."]
            )
        }

        if reference.sweepValues == candidate.sweepValues {
            let points = reference.sweepValues.indices.map {
                WaveformCSVAlignedPoint(
                    referenceIndex: $0,
                    candidateLowerIndex: $0,
                    candidateUpperIndex: $0,
                    candidateFraction: 0
                )
            }
            return WaveformCSVGridAlignment(points: points, usesInterpolation: false, diagnostics: [])
        }

        guard let firstCandidate = candidate.sweepValues.first,
              let lastCandidate = candidate.sweepValues.last else {
            return WaveformCSVGridAlignment(
                points: [],
                usesInterpolation: false,
                diagnostics: ["Candidate sweep is empty."]
            )
        }
        guard candidate.sweepValues.count >= 2, firstCandidate < lastCandidate else {
            return WaveformCSVGridAlignment(
                points: [],
                usesInterpolation: false,
                diagnostics: ["Candidate sweep has insufficient increasing points for grid alignment."]
            )
        }

        let overlaps = (reference.sweepValues.last ?? firstCandidate) > firstCandidate
            && (reference.sweepValues.first ?? lastCandidate) < lastCandidate
        var points: [WaveformCSVAlignedPoint] = []
        points.reserveCapacity(reference.pointCount)
        var candidateIndex = 0
        var skippedBeforeCandidateRange = 0
        var skippedAfterCandidateRange = 0
        for (referenceIndex, referenceSweep) in reference.sweepValues.enumerated() {
            if referenceSweep < firstCandidate {
                guard overlaps, referenceIndex == 0, referenceSweep.nextUp == firstCandidate,
                      firstCandidate - referenceSweep <= sweepTolerance else {
                    skippedBeforeCandidateRange += 1
                    continue
                }
            }
            if referenceSweep > lastCandidate {
                guard overlaps, referenceIndex == reference.pointCount - 1, referenceSweep.nextDown == lastCandidate,
                      referenceSweep - lastCandidate <= sweepTolerance else {
                    skippedAfterCandidateRange += 1
                    continue
                }
            }
            let target = max(firstCandidate, min(lastCandidate, referenceSweep))
            while candidate.sweepValues[candidateIndex] < target {
                candidateIndex += 1
            }
            let upperSweep = candidate.sweepValues[candidateIndex]
            let lowerIndex = target == upperSweep ? candidateIndex : candidateIndex - 1
            let lowerSweep = candidate.sweepValues[lowerIndex]
            let fraction: Double
            if lowerIndex == candidateIndex {
                fraction = 0
            } else {
                let width = upperSweep - lowerSweep
                fraction = width.isFinite
                    ? (target - lowerSweep) / width
                    : (target / 2 - lowerSweep / 2) / (upperSweep / 2 - lowerSweep / 2)
            }
            points.append(
                WaveformCSVAlignedPoint(
                    referenceIndex: referenceIndex,
                    candidateLowerIndex: lowerIndex,
                    candidateUpperIndex: candidateIndex,
                    candidateFraction: fraction
                )
            )
        }

        var diagnostics: [String] = points.isEmpty ? ["No overlapping sweep range."] : []
        let skippedPointCount = skippedBeforeCandidateRange + skippedAfterCandidateRange
        if skippedPointCount > 0 {
            diagnostics.append(
                "Candidate sweep does not cover \(skippedPointCount) reference point(s) outside its range: before=\(skippedBeforeCandidateRange), after=\(skippedAfterCandidateRange)."
            )
        }

        return WaveformCSVGridAlignment(
            points: points,
            usesInterpolation: true,
            diagnostics: diagnostics
        )
    }

    private func isMonotonic(_ values: [Double]) -> Bool {
        guard values.count >= 2 else { return true }
        for index in 1..<values.count where values[index] < values[index - 1] {
            return false
        }
        return true
    }
}
