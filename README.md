# ImgZip · HarmonyOS 版

鸿蒙原生（ArkTS）批量图片压缩。与同仓库 [`windows`](https://github.com/zgxhzhr/imgzip/tree/windows) 分支的桌面版功能对齐，两个分支各自只放本平台的代码。

- 应用名：ImgZip
- bundleName：`io.github.zgxhzhr.imgzip`
- 目标平台：HarmonyOS，`compatibleSdkVersion` / `targetSdkVersion` 均为 `5.0.5(17)`

## 功能

- 一次最多选 40 张，列表逐张显示「原体积 → 新体积」、尺寸和状态（running / done / optimal / error）
- 输出格式：JPEG（默认）/ 保持原格式 / WebP / PNG
- 质量 0–100，长边不超过 N px（0 = 不限）
- **体积只减不增**：压完比原图还大就丢弃结果并标「已是最优」
- 结果先落应用缓存，再通过系统相册创建对话框保存到图库（手机端没有「输出目录」概念）
- 列表可一键清除图片

## 结构

| 文件 | 作用 |
|---|---|
| `entry/src/main/ets/pages/Index.ets` | 界面：卡片式布局、设置卡、进度、列表 |
| `entry/src/main/ets/services/ImageZipService.ets` | 压缩服务，对应桌面版的 `compress_one` / `run_batch` |
| `entry/src/main/ets/common/Theme.ets` | 配色常量 |
| `AppScope/app.json5` | 应用级配置（bundleName、版本号、图标） |

## 构建

用 DevEco Studio 5.0.5(17) 及以上打开本仓库根目录即可构建运行。

## 许可

MPL-2.0，见 [LICENSE](LICENSE)。