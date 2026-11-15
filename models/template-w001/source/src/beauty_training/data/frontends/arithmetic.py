"""Portable arithmetic candidate: not the ARM reciprocal instruction sequence."""
import numpy as np


def reciprocal_affine(value):
    if not np.isfinite(value) or value == 0:
        raise ValueError("Invalid affine denominator")
    return np.float32(np.float32(1) / np.float32(value))
