"""Explicit component registration; no filesystem scanning or hidden imports."""
from copy import deepcopy


class Registry:
    def __init__(self, name):
        self.name, self.items = name, {}

    def register(self, obj):
        if obj.__name__ in self.items:
            raise KeyError(f"Duplicate {self.name}: {obj.__name__}")
        self.items[obj.__name__] = obj
        return obj

    def build(self, spec, **context):
        spec = deepcopy(spec)
        name = spec.pop("type")
        if name not in self.items:
            raise ValueError(f"Unknown {self.name} {name!r}; choose {sorted(self.items)}")
        return self.items[name](**spec, **context)


ARCHS = Registry("architecture")
DATASETS = Registry("dataset")
PIPELINES = Registry("pipeline")
LOSSES = Registry("loss")
PREPROCESSORS = Registry("preprocessor")
RENDERERS = Registry("renderer")
