import Testing
import Xcircuite

@Suite("Waveform comparison grid", .timeLimit(.minutes(1)))
struct WaveformCSVGridAlignerTests {
    private let reference = "time,V(out)\n0,0\n1e-13,1\n2e-13,2"
    private let shifted = "time,V(out)\n0,0\n1.5e-13,1\n2e-13,2"

    @Test func sameLineOnDifferentGridsAndHiddenChange() throws {
        let linear = "time,V(out)\n0,0\n1.5e-13,1.5\n2e-13,2"
        for candidate in [linear, shifted] {
            let golden = try SimulationGoldenComparisonService().compare(
                goldenCSV: reference, candidateCSV: candidate, options: .init(maxAbsoluteDelta: 0.01)
            )
            let layout = try PostLayoutComparisonService().compare(
                preLayoutCSV: reference, postLayoutCSV: candidate, options: .init(maxAbsoluteDelta: 0.01)
            )
            let expected = candidate == linear ? 0 : 1.0 / 3
            #expect(golden.usesInterpolation)
            #expect(golden.comparedPointCount == 3)
            #expect(layout.comparedPointCount == 3)
            #expect(abs(golden.maxAbsoluteDelta - expected) < 1e-14)
            #expect(abs(layout.maxAbsoluteDelta - expected) < 1e-14)
            #expect(golden.gateStatus == (candidate == linear ? "passed" : "failed"))
            #expect(layout.gateStatus == golden.gateStatus)
            if candidate == shifted {
                #expect(golden.comparedVariables.first?.worstPoint?.sweepValue == 1e-13)
            }
        }
    }

    @Test func disablingInterpolationRequiresTheSameGrid() throws {
        let options = SimulationGoldenComparisonOptions(maxAbsoluteDelta: 0.01, allowInterpolation: false)
        let service = SimulationGoldenComparisonService()
        let same = try service.compare(goldenCSV: reference, candidateCSV: reference, options: options)
        #expect(same.gateStatus == "passed")
        #expect(!same.usesInterpolation)
        let different = try service.compare(goldenCSV: reference, candidateCSV: shifted, options: options)
        #expect(different.status == "not-comparable")
        #expect(different.gateStatus == "failed")
        #expect(different.comparedPointCount == 0)
    }

    @Test(arguments: ["4e-13,0\n5e-13,1\n6e-13,2", "0,0\n1e-13,1\n1.5e-13,2", "5e-14,0\n1e-13,1\n2e-13,2"])
    func missingCoverageFailsWithinTolerance(_ samples: String) throws {
        let candidate = "time,V(out)\n" + samples
        let golden = try SimulationGoldenComparisonService().compare(
            goldenCSV: reference, candidateCSV: candidate, options: .init(maxAbsoluteDelta: 10)
        )
        let layout = try PostLayoutComparisonService().compare(preLayoutCSV: reference, postLayoutCSV: candidate)
        #expect(golden.gateStatus == "failed")
        #expect(layout.gateStatus == "failed")
        #expect(golden.comparedPointCount < 3)
        #expect(layout.comparedPointCount == golden.comparedPointCount)
    }

    @Test func adjacentEndpointRequiresTolerance() throws {
        let candidate = "time,V(out)\n0,0\n1e-13,1\n\(Double(2e-13).nextDown),2"
        let rounded = try PostLayoutComparisonService().compare(preLayoutCSV: reference, postLayoutCSV: candidate)
        let strict = try PostLayoutComparisonService(sweepTolerance: 0).compare(
            preLayoutCSV: reference, postLayoutCSV: candidate
        )
        #expect(rounded.gateStatus == "passed")
        #expect(strict.gateStatus == "failed")
    }

    @Test func extremeFiniteCoordinatesAndValues() throws {
        let report = try SimulationGoldenComparisonService().compare(
            goldenCSV: "time,V(out)\n-1e308,-1e308\n0,0\n1e308,1e308",
            candidateCSV: "time,V(out)\n-1e308,-1e308\n1e308,1e308",
            options: .init(maxAbsoluteDelta: 0)
        )
        #expect(report.gateStatus == "passed")
        #expect(report.comparedPointCount == 3)
        #expect(report.maxAbsoluteDelta == 0)
        #expect(report.comparedVariables.first?.worstPoint?.candidateValue == -1e308)
    }
}
