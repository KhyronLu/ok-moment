"""Shared Siamese encoder and depthwise cross-correlation of complete paired inputs."""
from torch import cat, nn
from torch.nn import functional as F
from beauty_training.core.registry import ARCHS
from .common import ContractStudent, Encoder, SpatialHeads, VectorHeads


@ARCHS.register
class TemplateStudent(ContractStudent):
    def __init__(self, model_id, width=12, channels=24, input_scale=1.0, routed_heads=False):
        super().__init__(model_id)
        if not model_id.endswith("-template"):
            raise ValueError("TemplateStudent requires paired template/search inputs")
        self.encoder = Encoder(1,width,levels=2)
        self.project = nn.Conv2d(self.encoder.channels,channels,1)
        self.channels = channels
        self.input_scale = input_scale
        self.routed_heads = routed_heads
        self.spatial = SpatialHeads(channels, {
            name: shape for name, shape in self.output_specs.items()
            if name != "innerproduct2" and (not routed_heads or name.startswith("convolution"))
        })
        if routed_heads:
            self.search_projection = nn.Conv2d(channels, 8, 1)
        self.vector = VectorHeads(channels * (9 if routed_heads else 1),
                                  {"innerproduct2": self.output_specs["innerproduct2"]})

    def predict(self,inputs):
        reference = self.project(self.encoder(inputs["data_0"]*self.input_scale)[-1])
        search = self.project(self.encoder(inputs["data_1"]*self.input_scale)[-1])
        kernel = F.adaptive_avg_pool2d(reference,3)
        search_grid = F.adaptive_avg_pool2d(search,11)
        # Original fixed profile has N=1, so channels are independent correlation groups.
        response = F.conv2d(search_grid,kernel.reshape(self.channels,1,3,3),groups=self.channels)/9
        if not self.routed_heads:
            return {**self.spatial(response), **self.vector(reference.mean((-2, -1)))}
        # Both recovered graphs expose the same four borders of a search-only map.
        border_map = self.search_projection(F.adaptive_avg_pool2d(search, 12))
        return {
            **self.spatial(response),
            **self.vector(kernel.flatten(1)),
            "slice0_0": border_map[:, :, :2, :],
            "slice0_2": border_map[:, :, 11:, :],
            "slice1_0": border_map[:, :, 2:11, :2],
            "slice1_2": border_map[:, :, 2:11, 11:],
        }


@ARCHS.register
class VideoTemplateStudent2(ContractStudent):
    """Narrow fixed-grid tracker with separate classification and box matching."""

    def __init__(self, model_id, input_scale=1 / 255):
        super().__init__(model_id)
        if model_id != "video-template":
            raise ValueError("VideoTemplateStudent2 requires the Video Template contract")
        self.input_scale = input_scale
        self.stem = nn.Sequential(
            nn.Conv2d(1, 4, 5, stride=2), nn.ReLU(),
            nn.Conv2d(4, 6, 5), nn.ReLU(), nn.MaxPool2d(3, stride=2),
        )
        self.trunk = nn.Sequential(
            nn.Conv2d(6, 6, 3), nn.ReLU(), nn.Conv2d(6, 6, 3), nn.ReLU(),
            nn.Conv2d(6, 6, 3),
        )
        self.class_projection = nn.Conv2d(6, 6, 3)
        self.box_projection = nn.Sequential(nn.Conv2d(6, 6, 3), nn.ReLU())
        self.search_projection = nn.Sequential(nn.Conv2d(6, 8, 3), nn.ReLU())
        self.class_head = nn.Sequential(nn.Conv2d(6, 6, 1), nn.ReLU(), nn.Conv2d(6, 10, 1))
        self.box_head = nn.Sequential(nn.Conv2d(14, 12, 1), nn.ReLU(), nn.Conv2d(12, 20, 1))
        self.direction = nn.Sequential(
            nn.Conv2d(6, 8, 3, stride=2, padding=1), nn.ReLU(),
            nn.Conv2d(8, 12, 3), nn.ReLU(), nn.Flatten(),
            nn.Linear(192, 32), nn.ReLU(), nn.Linear(32, 20),
        )
        for layer in self.modules():
            if isinstance(layer, nn.Conv2d):
                nn.init.kaiming_normal_(layer.weight, nonlinearity="relu")
                nn.init.zeros_(layer.bias)

    @staticmethod
    def _match(projection, template, search):
        kernel = projection(template).reshape(6, 1, 4, 4)
        return F.conv2d(projection(search), kernel, groups=6)

    def _regress_box(self, features):
        return self.box_head(features)

    def predict(self, inputs):
        template_pool = self.stem(inputs["data_0"] * self.input_scale)
        template = self.trunk(template_pool)
        search = self.trunk(self.stem(inputs["data_1"] * self.input_scale))
        classification = self._match(self.class_projection, template, search)
        regression = self._match(self.box_projection, template, search)
        border = self.search_projection(search)
        center = border[:, :, 2:11, 2:11]
        return {
            "convolution18": self.class_head(classification),
            "convolution16": self._regress_box(cat((regression, center), dim=1)),
            "slice0_0": border[:, :, :2, :],
            "slice0_2": border[:, :, 11:, :],
            "slice1_0": border[:, :, 2:11, :2],
            "slice1_2": border[:, :, 2:11, 11:],
            "innerproduct2": self.direction(template_pool).reshape(1, 20, 1, 1),
        }


def _separable(in_channels, out_channels, kernel_size, *, stride=1, padding=0):
    return nn.Sequential(
        nn.Conv2d(in_channels, in_channels, kernel_size, stride=stride,
                  padding=padding, groups=in_channels, bias=False),
        nn.Conv2d(in_channels, out_channels, 1),
    )


@ARCHS.register
class VideoTemplateStudent3(ContractStudent):
    """Separable residual encoder on the existing Video Template anchor grid."""

    def __init__(self, model_id, input_scale=1 / 255):
        super().__init__(model_id)
        if model_id != "video-template":
            raise ValueError("VideoTemplateStudent3 requires the Video Template contract")
        self.input_scale = input_scale
        self.stem = nn.Sequential(
            nn.Conv2d(1, 4, 5, stride=2), nn.ReLU(),
            _separable(4, 8, 5), nn.ReLU(), nn.MaxPool2d(3, stride=2),
        )
        self.context = nn.Sequential(_separable(8, 8, 5), nn.ReLU(), _separable(8, 8, 3))
        self.class_projection = _separable(8, 6, 3)
        self.box_projection = nn.Sequential(_separable(8, 6, 3), nn.ReLU())
        self.search_projection = nn.Sequential(_separable(8, 8, 3), nn.ReLU())
        self.class_head = nn.Sequential(nn.Conv2d(6, 6, 1), nn.ReLU(), nn.Conv2d(6, 10, 1))
        self.box_head = nn.Sequential(nn.Conv2d(14, 12, 1), nn.ReLU(), nn.Conv2d(12, 20, 1))
        self.direction = nn.Sequential(
            _separable(8, 8, 3, stride=2, padding=1), nn.ReLU(),
            _separable(8, 8, 3), nn.ReLU(), nn.Flatten(),
            nn.Linear(128, 32), nn.ReLU(), nn.Linear(32, 20),
        )
        for layer in self.modules():
            if isinstance(layer, nn.Conv2d):
                nn.init.kaiming_normal_(layer.weight, nonlinearity="relu")
                if layer.bias is not None:
                    nn.init.zeros_(layer.bias)

    def _encode_context(self, stem):
        # Valid 5×5 and 3×3 layers remove three cells per edge. Match the skip's origin.
        return stem[:, :, 3:-3, 3:-3] + 0.5 * self.context(stem)

    def predict(self, inputs):
        template_stem = self.stem(inputs["data_0"] * self.input_scale)
        template = self._encode_context(template_stem)
        search = self._encode_context(self.stem(inputs["data_1"] * self.input_scale))
        classification = VideoTemplateStudent2._match(self.class_projection, template, search)
        regression = VideoTemplateStudent2._match(self.box_projection, template, search)
        border = self.search_projection(search)
        center = border[:, :, 2:11, 2:11]
        return {
            "convolution18": self.class_head(classification),
            "convolution16": self.box_head(cat((regression, center), dim=1)),
            "slice0_0": border[:, :, :2, :],
            "slice0_2": border[:, :, 11:, :],
            "slice1_0": border[:, :, 2:11, :2],
            "slice1_2": border[:, :, 2:11, 11:],
            "innerproduct2": self.direction(template_stem).reshape(1, 20, 1, 1),
        }


@ARCHS.register
class VideoTemplateRegressionAblation(VideoTemplateStudent3):
    """Change one box-regression layer of the fixed-grid Student 3."""

    def __init__(self, model_id, regression_variant, input_scale=1 / 255):
        super().__init__(model_id, input_scale=input_scale)
        if regression_variant == "dense_projection":
            layer = nn.Conv2d(8, 6, 3)
            self.box_projection = nn.Sequential(layer, nn.ReLU())
        elif regression_variant == "spatial_head":
            layer = nn.Conv2d(14, 12, 3, padding=1)
            self.box_head[0] = layer
        else:
            raise ValueError(f"Unknown regression ablation: {regression_variant}")
        nn.init.kaiming_normal_(layer.weight, nonlinearity="relu")
        nn.init.zeros_(layer.bias)


class _SpatialSeparableAttention(nn.Module):
    """MobileViTv2-style spatial aggregation for one feature map."""

    def __init__(self, channels, hidden_channels):
        super().__init__()
        self.hidden_channels = hidden_channels
        self.query_key_value = nn.Conv2d(channels, 1 + 2 * hidden_channels, 1)
        self.projection = nn.Conv2d(hidden_channels, channels, 1)
        nn.init.zeros_(self.projection.weight)
        nn.init.zeros_(self.projection.bias)

    def forward(self, features):
        query, key, value = self.query_key_value(features).split(
            (1, self.hidden_channels, self.hidden_channels), dim=1
        )
        spatial_weights = query.flatten(2).softmax(dim=-1).reshape_as(query)
        context = (key * spatial_weights).sum(dim=(-2, -1), keepdim=True)
        return features + self.projection(F.relu(value) * context)


@ARCHS.register
class VideoTemplateStudent2SeparableAttention(VideoTemplateStudent2):
    """Refine target-conditioned box features while preserving the seven outputs."""

    def __init__(self, model_id, input_scale=1 / 255):
        super().__init__(model_id, input_scale=input_scale)
        self.regression_attention = _SpatialSeparableAttention(14, 6)

    def _regress_box(self, features):
        return self.box_head(self.regression_attention(features))
