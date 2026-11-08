# 13 项调色接入

来源为用户提供的`Paji-Color13-iOS-20261108.zip`，SHA256 `282324a37f56d048098fc443ecaa6b26915ff85bb3503936fb432a0af2ff4e1d`。安全解包并逐项核对115项SHA。原包只有参数层及Python/GLES参考，没有可直接使用的iOS renderer；原始说明见upstream-README.md、字段见parameters.json、逐文件来源见SOURCE_SNAPSHOT.json。附件内容作为计算合同参考，不作为额外执行授权。

## 处理与保存

PajiColorParameters保存p；11颜色项中性0.5、sharpness/clarity中性0，非法字段/NaN/越界拒绝。UI显示颜色-100…100、空间0…100。新增参数只用EditStack.tweaks的`paji13.*`命名空间，缺省中性；原始文件、capturedStack、recipeSnapshot和目录结构不变。

原有recipe→旧tweaks→beauty之后接13项core，不使用包的historical-cache/save前置W。中性直接旁路，避免旧照片视觉改变。使用encoded sRGB 8bit数值入口，按原参考在RGBA16F/R16F边界舍入，20个Metal函数执行convert/global、31网格局部光照、锐度、120支路清晰度。不是用Core Image同名滤镜近似，也不是单LUT。P3/HDR进入这一步时统一走SDR sRGB，不宣称原生HDR调色。

CIImageProcessorKernel使用CI自己的command buffer；没有CPU像素回读或wait。每个pass按图顺序编码，按最后使用点复用纹理；unretained command buffer额外保活到completion。统计ROI取全图，导出不偷降尺寸，失败预检会报错而不是静默丢弃调色。

## 验证口径

- 72组CPU系数、1296个断言逐Float32位型一致；local schedule四种尺寸453项geometry/权重一致。
- 30个合成参考案例覆盖13项端点、中性和组合，fixtures保留原字节与SHA。持久化/重开/恢复在同一管线上要求逐像素一致；alpha始终255。
- Mac三方审计见precision-audit-macos.json：Metal相对包约99.9916%像素完全相同；29例最大差1码值，all13最大差14且约99.8595%像素相同。包内原始GLES在当前Mac重编也与包golden最大差14。Metal与当前GLES最大差5，差异与浮点/half舍入有关；不把原程序环境敏感性误称为全等移植。
- 默认回归有明确数值界限：29例max≤1、RGB MAE≤0.001、exact像素≥99.97%；all13 max≤14、MAE≤0.001、exact≥99.8%；不透明alpha完全一致。中性及恢复仍要求全等，未知case不能套宽松规则。阈值根据独立GLES重跑与逐pass证据制定，没有改golden或数学凑通过。
- 严格审计保留：`PAJI_REQUIRE_EXACT=1 bash scripts/test_core.sh --filter PajiColor13Tests`会真实报告非零差异，不能把默认测试通过写为全等。日志/tmp/okmoment-paji13-strict-audit.log保留本轮已观察的严格失败。
- Mac合成960×1440和3024×4032全部13项渲染成功且尺寸未缩；12MP一次峰值约958MB。不是iPhone帧率/内存保证，真机仍需检查持续拖动、发热和大图导出。

iOS初次62个失败均是测试PNG读图器错误拒绝ImageIO的noneSkipLast不透明RGBX；像素统计与Mac相同。已修读取布局识别，同时仍逐字节检查alpha=255，未变生产渲染或精度界限。最新完整测试/装机结果见项目进度。

阶段2恢复实时Metal及13项调色。用户已批准根据实际系统角设置视频/照片connection（固定90°版本实测失败），处理链不旋转图像；真机方向、连续拖动手感及性能仍须按主README清单确认。
