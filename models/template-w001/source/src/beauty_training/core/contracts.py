"""Frozen serialized-graph I/O shared by training and inference; not SDK sizing policy."""
import json
from .paths import RESOURCES


def catalog():
    return json.loads((RESOURCES/"model-catalog.json").read_text())


def input_specs(model_id):
    return next(row["input_specs"] for row in catalog() if row["id"]==model_id)


def output_specs(model_id):
    graph = json.loads((RESOURCES/"teacher-graphs"/f"{model_id}.json").read_text())
    if graph["kind"]=="mpnt":
        return {f"t{k}":graph["desc"][str(k)]["shape"] for k in graph["output_ids"]}
    section = graph["section"]
    return {section["tensors"][k]["name"]:section["tensors"][k]["shape"] for k in section["output_ids"]}


def check_shapes(values, specs, boundary):
    if values.keys()!=specs.keys():
        raise ValueError(f"{boundary}: expected names {list(specs)}, got {list(values)}")
    for key,shape in specs.items():
        if list(values[key].shape)!=shape:
            raise ValueError(f"{boundary}/{key}: expected original shape {shape}, got {list(values[key].shape)}")


def validate_resolution(config):
    policy = config.get("resolution", {"profile":"original"})
    if policy!={"profile":"original"}:
        raise ValueError("Only the frozen serialized-graph profile (legacy name: original) is supported; this is not proof of native SDK sizing. A deliberate resolution experiment needs its own tested profile, teacher GT and train/inference contracts; no implicit resizing.")
    model_id = config["model_id"]
    if config["network"].get("model_id",model_id)!=model_id:
        raise ValueError("Student must target the same model/input contract as the teacher")
    original = input_specs(model_id)
    for dataset in config["datasets"].values():
        prep = dataset.get("preprocess",{})
        if prep.get("type")=="ImageTensor":
            key = prep.get("input_key")
            if key not in original or list(prep.get("size",[]))!=original[key][-2:]:
                raise ValueError("ImageTensor target size must match the original model input")
    return original
