/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';

/** 输出格式 */
export class ZipFormat {
  static readonly JPEG: string = 'JPEG';
  static readonly KEEP: string = 'KEEP';
  static readonly WEBP: string = 'WEBP';
  static readonly PNG: string = 'PNG';
}

export interface CompressOptions {
  format: string;
  quality: number;
  maxEdge: number;
}

export interface ImageMeta {
  name: string;
  size: number;
  width: number;
  height: number;
}

export interface CompressResult {
  /** false 表示压缩后没有变小（或失败），不产出文件 */
  ok: boolean;
  outPath: string;
  outTitle: string;
  outExt: string;
  origSize: number;
  newSize: number;
  width: number;
  height: number;
  error: string;
}

export interface AlbumTarget {
  path: string;
  title: string;
  ext: string;
}

/**
 * 图片压缩服务（对应桌面版 imgzip.py 的 compress_one / run_batch）
 * 差异：手机端没有“输出目录”概念，压缩结果先落到应用缓存，再通过系统
 * 相册创建对话框保存到图库。
 */
export class ImageZipService {
  private ctx: common.Context;
  private outDir: string;

  constructor(ctx: common.Context) {
    this.ctx = ctx;
    this.outDir = `${ctx.cacheDir}/imgzip`;
    if (!fs.accessSync(this.outDir)) {
      fs.mkdirSync(this.outDir);
    }
  }

  /** 拉起系统图库选择器，返回图片 uri 列表 */
  async pick(maxCount: number): Promise<string[]> {
    const options = new photoAccessHelper.PhotoSelectOptions();
    options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
    options.maxSelectNumber = maxCount;
    const picker = new photoAccessHelper.PhotoViewPicker();
    const result = await picker.select(options);
    return result.photoUris;
  }

  /** 读取原图基础信息（文件名 / 体积 / 像素尺寸） */
  async getMeta(uri: string): Promise<ImageMeta> {
    const meta: ImageMeta = { name: this.nameFromUri(uri), size: 0, width: 0, height: 0 };
    let file: fs.File | undefined = undefined;
    let source: image.ImageSource | undefined = undefined;
    try {
      file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      meta.size = fs.statSync(file.fd).size;
      source = image.createImageSource(file.fd);
      const info: image.ImageInfo = await source.getImageInfo();
      meta.width = info.size.width;
      meta.height = info.size.height;
    } finally {
      if (source !== undefined) {
        await source.release();
      }
      if (file !== undefined) {
        fs.closeSync(file);
      }
    }
    return meta;
  }

  /**
   * 压缩单张图片。
   * 与桌面版一致：压缩后体积没有变小的结果会被丢弃，标记为“已是最优”。
   */
  async compress(uri: string, displayName: string, opt: CompressOptions): Promise<CompressResult> {
    const res: CompressResult = {
      ok: false,
      outPath: '',
      outTitle: '',
      outExt: 'jpg',
      origSize: 0,
      newSize: 0,
      width: 0,
      height: 0,
      error: ''
    };
    let file: fs.File | undefined = undefined;
    let source: image.ImageSource | undefined = undefined;
    let pixelMap: image.PixelMap | undefined = undefined;
    let flattenMap: image.PixelMap | undefined = undefined;
    let packer: image.ImagePacker | undefined = undefined;
    let outPath: string = '';
    try {
      file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      res.origSize = fs.statSync(file.fd).size;
      source = image.createImageSource(file.fd);
      const info: image.ImageInfo = await source.getImageInfo();
      const srcW: number = info.size.width;
      const srcH: number = info.size.height;

      // 长边限制
      let targetW: number = srcW;
      let targetH: number = srcH;
      const longEdge: number = Math.max(srcW, srcH);
      if (opt.maxEdge > 0 && longEdge > opt.maxEdge) {
        const ratio: number = opt.maxEdge / longEdge;
        targetW = Math.max(1, Math.round(srcW * ratio));
        targetH = Math.max(1, Math.round(srcH * ratio));
      }
      res.width = targetW;
      res.height = targetH;

      const decodeOption: image.DecodingOptions = {};
      if (targetW !== srcW || targetH !== srcH) {
        decodeOption.desiredSize = { width: targetW, height: targetH };
      }
      pixelMap = await source.createPixelMap(decodeOption);

      const ext: string = this.resolveExt(opt.format, displayName);
      const mime: string = this.mimeOf(ext);

      // 透明图转 JPEG 时垫白底，避免透明区域变黑
      let packSource: image.PixelMap = pixelMap;
      if (ext === 'jpg' && info.alphaType !== image.AlphaType.OPAQUE) {
        flattenMap = this.flattenWhite(pixelMap, targetW, targetH);
        packSource = flattenMap;
      }

      const packOption: image.PackingOption = {
        format: mime,
        quality: ext === 'png' ? 100 : Math.min(100, Math.max(1, Math.round(opt.quality)))
      };
      packer = image.createImagePacker();
      const buffer: ArrayBuffer = await packer.packToData(packSource, packOption);

      const nameInfo: OutName = this.buildOutName(displayName, ext);
      outPath = `${this.outDir}/${nameInfo.fileName}`;
      const outFile: fs.File = fs.openSync(outPath, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
      try {
        fs.writeSync(outFile.fd, buffer);
      } finally {
        fs.closeSync(outFile);
      }

      const newSize: number = buffer.byteLength;
      res.outExt = ext;
      res.outTitle = nameInfo.title;
      if (newSize <= 0 || newSize >= res.origSize) {
        // 没有收益，丢弃输出
        this.safeUnlink(outPath);
        outPath = '';
        res.newSize = res.origSize;
        res.outPath = '';
        res.ok = false;
        return res;
      }
      res.ok = true;
      res.newSize = newSize;
      res.outPath = outPath;
      return res;
    } catch (err) {
      const e = err as BusinessError;
      res.error = e.message !== undefined && e.message.length > 0 ? e.message : `错误码 ${e.code}`;
      if (outPath.length > 0) {
        this.safeUnlink(outPath);
      }
      return res;
    } finally {
      if (packer !== undefined) {
        await packer.release();
      }
      if (flattenMap !== undefined) {
        await flattenMap.release();
      }
      if (pixelMap !== undefined) {
        await pixelMap.release();
      }
      if (source !== undefined) {
        await source.release();
      }
      if (file !== undefined) {
        fs.closeSync(file);
      }
    }
  }

  /** 统一保存到系统相册（一次弹窗，批量写入） */
  async saveToAlbum(targets: AlbumTarget[]): Promise<number> {
    if (targets.length === 0) {
      return 0;
    }
    const helper = photoAccessHelper.getPhotoAccessHelper(this.ctx);
    const srcUris: string[] = [];
    const configs: photoAccessHelper.PhotoCreationConfig[] = [];
    for (let i = 0; i < targets.length; i++) {
      srcUris.push(fileUri.getUriFromPath(targets[i].path));
      const config: photoAccessHelper.PhotoCreationConfig = {
        title: targets[i].title,
        fileNameExtension: targets[i].ext,
        photoType: photoAccessHelper.PhotoType.IMAGE
      };
      configs.push(config);
    }
    const destUris: string[] = await helper.showAssetsCreationDialog(srcUris, configs);
    if (destUris.length === 0) {
      // 用户在弹窗中取消，未创建任何媒体资源
      return 0;
    }
    let saved: number = 0;
    let lastError: string = '';
    const count: number = Math.min(destUris.length, targets.length);
    for (let i = 0; i < count; i++) {
      let src: fs.File | undefined = undefined;
      let dest: fs.File | undefined = undefined;
      try {
        // 弹窗只授予目标 uri 的写权限，必须以 WRITE_ONLY 打开
        src = fs.openSync(targets[i].path, fs.OpenMode.READ_ONLY);
        dest = fs.openSync(destUris[i], fs.OpenMode.WRITE_ONLY);
        fs.copyFileSync(src.fd, dest.fd);
        saved++;
      } catch (err) {
        const e = err as BusinessError;
        lastError = e.message !== undefined && e.message.length > 0 ? e.message : `错误码 ${e.code}`;
      } finally {
        if (src !== undefined) {
          fs.closeSync(src);
        }
        if (dest !== undefined) {
          fs.closeSync(dest);
        }
      }
    }
    if (saved === 0 && lastError.length > 0) {
      throw new Error(`写入相册失败：${lastError}`);
    }
    return saved;
  }

  /** 清空缓存输出 */
  clearCache(): void {
    try {
      const names: string[] = fs.listFileSync(this.outDir);
      for (let i = 0; i < names.length; i++) {
        this.safeUnlink(`${this.outDir}/${names[i]}`);
      }
    } catch (err) {
      // 缓存清理失败不影响主流程
    }
  }

  private resolveExt(format: string, name: string): string {
    if (format === ZipFormat.KEEP) {
      const lower: string = name.toLowerCase();
      if (lower.endsWith('.png')) {
        return 'png';
      }
      if (lower.endsWith('.webp')) {
        return 'webp';
      }
      return 'jpg';
    }
    if (format === ZipFormat.WEBP) {
      return 'webp';
    }
    if (format === ZipFormat.PNG) {
      return 'png';
    }
    return 'jpg';
  }

  private mimeOf(ext: string): string {
    if (ext === 'png') {
      return 'image/png';
    }
    if (ext === 'webp') {
      return 'image/webp';
    }
    return 'image/jpeg';
  }

  /** 透明像素垫白底（桌面版 to_rgb 的手机实现） */
  private flattenWhite(source: image.PixelMap, width: number, height: number): image.PixelMap {
    const canvas = new OffscreenCanvas(width, height);
    const context = canvas.getContext('2d');
    context.fillStyle = '#FFFFFF';
    context.fillRect(0, 0, width, height);
    context.drawImage(source, 0, 0, width, height);
    return context.getPixelMap(0, 0, width, height);
  }

  /** 输出名：原名_压缩.ext，并做重名递增处理 */
  private buildOutName(displayName: string, ext: string): OutName {
    let stem: string = displayName;
    const dot: number = stem.lastIndexOf('.');
    if (dot > 0) {
      stem = stem.substring(0, dot);
    }
    if (stem.length === 0) {
      stem = 'image';
    }
    const base: string = `${stem}_压缩`;
    let fileName: string = `${base}.${ext}`;
    let index: number = 2;
    while (fs.accessSync(`${this.outDir}/${fileName}`)) {
      fileName = `${base} (${index}).${ext}`;
      index++;
    }
    const result: OutName = { fileName: fileName, title: base };
    return result;
  }

  private nameFromUri(uri: string): string {
    let clean: string = uri;
    const query: number = clean.indexOf('?');
    if (query > 0) {
      clean = clean.substring(0, query);
    }
    const slash: number = clean.lastIndexOf('/');
    let name: string = slash >= 0 ? clean.substring(slash + 1) : clean;
    try {
      name = decodeURIComponent(name);
    } catch (err) {
      // 保留原始名称
    }
    return name.length > 0 ? name : 'image';
  }

  private safeUnlink(path: string): void {
    try {
      if (fs.accessSync(path)) {
        fs.unlinkSync(path);
      }
    } catch (err) {
      // 忽略删除失败
    }
  }
}

interface OutName {
  fileName: string;
  title: string;
}
