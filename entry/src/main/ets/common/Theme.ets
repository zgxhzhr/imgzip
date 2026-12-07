/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

/**
 * ImgZip 视觉规范：深色影像实验室风格
 */
export class Theme {
  static readonly BG: string = '#08090C';
  static readonly BG_TOP: string = '#101B18';
  static readonly SURFACE: string = '#12161B';
  static readonly SURFACE_ALT: string = '#1A2027';
  static readonly STROKE: string = '#232A33';

  static readonly TEXT: string = '#F1F5F8';
  static readonly TEXT_SUB: string = '#9AA5B4';
  static readonly TEXT_MUTED: string = '#5F6B7A';

  static readonly ACCENT: string = '#3DDC97';
  static readonly ACCENT_SOFT: string = '#123227';
  static readonly ACCENT_DIM: string = '#2A5C46';
  static readonly ACCENT_TEXT: string = '#062015';

  static readonly WARN: string = '#FFB454';
  static readonly DANGER: string = '#FF6B7A';

  /** 字节数转可读文本，规则与桌面版一致 */
  static bytes(n: number): string {
    if (n >= 1024 * 1024) {
      return `${(n / 1024 / 1024).toFixed(2)} MB`;
    }
    if (n >= 1024) {
      return `${Math.round(n / 1024)} KB`;
    }
    return `${Math.round(n)} B`;
  }

  /** 节省比例（0-100 整数） */
  static percent(orig: number, now: number): number {
    if (orig <= 0 || now >= orig) {
      return 0;
    }
    return Math.round((1 - now / orig) * 100);
  }
}
