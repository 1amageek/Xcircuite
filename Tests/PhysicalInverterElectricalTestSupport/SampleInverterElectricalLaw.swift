import CircuiteFoundation
import Foundation
import PEXCore

/// A fixed, nonproduction law definition; coefficients are not a Liberty fit or foundry data.
package struct SampleInverterElectricalLaw: Encodable, Sendable {
    let schema = "sample-inverter-analytical-electrical-law-v1"
    let scope = "nonproduction-analytical-law-definition"
    let law = PEXElectricalModel.Law.analyticalRectilinearV1
    let processName = "sample-process"
    package let cornerID = PEXCornerID("fixture_nominal")
    let temperatureKelvin = 300.15
    let voltageVolts = 3.3
    let referenceNodeName = "0"
    let parameters: [String: String] = [:]
    let masterDigests: [String: String]
    let equations = [
        "sheetResistance": "rho * length / (thickness * width)",
        "groundCapacitance": "groundArea * area + groundPerimeter * perimeter",
        "overlapCoupling": "couplingArea * overlapArea + sidewall * exposedPatchPerimeter / interlayerGap",
        "sidewallCoupling": "sidewall * parallelLength / gap",
        "cutResistance": "resistanceOhmsPerCut"
    ]
    let units = ["length": "m", "area": "m^2", "resistivity": "ohm*m",
        "groundArea": "F/m^2", "groundPerimeter": "F/m", "couplingArea": "F/m^2",
        "sidewall": "F", "resistance": "ohm", "temperature": "K", "voltage": "V"]
    let conductors: [PEXConductorElectricalModel]
    let vias: [PEXViaElectricalModel]
    let couplings: [PEXCouplingElectricalModel]

    package init(masterDigests: [String: String]) {
        self.masterDigests = masterDigests
        let range = PEXDimensionRangeMeters(minimumMeters: 1e-9, maximumMeters: 1e-3)
        conductors = ["ACTIVE", "POLY", "M1", "M2"].enumerated().map { index, name in
            .init(layerName: name, bottomHeightMeters: Double(index) * 2e-6,
                thicknessMeters: 1e-6, resistivityOhmMeters: 2e-8,
                groundAreaFaradsPerSquareMeter: 1e-4, groundPerimeterFaradsPerMeter: 1e-10,
                widthRange: range, lengthRange: range)
        }
        vias = [("CONT_ACTIVE", "CONTACT", "ACTIVE", "M1", 2.0),
                ("CONT_POLY", "CONTACT", "POLY", "M1", 6.0),
                ("VIA1", "VIA1", "M1", "M2", 8.0)].map {
            .init(viaName: $0.0, cutLayerName: $0.1, bottomLayerName: $0.2, topLayerName: $0.3,
                resistanceOhmsPerCut: $0.4, cutWidthRange: range, cutHeightRange: range)
        }
        var pairs: [PEXCouplingElectricalModel] = []
        let names = ["ACTIVE", "POLY", "M1", "M2"]
        for first in names.indices {
            for second in first..<names.count {
                pairs.append(.init(firstLayerName: names[first], secondLayerName: names[second],
                    areaFaradsPerSquareMeter: 1e-5, sidewallFarads: 1e-16, gapRange: range))
            }
        }
        couplings = pairs
    }

    package func technology(calibration: ArtifactID) throws -> TechnologyIR {
        let model = PEXElectricalModel(law: law, coplanarScreening: nil,
            processName: processName, cornerID: cornerID, temperatureKelvin: temperatureKelvin,
            voltageVolts: voltageVolts, parameters: parameters, referenceNodeName: referenceNodeName,
            calibrationArtifacts: [calibration], conductors: conductors, vias: vias, couplings: couplings)
        let technology = TechnologyIR(processName: processName,
            stack: ["ACTIVE", "POLY", "CONTACT", "M1", "VIA1", "M2"].enumerated().map {
                .init(name: $0.element, order: $0.offset)
            }, logicalToPhysicalLayerMap: [:], vias: vias.map {
                .init(name: $0.viaName, topLayer: $0.topLayerName, bottomLayer: $0.bottomLayerName)
            }, defaultExtractionRules: .default, backendHints: [:], electricalModels: [model])
        try model.validate(in: technology)
        return technology
    }

    package var corner: PEXCorner {
        .init(id: cornerID, name: cornerID.value, temperature: 27, voltage: voltageVolts)
    }
}
