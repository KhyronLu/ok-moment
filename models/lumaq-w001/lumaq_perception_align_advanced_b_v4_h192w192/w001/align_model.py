"""Inference-only LumaQ Align v4 network for FP32 EMA state dictionaries."""
import torch
from torch import nn
from torch.nn import functional as F

HEADS = ("result", "face_score", "eye_score", "mouth_score")


def conv_bn_prelu(in_channels, out_channels, kernel, stride, groups=1):
    return nn.Sequential(
        nn.Conv2d(in_channels, out_channels, kernel, stride, kernel // 2, groups=groups, bias=False),
        nn.BatchNorm2d(out_channels, eps=0.001, momentum=0.1),
        nn.PReLU(out_channels),
    )


class AlignV4(nn.Module):
    def __init__(self, input_size):
        super().__init__()
        if input_size not in (112, 192):
            raise ValueError("Align v4 supports 112 or 192 square inputs")
        self.input_size = input_size
        layers = nn.Sequential()
        layers.add_module("conv_1", conv_bn_prelu(1, 16, 3, 2))
        in_channels = 16
        widths = (32, 64, 64, 128, 128, 256, 256, 256, 256, 256, 256, 512, 512)
        for index, out_channels in enumerate(widths, 2):
            stride = 2 if index in (3, 5, 7, 13) else 1
            layers.add_module(f"conv_{index}_dw", conv_bn_prelu(in_channels, in_channels, 3, stride, in_channels))
            layers.add_module(f"conv_{index}", conv_bn_prelu(in_channels, out_channels, 1, 1))
            in_channels = out_channels
        layers.add_module("conv_15", conv_bn_prelu(in_channels, 64, 3, 2))
        self.trunk = layers
        self.output_fc = nn.Linear(576, 571)

    def forward(self, image):
        features = self.trunk(image)
        if self.input_size == 112:
            features = F.interpolate(features, size=(3, 3), mode="bilinear", align_corners=False)
        packed = self.output_fc(features.flatten(1))
        batch = packed.shape[0]
        result, face, eye, mouth = packed.split((564, 1, 4, 2), dim=1)
        return (
            (result * 96.0 + 96.0).reshape(batch, 564, 1, 1),
            face.reshape(batch, 1, 1, 1),
            eye.reshape(batch, 2, 2).softmax(dim=2).reshape(batch, 4, 1, 1),
            mouth.softmax(dim=1).reshape(batch, 2, 1, 1),
        )


def load_ema(weights, input_size):
    state = torch.load(weights, map_location="cpu", weights_only=True)
    model = AlignV4(input_size).eval()
    model.load_state_dict(state, strict=True)
    return model
