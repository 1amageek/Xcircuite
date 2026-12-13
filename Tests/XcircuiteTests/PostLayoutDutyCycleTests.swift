import CircuiteFoundationFoundation
import Foundation
import Testing
import Xcircuite

@Suite("Post-layout duty cycle", .timeLimit(.minutes(1)))
struct PostLayoutDutyCycleTests {
    private func compare(_ pre: String, _ post: String) throws -> PostLayoutComparisonReport {
        let header = "time [s],V(out) [V]\n"
        let options = PostLayoutComparisonOptions(oscillationLimits: [.init(variableName: "v(out)")])
        return try PostLayoutComparisonService().compare(
            preLayoutCSV: header + pre, postLayoutCSV: header + post, options: options
        )
    }

    @Test func nonuniformSamplesPreserveElapsedDutyAndFrequencyOnReload() throws {
        let pre = "0,0\n2,2\n4,0\n8,0\n10,2\n12,0\n16,0"
        let post = "0,0\n1,1\n2,2\n2.5,1.5\n3,1\n4,0\n8,0\n10,2\n12,0\n16,0"
        let report = try compare(pre, post)
        let data = try JSONEncoder().encode(report)
        let saved = try JSONDecoder().decode(PostLayoutComparisonReport.self, from: data)
        let metric = try #require(saved.oscillationMetrics.first)
        // High on [1, 3] and [9, 11] out of sixteen seconds.
        #expect(metric.preLayout?.dutyCycle == 0.25)
        #expect(metric.postLayout?.dutyCycle == 0.25)
        #expect(metric.postLayout?.frequency == 0.125)
        #expect(metric.postLayout?.transitionCount == 4)
        #expect(metric.frequencyRelativeDelta == 0)
        #expect(saved.gateStatus == "passed")
    }

    @Test func thresholdPlateauAndInstantaneousEdge() throws {
        let samples = "0,0\n2,1\n4,1\n4,2\n5,2\n9,0\n10,0"
        let report = try compare(samples, samples)
        // The plateau begins at 2 and the falling edge crosses at 7.
        #expect(report.oscillationMetrics.first?.postLayout?.dutyCycle == 0.5)
    }

    @Test(arguments: ["2,1", "2,0\n2,1", "-1e308,0\n1e308,2"])
    func noRepresentableDurationProducesNoFraction(_ samples: String) throws {
        let report = try compare(samples, samples)
        let metric = try #require(report.oscillationMetrics.first?.postLayout)
        #expect(metric.dutyCycle == nil)
    }
}
