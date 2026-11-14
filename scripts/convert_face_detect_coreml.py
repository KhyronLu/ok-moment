#!/usr/bin/env python3
"""Convert the pinned w001 detector to Core ML raw heads; requires its frozen source checkout."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

SOURCE_COMMIT = "3be5c0ec1622a3c39c62e71f9a8c6bc43ad9026c"
WEIGHTS_SHA256 = "9297704f4e12b228bb8fe2a84423f2f2183db5d562f294e8f9784323391afbc6"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, required=True, help="Frozen beauty-model-training checkout")
    parser.add_argument("--weights", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    commit = subprocess.check_output(["git", "-C", str(args.source), "rev-parse", "HEAD"], text=True).strip()
    if commit != SOURCE_COMMIT or subprocess.check_output(["git", "-C", str(args.source), "status", "--porcelain", "--", "src"], text=True).strip():
        raise SystemExit("Source checkout is not the clean frozen revision")
    if hashlib.sha256(args.weights.read_bytes()).hexdigest() != WEIGHTS_SHA256:
        raise SystemExit("Unexpected detector checkpoint SHA-256")
    if args.output.exists():
        raise SystemExit("Refusing to overwrite the output")
    sys.path.insert(0, str(args.source / "src"))
    import coremltools as ct
    import numpy as np
    import torch
    from beauty_training.evaluation.inference import load_predictor

    predictor, _ = load_predictor(args.weights, "advanced-detect", "yolov7-lite-t-pad-gray640-v1")
    class RawHeads(torch.nn.Module):
        def __init__(self, model):
            super().__init__(); self.model = model
        def forward(self, images):
            result = self.model({"images": images})
            return tuple(result[name] for name in ("p3", "p4", "p5"))

    model = RawHeads(predictor).eval()
    torch.set_num_threads(1); torch.manual_seed(3)
    sample = torch.rand(1, 1, 640, 640)
    with torch.no_grad():
        trace = torch.jit.trace(model, sample, check_trace=False)
        expected = [value.numpy() for value in model(sample)]
    package = ct.convert(trace, inputs=[ct.TensorType(name="images", shape=sample.shape, dtype=np.float32)],
                         outputs=[ct.TensorType(name=n, dtype=np.float32) for n in ("p3", "p4", "p5")],
                         convert_to="mlprogram", minimum_deployment_target=ct.target.iOS17,
                         compute_precision=ct.precision.FLOAT32)
    actual = package.predict({"images": sample.numpy()})
    errors = {name: float(np.max(np.abs(actual[name] - value)))
              for name, value in zip(("p3", "p4", "p5"), expected)}
    if max(errors.values()) > 1e-4:
        raise SystemExit(f"Core ML conversion check failed: {errors}")
    package.save(str(args.output))
    print(json.dumps({"source_commit": commit, "weights_sha256": WEIGHTS_SHA256,
                      "max_abs": errors, "scope": "one synthetic input, raw heads only"}, indent=2))


if __name__ == "__main__":
    main()
