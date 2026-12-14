"""Reproduce the passive analytical v2 corpus without executing a simulator."""

import argparse
import csv
import hashlib
import json
from decimal import Decimal as D, localcontext
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "Tests/XcircuiteTests/Fixtures/SimulationGoldenCorpus"
SUITE = "simulation-golden-suite.json"
PINS = {
    SUITE: "49a13ab3d33d47bf9ba6b06873803a9ea6da0ee598e4501571486b6b244cb060",
    "dc-resistor.cir": "0807ee4f50da60ffcd323cb450841f06f4b76897a32c843a54cfcaacb64a73d0",
    "ac-rc-low-pass.cir": "c0fa5ff76cf273ec0d7287440f73756825bfc439e640ef9ee2fdc646f9c3be72",
    "tran-rc-step.cir": "805b2a3ddaa8b45728b3c086b1fe575f1b16bf096303330c96fb0277649bfa38",
}
AXES = {
    "dc-resistor-golden.csv": "66ec5cfbf942e13ff975e45df5338f0c3da02d0eea296ce89fc3080bbe9160c1",
    "ac-rc-low-pass-golden.csv": "a45f1a85a7130eaeaad6ba70a47a42a7256f18b6bce9bae1d3049559af532c58",
    "tran-rc-step-golden.csv": "c0c806cc30ef1b8bdec3b2d533d68689f8edf993f5e249ce4cc69e5053ce9ab2",
}
PI = D("3.14159265358979323846264338327950288419716939937510582097494459230781640628620899")
R = D(1000)


def dc(voltage):
    return voltage, -voltage / R


def ac(frequency):
    x = 2 * PI * frequency * R * D("159.1549e-9")
    real = 1 / (1 + x * x)
    imaginary = -x * real
    return D(1), D(0), real, imaginary, (real - 1) / R, imaginary / R


def transient(time):
    tau = R * D("1e-6")
    rise = D("1e-12")
    if time < 0 or time > D("0.005"):
        raise ValueError("Time outside the first pulse")
    a = rise / tau
    u = time / tau
    if time <= rise:
        vin = time / rise
        vout = (u - 1 + (-u).exp()) / a
    else:
        vin = D(1)
        vout = 1 - (a - u).exp() * (1 - (-a).exp()) / a
    return vin, vout, (vout - vin) / R


def references():
    for name, digest in PINS.items():
        if hashlib.sha256((BASE / name).read_bytes()).hexdigest() != digest:
            raise ValueError(f"Review changed input {name}")
    suite = json.loads((BASE / SUITE).read_bytes())
    suite["suiteID"] = "simulation-golden-analytical-v2"
    suite["description"] = "Analytical passive circuits and retained diagnostic gates."
    products = {}
    for case, (evaluate, count) in zip(suite["cases"][:3], [(dc, 3), (ac, 17), (transient, 67)], strict=True):
        path = ROOT / case["goldenWaveformPath"]
        with path.open(newline="") as source:
            reader = csv.reader(source)
            columns = next(reader)
            axis = [row[0] for row in reader]
        grid = "\n".join([columns[0], *axis]) + "\n"
        if hashlib.sha256(grid.encode()).hexdigest() != AXES[path.name]:
            raise ValueError(f"Changed sweep coordinates in {path}")
        points = list(map(D, axis))
        if len(axis) != count or any(x >= y for x, y in zip(points, points[1:])):
            raise ValueError(f"Unexpected grid in {path}")
        if columns[1:] != case["options"]["requiredVariables"]:
            raise ValueError(f"Unexpected channels in {path}")
        lines = [",".join(columns)]
        for label, value in zip(axis, points, strict=True):
            fields = [repr(float(x)) for x in evaluate(value)]
            lines.append(",".join([label, *fields]))
        target = BASE / "analytical-v2" / path.name
        case["goldenWaveformPath"] = target.relative_to(ROOT).as_posix()
        products[target] = ("\n".join(lines) + "\n").encode()
    products[BASE / "analytical-v2" / SUITE] = (json.dumps(suite, indent=2) + "\n").encode()
    return products


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--create", action="store_true", help="Create missing files without overwriting")
    options = parser.parse_args()
    with localcontext() as context:
        context.prec = 80
        for path, data in references().items():
            if options.create and not path.exists():
                path.parent.mkdir(exist_ok=True)
                with path.open("xb") as output:
                    output.write(data)
            if path.read_bytes() != data:
                raise ValueError(f"Analytical waveform mismatch in {path}")
            print(hashlib.sha256(data).hexdigest(), path.relative_to(ROOT))
