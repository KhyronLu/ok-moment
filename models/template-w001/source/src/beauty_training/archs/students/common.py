"""New student building blocks. Contract checks never resize network inputs."""
import math
import torch
from torch import nn
from torch.nn import functional as F
from beauty_training.core.contracts import input_specs, output_specs, check_shapes


class ContractStudent(nn.Module):
    def __init__(self, model_id):
        super().__init__()
        self.model_id = model_id
        self.input_specs = input_specs(model_id)
        self.output_specs = output_specs(model_id)

    def forward(self, inputs):
        check_shapes(inputs,self.input_specs,"student input (train/inference)")
        outputs = self.predict(inputs)
        check_shapes(outputs,self.output_specs,"student output")
        return outputs


class ResidualBlock(nn.Module):
    def __init__(self, channels):
        super().__init__()
        self.body = nn.Sequential(nn.Conv2d(channels,channels,3,padding=1),nn.SiLU(),
                                  nn.Conv2d(channels,channels,3,padding=1))

    def forward(self,x):
        return x+self.body(x)*.1


class Encoder(nn.Module):
    def __init__(self, channels, width, levels=3):
        super().__init__()
        self.stages = nn.ModuleList()
        for level in range(levels):
            out = width*(2**level)
            self.stages.append(nn.Sequential(nn.Conv2d(channels,out,3,stride=2,padding=1),
                                            nn.SiLU(),ResidualBlock(out)))
            channels = out
        self.channels = channels

    def forward(self,x):
        features = []
        for layer in self.stages:
            x = layer(x); features.append(x)
        return features


class SpatialHeads(nn.Module):
    def __init__(self, channels, specs):
        super().__init__()
        self.specs = specs
        self.heads = nn.ModuleList([nn.Conv2d(channels,s[1],1) for s in specs.values()])

    def forward(self,feature):
        result = {}
        for (name,shape),head in zip(self.specs.items(),self.heads):
            value = head(feature)
            if list(value.shape[-2:])!=shape[-2:]:
                value = F.interpolate(value,size=shape[-2:],mode="bilinear",align_corners=False)
            result[name] = value
        return result


class VectorHeads(nn.Module):
    def __init__(self, width, specs):
        super().__init__()
        self.specs = specs
        self.heads = nn.ModuleList([nn.Linear(width,math.prod(s[1:])) for s in specs.values()])

    def forward(self,x):
        return {name:head(x).reshape(x.shape[0],*shape[1:]) for (name,shape),head in zip(self.specs.items(),self.heads)}
