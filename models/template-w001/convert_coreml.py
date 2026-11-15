#!/usr/bin/env python3
"""Convert the frozen full dual-input Video Template v3/w001, without graph approximations."""
import argparse
import hashlib
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parent
NAME = "lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95__w001__ema__fp32"
HEADS = ["convolution16", "convolution18", "innerproduct2", "slice0_0", "slice0_2", "slice1_0", "slice1_2"]


def synthetic_inputs(np):
    """Prepared [0,255] GRAY8 data, with explicit row-major patterns, no photos."""
    result = []
    for level in [0, 127, 255]:
        result.append((f"gray-{level}", [np.full((1, 1, n, n), level, dtype=np.float32) for n in [63, 95]]))
    for kind in ["ramp", "checker"]:
        arrays = []
        for n in [63, 95]:
            y, x = np.indices((n, n))
            a = (x*3+y*5) % 256 if kind == "ramp" else ((x//4+y//4) % 2)*255
            arrays.append(a.astype(np.float32)[None, None])
        result.append((kind, arrays))
    for seed in [42, 43, 44]:
        rng = np.random.default_rng(seed)
        result.append((f"random-{seed}", [rng.integers(0, 256, (1, 1, n, n), dtype=np.uint8).astype(np.float32) for n in [63, 95]]))
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--validation", type=Path, required=True)
    args = parser.parse_args()
    if args.output.exists():
        raise SystemExit("Refusing to overwrite an existing package")
    sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
    source = json.loads((ROOT/"source-manifest.json").read_text())
    for relative, expected in source["files"].items():
        if sha(ROOT/"source"/relative) != expected:
            raise SystemExit(f"Frozen source differs: {relative}")
    weights = ROOT/(NAME+".pt")
    if sha(weights) != "6fb8b87875d63c5f8cd1355c1dffb495e7735bf11afc829ba5c821ee8fccab48":
        raise SystemExit("Checkpoint SHA mismatch")
    import numpy as np
    import torch
    import coremltools as ct
    sys.path.insert(0, str(ROOT/"source/src"))
    from beauty_training.archs.students.template import VideoTemplateRegressionAblation
    torch.set_num_threads(1)
    checkpoint = torch.load(weights, map_location="cpu", weights_only=True)
    model = VideoTemplateRegressionAblation(model_id="video-template", regression_variant="spatial_head").eval()
    model.load_state_dict(checkpoint["ema"], strict=True)

    class FullPairedGraph(torch.nn.Module):
        def __init__(self):
            super().__init__()
            self.network = model

        def forward(self, exemplar, search):
            result = self.network({"data_0": exemplar, "data_1": search})
            return tuple(result[name] for name in HEADS)

    wrapper = FullPairedGraph().eval()
    cases = synthetic_inputs(np)
    with torch.no_grad():
        traced = torch.jit.trace(wrapper, tuple(torch.from_numpy(a) for a in cases[3][1]))
    converted = ct.convert(traced,
        inputs=[ct.TensorType(name="data_0", shape=(1,1,63,63), dtype=np.float32),
                ct.TensorType(name="data_1", shape=(1,1,95,95), dtype=np.float32)],
        outputs=[ct.TensorType(name=name, dtype=np.float32) for name in HEADS],
        convert_to="mlprogram", minimum_deployment_target=ct.target.iOS17,
        compute_precision=ct.precision.FLOAT32)
    converted.short_description = "OK Moment Video Template v3/w001; full FP32 paired graph; prepared GRAY8 float tensors."
    converted.user_defined_metadata["source_git_sha"] = source["git_sha"]
    converted.user_defined_metadata["checkpoint_sha256"] = sha(weights)
    converted.user_defined_metadata["publication_status"] = "staged"
    records = []
    for label, arrays in cases:
        with torch.no_grad():
            reference = wrapper(*(torch.from_numpy(a) for a in arrays))
            trace_values = traced(*(torch.from_numpy(a) for a in arrays))
        actual = converted.predict(dict(zip(["data_0", "data_1"], arrays)))
        heads = {}
        for name, eager, trace in zip(HEADS, reference, trace_values):
            expected = eager.numpy()
            value = actual[name]
            error = np.abs(value-expected)
            heads[name] = {"shape": list(value.shape), "dtype": str(value.dtype),
                "trace_max_abs": float(np.max(np.abs(trace.numpy()-expected))),
                "coreml_max_abs": float(error.max()), "coreml_mean_abs": float(error.mean())}
            if value.shape != expected.shape or value.dtype != np.float32 or not np.isfinite(value).all():
                raise RuntimeError(f"Invalid output {label}/{name}")
            if heads[name]["trace_max_abs"] > 1e-6 or error.max() > .004 or error.mean() > .0001:
                raise RuntimeError(f"Numerical comparison failed {label}/{name}: {heads[name]}")
        records.append({"case":label, "heads":heads})
    converted.save(str(args.output))
    args.validation.parent.mkdir(parents=True, exist_ok=True)
    args.validation.write_text(json.dumps({"scope":"8 synthetic prepared GRAY8 pairs, full 7 heads; no tracker/camera validation",
        "environment":{"torch":torch.__version__,"coremltools":ct.__version__,"numpy":np.__version__},
        "records":records}, indent=2)+"\n")
    # Plain JSON is also consumed by the separate Swift/MLModel comparison.
    pairs = []
    for label, arrays in cases:
        with torch.no_grad():
            reference = wrapper(*(torch.from_numpy(a) for a in arrays))
        pairs.append({"case":label, "exemplar":arrays[0].ravel().tolist(), "search":arrays[1].ravel().tolist(),
            "heads":{name:value.numpy().ravel().tolist() for name,value in zip(HEADS,reference)}})
    (args.validation.parent/"cases.json").write_text(json.dumps(pairs)+"\n")
    print(json.dumps({"package":str(args.output), "cases":len(records),
        "max_abs":max(v["coreml_max_abs"] for r in records for v in r["heads"].values())}))


if __name__ == "__main__":
    main()
