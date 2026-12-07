# ImgZip · 图片压缩

轻量 Windows 图片压缩小工具。拖进来、点一下，体积降下来。

![界面](ui.png)

- **单文件、免安装**：PyInstaller 打成一个 exe，双击即用，不写注册表。
- **三种用法**：开界面 / 把图片或文件夹**直接拖进窗口** / 拖到 exe 图标上静默批量压。
- **默认输出 JPEG**（v1.1 起），可切换保持原格式、WebP、PNG（256 色 / 无损）。
- **体积只减不增**：压完比原图还大就丢弃结果、保留原图，并在列表里标记「已是最优」。
- **透明区垫白**：带透明通道的 PNG 转 JPEG 时铺白底，不会出现黑块。

## 使用

1. 双击 `ImgZip.exe` 打开界面；
2. 把图片或文件夹拖进窗口，或点「添加图片…」「添加文件夹…」；
3. 选输出格式（默认 JPEG）、质量、可选「长边不超过」缩放和输出目录；
4. 点「开始压缩」。

输出文件名默认是 `原名_压缩.jpg`，与源图同目录；重名自动加 `(2)`。

命令行也可以：

```powershell
ImgZip.exe a.jpg b.png 某个目录\
```

## 从源码运行 / 打包

```powershell
# 依赖
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install pillow pyinstaller

# 直接跑
.\.venv\Scripts\python.exe imgzip.py

# 打包成单文件 exe -> dist\ImgZip.exe
.\.venv\Scripts\python.exe -m PyInstaller ImgZip.spec --noconfirm
```

图标由 `make_icon.py` 生成（`icon.ico` 已在仓库里，一般不用重跑）。

## 实现要点

| 部分 | 做法 |
|---|---|
| 界面 | Tkinter / ttk，按系统 DPI 缩放，200% 屏下不糊 |
| 压缩 | Pillow；JPEG 按质量自动切 4:2:0 / 4:4:4，保留 ICC 与 EXIF |
| 拖放进窗口 | **纯 ctypes** 调 `DragAcceptFiles` + 子类化窗口过程拦截 `WM_DROPFILES`，不依赖 tkinterdnd2 / tkdnd，单文件打包零负担 |
| 后台任务 | 工作线程 + `queue`，UI 用 `after()` 轮询，压缩时界面不假死 |

## 支持的格式

输入：`.jpg .jpeg .png .webp .bmp .tif .tiff`
输出：JPEG / 保持原格式 / WebP / PNG（256 色或无损）

## 版本

- **1.1** 默认输出改为 JPEG；支持把图片和文件夹直接拖进窗口；透明图转 JPEG 垫白底；去掉与「保持原格式」重复的「自动」选项
- **1.0** 首个版本：批量压缩、质量/缩放/输出目录、拖到图标静默压缩

## 许可证

MPL-2.0，见 [LICENSE](LICENSE)。

## HarmonyOS 版

同仓库的 [`harmonyos`](https://github.com/zgxhzhr/imgzip/tree/harmonyos) 分支上是同功能的鸿蒙原生版（ArkTS）。两个分支各自只放本平台的代码，互不混杂。