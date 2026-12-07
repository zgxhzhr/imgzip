/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { AlbumTarget, CompressOptions, ImageMeta, ImageZipService, ZipFormat } from '../services/ImageZipService';
import { Theme } from '../common/Theme';

const MAX_PICK: number = 40;

class ZipItem {
  id: number = 0;
  uri: string = '';
  name: string = '';
  origSize: number = 0;
  newSize: number = 0;
  width: number = 0;
  height: number = 0;
  outPath: string = '';
  outTitle: string = '';
  outExt: string = 'jpg';
  /** idle | running | done | optimal | error */
  status: string = 'idle';
  message: string = '';
}

@Entry
@Component
struct Index {
  @State items: ZipItem[] = [];
  @State format: string = ZipFormat.JPEG;
  @State quality: number = 88;
  @State maxEdge: number = 0;
  @State busy: boolean = false;
  @State saving: boolean = false;
  @State progress: number = 0;
  @State total: number = 0;
  @State dirty: boolean = false;

  private service: ImageZipService | null = null;
  private seqNum: number = 1;

  aboutToAppear(): void {
    const ctx = getContext(this) as common.UIAbilityContext;
    this.service = new ImageZipService(ctx);
  }

  build() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 170,
          colors: [[Theme.BG_TOP, 0.0], ['#0A0D10', 0.4], ['#07080B', 1.0]]
        })

      Scroll() {
        Column({ space: 16 }) {
          this.HeroBar()
          this.StatRow()
          this.SettingsCard()
          this.ProgressCard()
          this.PrimaryAction()
          this.SecondaryActions()
          this.ListHeader()

          if (this.items.length === 0) {
            this.EmptyCard()
          } else {
            ForEach(this.items, (item: ZipItem) => {
              this.ItemCard(item)
            }, (item: ZipItem) => `${item.id}_${item.status}_${item.newSize}_${item.width}x${item.height}`)
          }

          Text('全部压缩在设备本地完成，图片不会上传网络；输出统一命名为「原名_压缩」，体积未变小的结果会自动丢弃。')
            .fontSize(11)
            .fontColor(Theme.TEXT_MUTED)
            .lineHeight(17)
            .width('100%')
            .margin({ top: 6, bottom: 30 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 18, right: 18, top: 52 })
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.BG)
  }

  // ---------------- 顶部 ----------------

  @Builder
  HeroBar() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Text('BATCH')
          .fontSize(10)
          .fontWeight(FontWeight.Bold)
          .fontColor(Theme.ACCENT_TEXT)
          .backgroundColor(Theme.ACCENT)
          .borderRadius(6)
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
        Text('LOCAL · OFFLINE')
          .fontSize(10)
          .fontColor(Theme.TEXT_SUB)
          .letterSpacing(1)
      }

      Row() {
        Column({ space: 6 }) {
          Text('ImgZip')
            .fontSize(34)
            .fontWeight(FontWeight.Bold)
            .fontColor(Theme.TEXT)
          Text('批量压缩 · 画质可调 · 原图保留')
            .fontSize(13)
            .fontColor(Theme.TEXT_SUB)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Stack() {
          Circle()
            .width(52)
            .height(52)
            .fill(Theme.ACCENT_SOFT)
          Text('⇣')
            .fontSize(24)
            .fontColor(Theme.ACCENT)
        }
      }
      .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  @Builder
  StatRow() {
    Row({ space: 10 }) {
      this.StatCell('已选图片', `${this.items.length}`, false)
      this.StatCell('压缩成功', `${this.countDone()}`, false)
      this.StatCell('累计节省', this.savedLabel(), true)
    }
    .width('100%')
  }

  @Builder
  StatCell(label: string, value: string, accent: boolean) {
    Column({ space: 4 }) {
      Text(label)
        .fontSize(11)
        .fontColor(Theme.TEXT_MUTED)
      Text(value)
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(accent ? Theme.ACCENT : Theme.TEXT)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 13, right: 8, top: 12, bottom: 12 })
    .backgroundColor(Theme.SURFACE)
    .borderRadius(14)
    .border({ width: 1, color: Theme.STROKE })
  }

  // ---------------- 参数区 ----------------

  @Builder
  SettingsCard() {
    Column({ space: 11 }) {
      Row() {
        Text('输出设置')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.TEXT)
        Blank()
        Text('本地处理')
          .fontSize(10)
          .fontColor(Theme.ACCENT)
      }
      .width('100%')

      Divider().color(Theme.STROKE)

      Text('输出格式')
        .fontSize(12)
        .fontColor(Theme.TEXT_SUB)

      Flex({ wrap: FlexWrap.Wrap }) {
        this.FormatChip(ZipFormat.JPEG, 'JPEG')
        this.FormatChip(ZipFormat.KEEP, '保持原格式')
        this.FormatChip(ZipFormat.WEBP, 'WebP')
        this.FormatChip(ZipFormat.PNG, 'PNG')
      }
      .width('100%')

      Text(this.formatHint())
        .fontSize(11)
        .fontColor(Theme.TEXT_MUTED)

      Divider().color(Theme.STROKE)

      Row() {
        Column({ space: 2 }) {
          Text('画质')
            .fontSize(13)
            .fontColor(Theme.TEXT)
          Text(this.format === ZipFormat.PNG ? 'PNG 无损输出，画质参数不生效' : '数值越高越清晰，体积也越大')
            .fontSize(10)
            .fontColor(Theme.TEXT_MUTED)
        }
        .alignItems(HorizontalAlign.Start)

        Blank()

        Text(`${this.quality}`)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.format === ZipFormat.PNG ? Theme.TEXT_MUTED : Theme.ACCENT)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Slider({
        value: this.quality,
        min: 40,
        max: 100,
        step: 1,
        style: SliderStyle.OutSet
      })
        .width('100%')
        .selectedColor(this.format === ZipFormat.PNG ? Theme.TEXT_MUTED : Theme.ACCENT)
        .trackColor(Theme.SURFACE_ALT)
        .blockColor(Theme.TEXT)
        .trackThickness(4)
        .enabled(this.format !== ZipFormat.PNG)
        .onChange((value: number) => {
          this.quality = Math.round(value);
          this.dirty = this.countDone() > 0;
        })

      Divider().color(Theme.STROKE)

      Row() {
        Text('最长边限制')
          .fontSize(13)
          .fontColor(Theme.TEXT)
        Blank()
        Text('像素')
          .fontSize(10)
          .fontColor(Theme.TEXT_MUTED)
      }
      .width('100%')

      Flex({ wrap: FlexWrap.Wrap }) {
        this.EdgeChip(0, '不缩放')
        this.EdgeChip(4096, '4096')
        this.EdgeChip(2560, '2560')
        this.EdgeChip(1920, '1920')
        this.EdgeChip(1280, '1280')
      }
      .width('100%')

      if (this.dirty) {
        Text('参数已变更，点击「重新压缩」应用到全部图片')
          .fontSize(11)
          .fontColor(Theme.WARN)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(16)
    .backgroundColor(Theme.SURFACE)
    .borderRadius(20)
    .border({ width: 1, color: Theme.STROKE })
  }

  @Builder
  FormatChip(key: string, label: string) {
    Text(label)
      .fontSize(13)
      .fontColor(this.format === key ? Theme.ACCENT_TEXT : Theme.TEXT_SUB)
      .fontWeight(this.format === key ? FontWeight.Medium : FontWeight.Normal)
      .backgroundColor(this.format === key ? Theme.ACCENT : Theme.SURFACE_ALT)
      .borderRadius(10)
      .border({ width: 1, color: this.format === key ? Theme.ACCENT : Theme.STROKE })
      .padding({ left: 13, right: 13, top: 7, bottom: 7 })
      .margin({ right: 8, bottom: 8 })
      .onClick(() => {
        this.format = key;
        this.dirty = this.countDone() > 0;
      })
  }

  @Builder
  EdgeChip(value: number, label: string) {
    Text(label)
      .fontSize(12)
      .fontColor(this.maxEdge === value ? Theme.ACCENT : Theme.TEXT_SUB)
      .backgroundColor(this.maxEdge === value ? Theme.ACCENT_SOFT : Theme.SURFACE_ALT)
      .borderRadius(9)
      .border({ width: 1, color: this.maxEdge === value ? Theme.ACCENT_DIM : Theme.STROKE })
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .margin({ right: 8, bottom: 8 })
      .onClick(() => {
        this.maxEdge = value;
        this.dirty = this.countDone() > 0;
      })
  }

  // ---------------- 进度与操作 ----------------

  @Builder
  ProgressCard() {
    if (this.busy) {
      Column({ space: 8 }) {
        Row() {
          Text(`正在压缩 ${this.progress}/${this.total}`)
            .fontSize(12)
            .fontColor(Theme.TEXT)
          Blank()
          Text(`${this.percentValue()}%`)
            .fontSize(12)
            .fontColor(Theme.ACCENT)
        }
        .width('100%')

        Row() {
          Row()
            .height('100%')
            .borderRadius(3)
            .width(`${Math.max(2, this.percentValue())}%`)
            .linearGradient({ angle: 90, colors: [['#2FD08F', 0.0], ['#6EF2BB', 1.0]] })
        }
        .width('100%')
        .height(6)
        .borderRadius(3)
        .backgroundColor('#1E252E')
      }
      .width('100%')
      .padding(14)
      .backgroundColor(Theme.SURFACE)
      .borderRadius(14)
      .border({ width: 1, color: Theme.STROKE })
    }
  }

  @Builder
  PrimaryAction() {
    Button() {
      Row({ space: 8 }) {
        if (this.busy) {
          LoadingProgress()
            .width(18)
            .height(18)
            .color(Theme.ACCENT_TEXT)
        }
        Text(this.busy ? '压缩中…' : (this.countDone() > 0 ? '重新压缩' : '开始压缩'))
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.ACCENT_TEXT)
      }
    }
    .width('100%')
    .height(52)
    .borderRadius(16)
    .linearGradient({ angle: 95, colors: [['#6EF2BB', 0.0], ['#2FD08F', 1.0]] })
    .enabled(!this.busy && this.items.length > 0)
    .opacity(this.items.length > 0 ? 1 : 0.4)
    .onClick(() => {
      this.onCompress();
    })
  }

  @Builder
  SecondaryActions() {
    Row({ space: 10 }) {
      this.GhostButton('选择图片', 'pick')
      this.GhostButton(this.saving ? '保存中…' : '保存到相册', 'save')
      this.GhostButton('清除图片', 'clear')
    }
    .width('100%')
  }

  @Builder
  GhostButton(label: string, act: string) {
    Row() {
      Text(label)
        .fontSize(13)
        .fontColor(act === 'clear' ? Theme.TEXT_SUB : Theme.TEXT)
        .maxLines(1)
    }
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .height(44)
    .borderRadius(13)
    .backgroundColor(Theme.SURFACE)
    .border({ width: 1, color: Theme.STROKE })
    .opacity(this.busy || this.saving ? 0.5 : 1)
    .onClick(() => {
      if (act === 'pick') {
        this.onPick();
      } else if (act === 'save') {
        this.onSave();
      } else {
        this.onClear();
      }
    })
  }

  // ---------------- 列表 ----------------

  @Builder
  ListHeader() {
    Row() {
      Text('图片列表')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.TEXT)
      Text(`${this.items.length}`)
        .fontSize(11)
        .fontColor(Theme.TEXT_SUB)
        .backgroundColor(Theme.SURFACE_ALT)
        .borderRadius(8)
        .padding({ left: 7, right: 7, top: 2, bottom: 2 })
        .margin({ left: 8 })
      Blank()
      if (this.countDone() > 0) {
        Text(`节省 ${this.savedLabel()}`)
          .fontSize(11)
          .fontColor(Theme.ACCENT)
      }
    }
    .width('100%')
    .margin({ top: 4 })
  }

  @Builder
  EmptyCard() {
    Column({ space: 8 }) {
      Text('+')
        .fontSize(26)
        .fontColor(Theme.TEXT_MUTED)
      Text('还没有添加图片')
        .fontSize(14)
        .fontColor(Theme.TEXT_SUB)
      Text(`支持 JPG / PNG / WebP / BMP / HEIF，一次最多 ${MAX_PICK} 张`)
        .fontSize(11)
        .fontColor(Theme.TEXT_MUTED)
        .textAlign(TextAlign.Center)
      Button('选择图片')
        .fontSize(13)
        .fontColor(Theme.ACCENT)
        .backgroundColor(Theme.ACCENT_SOFT)
        .height(36)
        .borderRadius(11)
        .margin({ top: 8 })
        .onClick(() => {
          this.onPick();
        })
    }
    .width('100%')
    .padding({ top: 32, bottom: 32 })
    .alignItems(HorizontalAlign.Center)
    .borderRadius(18)
    .border({ width: 1, color: Theme.STROKE, style: BorderStyle.Dashed })
  }

  @Builder
  ItemCard(item: ZipItem) {
    Row({ space: 12 }) {
      Image(item.uri)
        .width(54)
        .height(54)
        .borderRadius(12)
        .objectFit(ImageFit.Cover)
        .backgroundColor(Theme.SURFACE_ALT)

      Column({ space: 5 }) {
        Text(item.name)
          .fontSize(13)
          .fontColor(Theme.TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Row({ space: 6 }) {
          if (item.status === 'done') {
            Text(Theme.bytes(item.origSize))
              .fontSize(11)
              .fontColor(Theme.TEXT_MUTED)
              .decoration({ type: TextDecorationType.LineThrough, color: Theme.TEXT_MUTED })
            Text('→')
              .fontSize(11)
              .fontColor(Theme.TEXT_MUTED)
            Text(Theme.bytes(item.newSize))
              .fontSize(11)
              .fontColor(Theme.TEXT)
          } else {
            Text(Theme.bytes(item.origSize))
              .fontSize(11)
              .fontColor(Theme.TEXT_SUB)
          }
          if (item.width > 0) {
            Text(`· ${item.width}×${item.height}`)
              .fontSize(10)
              .fontColor(Theme.TEXT_MUTED)
          }
        }

        if (item.status === 'error' && item.message.length > 0) {
          Text(item.message)
            .fontSize(10)
            .fontColor(Theme.DANGER)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      this.StatusBadge(item)
    }
    .width('100%')
    .padding(12)
    .alignItems(VerticalAlign.Center)
    .backgroundColor(Theme.SURFACE)
    .borderRadius(16)
    .border({ width: 1, color: item.status === 'running' ? Theme.ACCENT_DIM : Theme.STROKE })
  }

  @Builder
  StatusBadge(item: ZipItem) {
    if (item.status === 'done') {
      Column({ space: 2 }) {
        Text(`-${Theme.percent(item.origSize, item.newSize)}%`)
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(Theme.ACCENT)
        Text('已压缩')
          .fontSize(9)
          .fontColor(Theme.TEXT_MUTED)
      }
      .padding({ left: 8, right: 8, top: 6, bottom: 6 })
      .backgroundColor(Theme.ACCENT_SOFT)
      .borderRadius(10)
    } else if (item.status === 'running') {
      Column({ space: 3 }) {
        LoadingProgress()
          .width(16)
          .height(16)
          .color(Theme.ACCENT)
        Text('压缩中')
          .fontSize(9)
          .fontColor(Theme.ACCENT)
      }
      .width(52)
    } else if (item.status === 'optimal') {
      Text('已最优')
        .fontSize(10)
        .fontColor(Theme.TEXT_MUTED)
        .padding({ left: 8, right: 8, top: 5, bottom: 5 })
        .backgroundColor(Theme.SURFACE_ALT)
        .borderRadius(8)
    } else if (item.status === 'error') {
      Text('失败')
        .fontSize(10)
        .fontColor(Theme.DANGER)
        .padding({ left: 9, right: 9, top: 5, bottom: 5 })
        .backgroundColor('#2A1417')
        .borderRadius(8)
    } else {
      Text('待压缩')
        .fontSize(10)
        .fontColor(Theme.TEXT_MUTED)
    }
  }

  // ---------------- 逻辑 ----------------

  private async onPick(): Promise<void> {
    const svc = this.service;
    if (this.busy || svc === null) {
      return;
    }
    if (this.items.length >= MAX_PICK) {
      this.toast(`一次最多处理 ${MAX_PICK} 张图片`);
      return;
    }
    try {
      const uris: string[] = await svc.pick(MAX_PICK - this.items.length);
      if (uris.length === 0) {
        return;
      }
      const additions: ZipItem[] = [];
      for (let i = 0; i < uris.length; i++) {
        const uri: string = uris[i];
        if (this.hasUri(uri)) {
          continue;
        }
        const meta: ImageMeta = await this.readMetaSafe(svc, uri);
        const item = new ZipItem();
        item.id = this.seqNum;
        this.seqNum++;
        item.uri = uri;
        item.name = meta.name;
        item.origSize = meta.size;
        item.width = meta.width;
        item.height = meta.height;
        additions.push(item);
      }
      if (additions.length === 0) {
        this.toast('这些图片已经在列表中了');
        return;
      }
      this.items = this.items.concat(additions);
      this.toast(`已添加 ${additions.length} 张图片`);
    } catch (err) {
      const e = err as BusinessError;
      this.toast(`选择图片失败：${e.message}`);
    }
  }

  private async readMetaSafe(svc: ImageZipService, uri: string): Promise<ImageMeta> {
    try {
      return await svc.getMeta(uri);
    } catch (err) {
      const fallback: ImageMeta = { name: '未知图片', size: 0, width: 0, height: 0 };
      return fallback;
    }
  }

  private async onCompress(): Promise<void> {
    const svc = this.service;
    if (this.busy || svc === null) {
      return;
    }
    if (this.items.length === 0) {
      this.toast('请先选择图片');
      return;
    }
    this.busy = true;
    this.progress = 0;
    this.total = this.items.length;
    const options: CompressOptions = {
      format: this.format,
      quality: this.quality,
      maxEdge: this.maxEdge
    };

    for (let i = 0; i < this.items.length; i++) {
      this.updateStatus(i, 'running', '');
      await this.sleep(16);
      try {
        const result = await svc.compress(this.items[i].uri, this.items[i].name, options);
        const it = this.items[i];
        it.origSize = result.origSize;
        it.width = result.width;
        it.height = result.height;
        it.newSize = result.newSize;
        it.outPath = result.outPath;
        it.outTitle = result.outTitle;
        it.outExt = result.outExt;
        it.message = result.error;
        if (result.ok) {
          it.status = 'done';
        } else if (result.error.length > 0) {
          it.status = 'error';
        } else {
          it.status = 'optimal';
        }
        this.items = this.items.slice();
      } catch (err) {
        const e = err as BusinessError;
        this.updateStatus(i, 'error', e.message);
      }
      this.progress = i + 1;
    }

    this.busy = false;
    this.dirty = false;
    const done: number = this.countDone();
    if (done > 0) {
      this.toast(`压缩完成 ${done} 张，累计节省 ${this.savedLabel()}`);
    } else {
      this.toast('这些图片已经足够小，没有产生更小文件');
    }
  }

  private async onSave(): Promise<void> {
    const svc = this.service;
    if (this.saving || svc === null || this.busy) {
      return;
    }
    const targets: AlbumTarget[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it = this.items[i];
      if (it.status === 'done' && it.outPath.length > 0) {
        const target: AlbumTarget = { path: it.outPath, title: it.outTitle, ext: it.outExt };
        targets.push(target);
      }
    }
    if (targets.length === 0) {
      this.toast('还没有压缩完成的图片');
      return;
    }
    this.saving = true;
    try {
      const count: number = await svc.saveToAlbum(targets);
      if (count === 0) {
        this.toast('未保存任何图片，可能已取消');
      } else if (count < targets.length) {
        this.toast(`已保存 ${count} 张，另有 ${targets.length - count} 张失败`);
      } else {
        this.toast(`已保存 ${count} 张到相册`);
      }
    } catch (err) {
      const e = err as BusinessError;
      this.toast(`保存失败：${e.message}`);
    } finally {
      this.saving = false;
    }
  }

  private onClear(): void {
    if (this.busy || this.saving) {
      return;
    }
    this.items = [];
    this.progress = 0;
    this.total = 0;
    this.dirty = false;
    if (this.service !== null) {
      this.service.clearCache();
    }
    this.toast('已清空列表');
  }

  private updateStatus(index: number, status: string, message: string): void {
    const it = this.items[index];
    it.status = status;
    it.message = message;
    it.newSize = 0;
    it.outPath = '';
    this.items = this.items.slice();
  }

  private hasUri(uri: string): boolean {
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].uri === uri) {
        return true;
      }
    }
    return false;
  }

  private countDone(): number {
    let count = 0;
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].status === 'done') {
        count++;
      }
    }
    return count;
  }

  private savedLabel(): string {
    let orig = 0;
    let now = 0;
    for (let i = 0; i < this.items.length; i++) {
      const it = this.items[i];
      if (it.status === 'done') {
        orig += it.origSize;
        now += it.newSize;
      }
    }
    if (orig <= 0 || now >= orig) {
      return '0 B';
    }
    return Theme.bytes(orig - now);
  }

  private percentValue(): number {
    if (this.total <= 0) {
      return 0;
    }
    return Math.round(this.progress * 100 / this.total);
  }

  private formatHint(): string {
    if (this.format === ZipFormat.KEEP) {
      return '保持原格式：PNG 保留透明通道，其余格式输出 JPEG';
    }
    if (this.format === ZipFormat.WEBP) {
      return 'WebP：同画质下体积更小，部分老应用不支持';
    }
    if (this.format === ZipFormat.PNG) {
      return 'PNG：无损压缩，照片类图片可能反而变大';
    }
    return 'JPEG：兼容性最好，照片压缩率最高（默认）';
  }

  private sleep(ms: number): Promise<void> {
    return new Promise<void>((resolve) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  private toast(message: string): void {
    promptAction.showToast({ message: message, duration: 2000 });
  }
}
