
export class Studio {
  static readonly page: string = '#F7F8F4';
  static readonly surface: string = '#FFFFFF';
  static readonly primary: string = '#247C72';
  static readonly brandInk: string = '#194C44';
  static readonly text: string = '#263B41';
  static readonly muted: string = '#53666C';
  static readonly line: string = '#DDE5E0';
  static readonly tint: string = '#E5EFEB';
  static readonly wood: string = '#E5CFAD';
  static readonly paper: string = '#F6F0E5';
  static readonly danger: string = '#B23A2E';
  static readonly dangerTint: string = '#FDECEC';
  static readonly warning: string = '#924911';
  static readonly warningTint: string = '#FFF2DF';

  static readonly pageInset: number = 16;
  static readonly corner: number = 14;
  static readonly control: number = 44;
  static readonly disabled: number = 0.45;
}

@Component
export struct StudioBrand {
  @Prop prominent: boolean = false;

  build() {
    Row({ space: 10 }) {
      Image($r('app.media.startIcon'))
        .width(this.prominent ? 56 : 36)
        .height(this.prominent ? 56 : 36)
        .draggable(false)
        .accessibilityLevel('no')
      Text() {
        Span('Booth').fontColor(Studio.brandInk)
        Span('Lab').fontColor(Studio.primary)
      }
      .fontSize(this.prominent ? 34 : 23)
      .fontWeight(FontWeight.Bold)
      .accessibilityText('展构 BoothLab')
    }
  }
}

@Component
export struct StudioStatus {
  @Prop message: string = '';
  @Prop color: string = Studio.brandInk;
  @Prop fill: string = Studio.tint;
  @Prop busy: boolean = false;
  @Prop elementId: string = '';

  build() {
    Row({ space: 8 }) {
      if (this.busy) {
        LoadingProgress().width(18).height(18).color(this.color).accessibilityLevel('no')
      }
      Text(this.message)
        .id(this.elementId)
        .layoutWeight(1)
        .fontSize(13)
        .fontColor(this.color)
        .accessibilityText(this.message)
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .backgroundColor(this.fill)
    .borderRadius(Studio.corner)
  }
}
