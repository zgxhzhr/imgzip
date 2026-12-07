# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

# -*- coding: utf-8 -*-
"""
ImgZip —— 轻量图片压缩工具
用法：
  1) 双击 exe            -> 打开图形界面
  2) 把图片/文件夹拖进窗口 -> 直接加入待压缩列表（Win32 WM_DROPFILES）
  3) 拖图到 exe 图标上    -> 用默认设置静默批量压缩，完成后弹结果
  4) 命令行               -> ImgZip.exe a.jpg b.png 目录/

默认输出格式为 JPEG。
"""
import os
import sys
import queue
import threading
import subprocess

from PIL import Image

APP_NAME = "ImgZip"
VERSION = "1.1"
AUTO_SUFFIX = "_压缩"
SUPPORTED = (".jpg", ".jpeg", ".png", ".webp", ".bmp", ".tif", ".tiff")

# ---------------- 压缩核心 ----------------

def human(n):
    if n >= 1024 * 1024:
        return f"{n / 1024 / 1024:.2f} MB"
    if n >= 1024:
        return f"{n / 1024:.0f} KB"
    return f"{n} B"


def unique_path(path):
    if not os.path.exists(path):
        return path
    stem, ext = os.path.splitext(path)
    i = 2
    while os.path.exists(f"{stem} ({i}){ext}"):
        i += 1
    return f"{stem} ({i}){ext}"


def has_alpha(im):
    return im.mode in ("RGBA", "LA", "PA") or (
        im.mode == "P" and "transparency" in im.info
    )


def to_rgb(im):
    """转 RGB。带透明通道的垫白底，避免 JPEG 里透明区变成黑块。"""
    if has_alpha(im):
        rgba = im.convert("RGBA")
        bg = Image.new("RGB", rgba.size, (255, 255, 255))
        bg.paste(rgba, mask=rgba.split()[-1])
        return bg
    return im.convert("RGB")


def compress_one(src, out_dir=None, fmt="JPEG", quality=88, max_edge=0):
    """压缩单个文件，返回 (输出路径, 原大小, 新大小)。失败抛异常。"""
    orig_size = os.path.getsize(src)
    im = Image.open(src)
    im.load()

    stem = os.path.splitext(os.path.basename(src))[0]
    src_ext = os.path.splitext(src)[1].lower()
    alpha = has_alpha(im)

    # 决定输出格式
    if fmt == "keep":
        target = {".png": "PNG8", ".webp": "WEBP"}.get(src_ext, "JPEG")
        if src_ext == ".png" and alpha:
            target = "PNG"
    else:
        # 显式指定；旧版遗留的 "auto" 之类未知值统一按 JPEG 兜底
        target = fmt.upper()

    ext_map = {
        "JPEG": ".jpg",
        "JPG": ".jpg",
        "WEBP": ".webp",
        "PNG": ".png",
        "PNG8": ".png",
        "BMP": ".bmp",
    }
    out_ext = ext_map.get(target, ".jpg")

    # 缩放
    if max_edge and max_edge > 0 and max(im.size) > max_edge:
        ratio = max_edge / max(im.size)
        new_size = (max(1, round(im.width * ratio)), max(1, round(im.height * ratio)))
        im = im.resize(new_size, Image.LANCZOS)

    out_dir = out_dir or os.path.dirname(os.path.abspath(src))
    os.makedirs(out_dir, exist_ok=True)
    out_path = unique_path(os.path.join(out_dir, stem + AUTO_SUFFIX + out_ext))

    try:
        icc = im.info.get("icc_profile")
        exif = im.info.get("exif")

        if target in ("JPEG", "JPG"):
            rgb = to_rgb(im)
            kw = dict(format="JPEG", quality=quality, optimize=True, progressive=True)
            # 照片用 4:2:0 更省，文字/截图用 4:4:4 更清晰
            kw["subsampling"] = 0 if quality >= 90 else 2
            if icc:
                kw["icc_profile"] = icc
            if exif:
                kw["exif"] = exif
            rgb.save(out_path, **kw)
        elif target == "WEBP":
            kw = dict(format="WEBP", quality=quality, method=6)
            if icc:
                kw["icc_profile"] = icc
            im.save(out_path, **kw)
        elif target == "PNG8":
            if alpha:
                q = im.convert("RGBA").quantize(colors=256, method=Image.Quantize.MEDIANCUT)
            else:
                q = im.convert("RGB").quantize(colors=256, method=Image.Quantize.MEDIANCUT)
            q.save(out_path, "PNG", optimize=True, compress_level=9)
        elif target == "PNG":
            kw = dict(format="PNG", optimize=True, compress_level=9)
            if icc:
                kw["icc_profile"] = icc
            im.save(out_path, **kw)
        else:  # BMP 或其它，直接转 JPEG 兜底
            to_rgb(im).save(out_path, "JPEG", quality=quality, optimize=True)
    except Exception:
        if os.path.exists(out_path):
            try:
                os.remove(out_path)
            except OSError:
                pass
        raise

    new_size = os.path.getsize(out_path)
    # 压缩反而变大就丢掉，保留原图
    if new_size >= orig_size:
        try:
            os.remove(out_path)
        except OSError:
            pass
        return (None, orig_size, orig_size)
    return (out_path, orig_size, new_size)


def iter_images(paths):
    out = []
    for p in paths:
        p = os.path.abspath(p)
        if os.path.isdir(p):
            for root, _dirs, files in os.walk(p):
                for f in files:
                    if f.lower().endswith(SUPPORTED):
                        out.append(os.path.join(root, f))
        elif os.path.isfile(p) and p.lower().endswith(SUPPORTED):
            out.append(p)
    return out


def run_batch(paths, out_dir=None, fmt="JPEG", quality=88, max_edge=0, log=None):
    files = iter_images(paths)
    done, skipped, errors = [], [], []
    for i, f in enumerate(files, 1):
        try:
            outp, a, b = compress_one(f, out_dir, fmt, quality, max_edge)
            if outp:
                done.append((os.path.basename(f), a, b))
                if log:
                    log(f"[{i}/{len(files)}] {os.path.basename(f)}  {human(a)} -> {human(b)}")
            else:
                skipped.append(os.path.basename(f))
                if log:
                    log(f"[{i}/{len(files)}] {os.path.basename(f)}  已是最优，跳过")
        except Exception as e:
            errors.append((os.path.basename(f), str(e)))
            if log:
                log(f"[{i}/{len(files)}] {os.path.basename(f)}  失败: {e}")
    return done, skipped, errors


# ---------------- Windows 文件拖放 ----------------

class FileDropTarget:
    """让任意 Tk 顶层窗口接收「把文件/文件夹拖进窗口」。

    纯 ctypes 实现，不依赖 tkdnd / tkinterdnd2，PyInstaller 单文件打包零额外负担。
    做法：给顶层窗口加上 WS_EX_ACCEPTFILES，再子类化它的窗口过程，拦截
    WM_DROPFILES 取出路径（其余消息原样转发给原来的窗口过程）。
    """

    WM_DROPFILES = 0x0233
    GWLP_WNDPROC = -4

    def __init__(self, widget, on_drop):
        self.available = False
        self.on_drop = on_drop
        try:
            import ctypes
            from ctypes import wintypes

            self._ct = ctypes
            u32 = ctypes.WinDLL("user32", use_last_error=True)
            sh32 = ctypes.WinDLL("shell32", use_last_error=True)
            self._u32, self._sh32 = u32, sh32

            # winfo_id() 拿到的是 Tk 内层窗口，真正带标题栏的顶层窗口是它的父窗口；
            # 系统把拖放消息投递给「鼠标下最近一个带 WS_EX_ACCEPTFILES 的窗口」，
            # 子窗口没这个标志会沿父链上溯，所以挂父窗口最稳。
            hwnd = widget.winfo_id()
            parent = u32.GetParent(hwnd)
            self.hwnd = parent if parent else hwnd

            WNDPROC = ctypes.WINFUNCTYPE(
                ctypes.c_ssize_t,
                wintypes.HWND,
                wintypes.UINT,
                wintypes.WPARAM,
                wintypes.LPARAM,
            )
            u32.GetWindowLongPtrW.argtypes = [wintypes.HWND, ctypes.c_int]
            u32.GetWindowLongPtrW.restype = ctypes.c_void_p
            u32.SetWindowLongPtrW.argtypes = [wintypes.HWND, ctypes.c_int, ctypes.c_void_p]
            u32.SetWindowLongPtrW.restype = ctypes.c_void_p
            u32.CallWindowProcW.argtypes = [
                ctypes.c_void_p, wintypes.HWND, wintypes.UINT,
                wintypes.WPARAM, wintypes.LPARAM,
            ]
            u32.CallWindowProcW.restype = ctypes.c_ssize_t
            sh32.DragQueryFileW.argtypes = [
                wintypes.HANDLE, wintypes.UINT, wintypes.LPWSTR, wintypes.UINT,
            ]
            sh32.DragQueryFileW.restype = wintypes.UINT
            sh32.DragFinish.argtypes = [wintypes.HANDLE]

            sh32.DragAcceptFiles(self.hwnd, True)
            # 回调必须留引用，否则被 GC 回收后消息一来就崩进程
            self._proc = WNDPROC(self._wndproc)
            self._old = u32.SetWindowLongPtrW(self.hwnd, self.GWLP_WNDPROC, self._proc)
            self.available = bool(self._old)
        except Exception:
            self.available = False

    def _wndproc(self, hwnd, msg, wparam, lparam):
        if msg == self.WM_DROPFILES:
            hdrop = wparam
            try:
                count = self._sh32.DragQueryFileW(hdrop, 0xFFFFFFFF, None, 0)
                paths = []
                for i in range(count):
                    size = self._sh32.DragQueryFileW(hdrop, i, None, 0)
                    buf = self._ct.create_unicode_buffer(size + 1)
                    self._sh32.DragQueryFileW(hdrop, i, buf, size + 1)
                    if buf.value:
                        paths.append(buf.value)
                if paths:
                    self.on_drop(paths)
            except Exception:
                pass
            finally:
                try:
                    self._sh32.DragFinish(hdrop)
                except Exception:
                    pass
            return 0
        return self._u32.CallWindowProcW(self._old, hwnd, msg, wparam, lparam)

    def detach(self):
        try:
            self._sh32.DragAcceptFiles(self.hwnd, False)
            if self._old:
                self._u32.SetWindowLongPtrW(self.hwnd, self.GWLP_WNDPROC, self._old)
        except Exception:
            pass


# ---------------- GUI ----------------

def gui():
    import tkinter as tk
    from tkinter import ttk, filedialog, messagebox

    try:  # 高分屏清晰
        import ctypes
        ctypes.windll.shcore.SetProcessDpiAwareness(1)
    except Exception:
        pass

    root = tk.Tk()
    root.title(f"{APP_NAME} {VERSION} · 图片压缩")

    # 按系统 DPI 缩放（200% 屏下窗口/控件不能写死像素）
    s = root.winfo_fpixels("1i") / 96.0

    def P(n):
        return int(round(n * s))

    win_w, win_h = P(780), P(560)
    sw, sh = root.winfo_screenwidth(), root.winfo_screenheight()
    win_w = min(win_w, sw - P(40))
    win_h = min(win_h, sh - P(80))
    x = (sw - win_w) // 2
    y = (sh - win_h) // 3
    root.geometry(f"{win_w}x{win_h}+{x}+{y}")
    root.minsize(P(720), P(470))
    try:
        root.iconbitmap(resource_path("icon.ico"))
    except Exception:
        pass

    files = []
    busy = False
    q = queue.Queue()

    # ---- 顶部 ----
    top = ttk.Frame(root, padding=(P(12), P(10), P(12), P(4)))
    top.pack(fill="x")
    ttk.Label(top, text="图片压缩", font=("Microsoft YaHei UI", 15, "bold")).pack(side="left")
    ttk.Label(
        top,
        text="  支持 JPG / PNG / WebP / BMP / TIFF，可批量，可调质量（可直接拖图进窗口）",
        foreground="#888",
    ).pack(side="left")

    bar = ttk.Frame(root, padding=(P(12), P(2)))
    bar.pack(fill="x")
    btn_add = ttk.Button(bar, text="添加图片…")
    btn_dir = ttk.Button(bar, text="添加文件夹…")
    btn_clear = ttk.Button(bar, text="清空")
    btn_add.pack(side="left")
    btn_dir.pack(side="left", padx=6)
    btn_clear.pack(side="left")

    # ---- 列表 ----
    mid = ttk.Frame(root, padding=(P(12), P(6)))
    mid.pack(fill="both", expand=True)
    cols = ("name", "before", "after", "save")
    tv = ttk.Treeview(mid, columns=cols, show="headings", height=9)
    tv.heading("name", text="文件")
    tv.heading("before", text="原始")
    tv.heading("after", text="压缩后")
    tv.heading("save", text="节省")
    tv.column("name", width=P(400), anchor="w")
    tv.column("before", width=P(90), anchor="e")
    tv.column("after", width=P(90), anchor="e")
    tv.column("save", width=P(80), anchor="e")
    vs = ttk.Scrollbar(mid, orient="vertical", command=tv.yview)
    tv.configure(yscrollcommand=vs.set)
    tv.pack(side="left", fill="both", expand=True)
    vs.pack(side="right", fill="y")

    # ---- 选项 ----
    opt = ttk.LabelFrame(root, text="压缩选项", padding=P(10))
    opt.pack(fill="x", padx=P(12), pady=(0, P(6)))

    ttk.Label(opt, text="输出格式").grid(row=0, column=0, sticky="w")
    FMT_MAP = {
        "JPEG（默认）": "JPEG",
        "保持原格式": "keep",
        "WebP": "WEBP",
        "PNG（256色）": "PNG8",
        "PNG（无损）": "PNG",
    }
    fmt_var = tk.StringVar(value="JPEG（默认）")
    fmt_box = ttk.Combobox(
        opt, textvariable=fmt_var, state="readonly", width=12,
        values=list(FMT_MAP.keys()),
    )
    fmt_box.grid(row=0, column=1, sticky="w", padx=(6, 20))

    ttk.Label(opt, text="质量").grid(row=0, column=2, sticky="w")
    q_var = tk.IntVar(value=88)
    q_scale = ttk.Scale(opt, from_=40, to=100, variable=q_var, length=P(140),
                        command=lambda _v: q_lbl.configure(text=f"{int(q_var.get())}"))
    q_scale.grid(row=0, column=3, sticky="w", padx=(6, 4))
    q_lbl = ttk.Label(opt, text="88", width=3)
    q_lbl.grid(row=0, column=4, sticky="w")

    ttk.Label(opt, text="长边不超过").grid(row=0, column=5, sticky="w", padx=(20, 4))
    edge_var = tk.StringVar(value="0")
    ttk.Spinbox(opt, from_=0, to=8192, increment=320, textvariable=edge_var,
                width=7).grid(row=0, column=6, sticky="w")
    ttk.Label(opt, text="px（0=不缩放）", foreground="#888").grid(row=0, column=7, sticky="w", padx=(4, 0))

    ttk.Label(opt, text="输出目录").grid(row=1, column=0, sticky="w", pady=(8, 0))
    out_var = tk.StringVar(value="")
    out_entry = ttk.Entry(opt, textvariable=out_var, width=52)
    out_entry.grid(row=1, column=1, columnspan=5, sticky="we", padx=(6, 4), pady=(8, 0))

    def pick_out():
        d = filedialog.askdirectory(title="选择输出目录")
        if d:
            out_var.set(d)

    ttk.Button(opt, text="浏览…", command=pick_out).grid(row=1, column=6, sticky="w", pady=(8, 0))
    ttk.Label(opt, text="留空=保存到每个图片所在目录", foreground="#888").grid(
        row=1, column=7, sticky="w", padx=(4, 0), pady=(8, 0))

    opt.columnconfigure(5, weight=1)

    # ---- 底部 ----
    bottom = ttk.Frame(root, padding=(P(12), P(4), P(12), P(10)))
    bottom.pack(fill="x")
    progress = ttk.Progressbar(bottom, mode="determinate")
    progress.pack(fill="x", pady=(0, 6))
    status = ttk.Label(bottom, text="就绪。可以把图片/文件夹直接拖进窗口，或拖到程序图标上。")
    status.pack(side="left")
    btn_open = ttk.Button(bottom, text="打开输出目录", state="disabled")
    btn_open.pack(side="right", padx=(6, 0))
    btn_go = ttk.Button(bottom, text="开始压缩")
    btn_go.pack(side="right")

    # ---- 逻辑 ----
    def refresh():
        tv.delete(*tv.get_children())
        for f in files:
            try:
                sz = os.path.getsize(f)
            except OSError:
                sz = 0
            tv.insert("", "end", values=(os.path.basename(f), human(sz), "-", "-"))
        status.configure(text=f"已选择 {len(files)} 张图片")

    def add_files():
        if busy:
            return
        paths = filedialog.askopenfilenames(
            title="选择图片",
            filetypes=[("图片", "*.jpg *.jpeg *.png *.webp *.bmp *.tif *.tiff"), ("全部", "*.*")],
        )
        if paths:
            files.extend([p for p in paths if p.lower().endswith(SUPPORTED)])
            refresh()

    def add_dir():
        if busy:
            return
        d = filedialog.askdirectory(title="选择文件夹")
        if d:
            found = iter_images([d])
            if not found:
                messagebox.showinfo(APP_NAME, "这个文件夹里没有找到支持的图片。")
                return
            files.extend(found)
            refresh()

    def clear():
        if busy:
            return
        files.clear()
        refresh()
        progress["value"] = 0
        btn_open.configure(state="disabled")

    def poll():
        try:
            while True:
                kind, payload = q.get_nowait()
                if kind == "log":
                    status.configure(text=payload)
                elif kind == "row":
                    name, a, b = payload
                    tv.insert("", "end", values=(name, human(a), human(b), f"-{(1 - b / a) * 100:.0f}%"))
                elif kind == "prog":
                    progress["value"] = payload
                elif kind == "done":
                    finish(payload)
        except queue.Empty:
            pass
        root.after(80, poll)

    def finish(result):
        nonlocal busy
        busy = False
        btn_go.configure(state="normal")
        done, skipped, errors = result
        total_a = sum(d[1] for d in done)
        total_b = sum(d[2] for d in done)
        tv.delete(*tv.get_children())
        for name, a, b in done:
            tv.insert("", "end", values=(name, human(a), human(b), f"-{(1 - b / a) * 100:.0f}%"))
        if done:
            pct = (1 - total_b / total_a) * 100 if total_a else 0
            status.configure(
                text=f"完成：{len(done)} 张  {human(total_a)} -> {human(total_b)}  节省 {pct:.0f}%"
                     + (f"   （{len(skipped)} 张已是最优）" if skipped else "")
                     + (f"   （{len(errors)} 张失败）" if errors else "")
            )
            btn_open.configure(state="normal")
        else:
            status.configure(
                text=f"没有需要压缩的文件" + (f"，{len(errors)} 张失败" if errors else "（都已是最优）")
            )

    def start():
        nonlocal busy
        if busy:
            return
        if not files:
            messagebox.showinfo(APP_NAME, "先添加图片，或者把图片/文件夹直接拖进窗口。")
            return
        busy = True
        btn_go.configure(state="disabled")
        tv.delete(*tv.get_children())
        progress["value"] = 0
        progress["maximum"] = len(files)
        out_dir = out_var.get().strip() or None
        fmt = FMT_MAP.get(fmt_var.get(), "JPEG")
        quality = int(q_var.get())
        try:
            max_edge = int(edge_var.get() or 0)
        except ValueError:
            max_edge = 0
        snapshot = list(files)

        def worker2():
            def log(msg):
                q.put(("log", msg))

            total = len(snapshot)
            done, skipped, errors = [], [], []
            for i, f in enumerate(snapshot, 1):
                try:
                    outp, a, b = compress_one(f, out_dir, fmt, quality, max_edge)
                    if outp:
                        done.append((os.path.basename(f), a, b))
                        q.put(("row", (os.path.basename(f), a, b)))
                        log(f"[{i}/{total}] {os.path.basename(f)}  {human(a)} -> {human(b)}")
                    else:
                        skipped.append(f)
                        log(f"[{i}/{total}] {os.path.basename(f)}  已是最优，跳过")
                except Exception as e:
                    errors.append((f, str(e)))
                    log(f"[{i}/{total}] {os.path.basename(f)}  失败：{e}")
                q.put(("prog", i))
            q.put(("done", (done, skipped, errors)))

        threading.Thread(target=worker2, daemon=True).start()

    btn_add.configure(command=add_files)
    btn_dir.configure(command=add_dir)
    btn_clear.configure(command=clear)
    btn_go.configure(command=start)

    def open_out():
        d = out_var.get().strip()
        if not d:
            d = os.path.dirname(os.path.abspath(files[0])) if files else os.getcwd()
        try:
            os.startfile(d)
        except Exception as e:
            messagebox.showerror(APP_NAME, f"打开失败：{e}")

    btn_open.configure(command=open_out)

    # ---- 把图片/文件夹拖进窗口 ----
    def add_dropped(paths):
        if busy:
            status.configure(text="正在压缩，等这一轮结束再拖新的进来。")
            return
        found = iter_images(paths)
        if not found:
            messagebox.showinfo(APP_NAME, "拖进来的内容里没有找到支持的图片。")
            return
        new = [p for p in found if p not in files]
        if not new:
            status.configure(text=f"这些图片已经在列表里了（{len(found)} 张）")
            return
        files.extend(new)
        refresh()
        status.configure(text=f"拖入 {len(new)} 张，共 {len(files)} 张待压缩")

    drop_target = FileDropTarget(root, lambda paths: root.after(1, lambda: add_dropped(paths)))
    root._imgzip_drop = drop_target  # 保住引用，防止回调被 GC

    refresh()
    poll()
    root.mainloop()


def resource_path(name):
    base = getattr(sys, "_MEIPASS", os.path.dirname(os.path.abspath(__file__)))
    return os.path.join(base, name)


# ---------------- 入口 ----------------

def main():
    args = [a for a in sys.argv[1:] if a.strip()]
    if not args:
        gui()
        return

    paths = iter_images(args)
    if not paths:
        show_msg("没有找到可压缩的图片", "拖入的文件里没有支持格式（JPG/PNG/WebP/BMP/TIFF）。")
        return

    done, skipped, errors = run_batch(
        args, out_dir=None, fmt="JPEG", quality=88, max_edge=0,
        log=lambda m: print(m),
    )
    ta = sum(d[1] for d in done)
    tb = sum(d[2] for d in done)
    lines = [f"共处理 {len(paths)} 张：成功 {len(done)}，跳过 {len(skipped)}，失败 {len(errors)}"]
    if done:
        lines.append(f"体积 {human(ta)} -> {human(tb)}，节省 {(1 - tb / ta) * 100:.0f}%")
        lines.append("")
        for name, a, b in done[:12]:
            lines.append(f"  {name}  {human(a)} -> {human(b)}")
        if len(done) > 12:
            lines.append(f"  … 还有 {len(done) - 12} 张")
        lines.append("")
        lines.append("输出位置：与原图同目录，文件名带" + AUTO_SUFFIX)
    if errors:
        lines.append("")
        for name, err in errors[:5]:
            lines.append(f"  失败 {name}: {err[:60]}")
    show_msg("压缩完成", "\n".join(lines))


def show_msg(title, text):
    if os.environ.get("IMGZIP_SILENT"):
        print(f"[{title}] {text}")
        return
    try:
        import ctypes
        ctypes.windll.user32.MessageBoxW(0, text, title, 0x40)
    except Exception:
        print(f"[{title}] {text}")


if __name__ == "__main__":
    main()
