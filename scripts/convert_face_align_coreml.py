#!/usr/bin/env python3
"""Convert a pinned Align v4 EMA release to fixed-batch FP32 Core ML."""
import argparse
import hashlib
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / 'models' / 'lumaq-w001'
SOURCE_SHA = 'dfbe29a2f19dc7f38c44173718d7046c263ff23f36bb42b0ffeb1eaab87945be'
MODELS = {
    'video': ('lumaq_perception_align_video_b_v4_h112w112', 112, '7e6428de9702a543fc527b08ca68e609ff64ebbd962af99efbffde82cf1ad860'),
    'advanced': ('lumaq_perception_align_advanced_b_v4_h192w192', 192, 'c5192f8abfe275a28c16b34b1d33af3c4f2a5dbdfc0443579fb1bca9a35ded98'),
}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('variant', choices=MODELS)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    name, size, expected = MODELS[args.variant]
    folder = ROOT / name / 'w001'
    source = folder / 'align_model.py'; weights = next(folder.glob('*.pt'))
    digest = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
    if digest(source) != SOURCE_SHA or digest(weights) != expected:
        raise SystemExit('Source or checkpoint SHA-256 mismatch')
    if args.output.exists(): raise SystemExit('Refusing to overwrite output')
    import coremltools as ct
    import numpy as np
    import torch
    spec = importlib.util.spec_from_file_location('align_model', source)
    module = importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
    model = module.load_ema(weights, size).eval()
    torch.manual_seed(3); sample = torch.randn(1, 1, size, size)
    with torch.no_grad():
        traced = torch.jit.trace(model, sample)
        expected_heads = [x.numpy() for x in model(sample)]
    converted = ct.convert(traced, inputs=[ct.TensorType(name='input', shape=sample.shape, dtype=np.float32)],
        outputs=[ct.TensorType(name=n, dtype=np.float32) for n in module.HEADS],
        convert_to='mlprogram', minimum_deployment_target=ct.target.iOS17, compute_precision=ct.precision.FLOAT32)
    actual = converted.predict({'input': sample.numpy()})
    errors = {n: float(np.max(np.abs(actual[n] - v))) for n,v in zip(module.HEADS, expected_heads)}
    if max(errors.values()) > 1e-3: raise SystemExit(f'Core ML comparison failed: {errors}')
    converted.save(str(args.output)); print(errors)


if __name__ == '__main__': main()
