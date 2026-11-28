import { PlanAnalysis } from '../../application/PlanAnalysis';
import { PlanThumbnail } from '../plan/PlanThumbnail';
import { Studio } from '../StudioTheme';
import { percent, square } from './PlanReport';

@Component
export struct PlanComparison {
  @Require @Prop left: PlanAnalysis;
  @Require @Prop right: PlanAnalysis;
  onBack: () => void = () => {};

  @Builder
  private card(report: PlanAnalysis) {
    Column({ space: 8 }) {
      Text(report.plan.name).fontSize(16).fontWeight(FontWeight.Bold).fontColor(Studio.text).width('100%')
        .height(48).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        .align(Alignment.TopStart).accessibilityText(report.plan.name)
      Text(report.template.name + '\n' + report.template.widthCm + ' × ' + report.template.heightCm + ' cm')
        .height(37).fontSize(13).fontColor(Studio.muted).width('100%').align(Alignment.TopStart)
      PlanThumbnail({ plan: report.plan })
      Text('预留区 ' + report.template.reservedAreas.length + ' 处 · ' + square(report.space.reserved))
        .fontSize(13).fontColor(Studio.muted).width('100%')
      Text('开放边 · ' + report.template.openSides.map((side): string => side === 'right' ? '右侧' :
        side === 'bottom' ? '底部' : side === 'left' ? '左侧' : '顶部').join('、'))
        .fontSize(13).fontColor(Studio.muted).width('100%')
    }.padding(8).layoutWeight(1).backgroundColor(Studio.surface).borderRadius(10)
  }

  @Builder
  private metric(label: string, left: string, right: string, delta: string) {
    Column({ space: 5 }) {
      Text(label).fontSize(13).fontColor(Studio.muted).width('100%')
      Row() {
        Text(left).layoutWeight(1).fontSize(14).fontColor(Studio.text)
        Text(right).layoutWeight(1).fontSize(14).fontColor(Studio.text)
        Text(delta).layoutWeight(1).fontSize(13).fontColor(Studio.primary)
      }.width('100%')
    }.width('100%').padding(8).backgroundColor(Studio.surface).borderRadius(8)
  }

  private signed(value: number, digits: number = 0): string {
    const displayed = Number(value.toFixed(digits));
    return (displayed > 0 ? '+' : '') + displayed.toFixed(digits);
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 12 }) {
        Button('‹ 返回').id('pd-comparison-back').backgroundColor(Studio.tint).fontColor(Studio.brandInk)
          .onClick(this.onBack)
        Text('方案比较').fontSize(21).fontWeight(FontWeight.Bold).fontColor(Studio.text)
      }.width('100%').padding(12)
      Scroll() {
        Column({ space: 9 }) {
          Row({ space: 8 }) {
            this.card(this.left)
            this.card(this.right)
          }.width('100%').alignItems(VerticalAlign.Top)
          Row() {
            Text('原方案').layoutWeight(1)
            Text('比较方案').layoutWeight(1)
            Text('差值（右减左）').layoutWeight(1)
          }.width('100%').padding(8)
          this.metric('物件总数', this.left.inventory.quantity.toString(),
            this.right.inventory.quantity.toString(),
            this.signed(this.right.inventory.quantity - this.left.inventory.quantity))
          this.metric('物件种类', this.left.inventory.rows.length.toString(),
            this.right.inventory.rows.length.toString(),
            this.signed(this.right.inventory.rows.length - this.left.inventory.rows.length))
          this.metric('实际占地面积', square(this.left.space.occupied), square(this.right.space.occupied),
            this.signed(this.right.space.occupied - this.left.space.occupied, 2) + ' m²')
          this.metric('实际占地率', percent(this.left.space.occupancy), percent(this.right.space.occupancy),
            this.signed((this.right.space.occupancy - this.left.space.occupancy) * 100, 2) + ' 个百分点')
          this.metric('剩余面积', square(this.left.space.free), square(this.right.space.free),
            this.signed(this.right.space.free - this.left.space.free, 2) + ' m²')
          this.metric('重叠面积', square(this.left.space.overlap), square(this.right.space.overlap),
            this.signed(this.right.space.overlap - this.left.space.overlap, 2) + ' m²')
          this.metric('预留区占用', square(this.left.space.reservedOccupied), square(this.right.space.reservedOccupied),
            this.signed(this.right.space.reservedOccupied - this.left.space.reservedOccupied, 2) + ' m²')
          this.metric('错误', this.left.errors.toString(), this.right.errors.toString(),
            this.signed(this.right.errors - this.left.errors))
          this.metric('提醒', this.left.warnings.toString(), this.right.warnings.toString(),
            this.signed(this.right.warnings - this.left.warnings))
        }.width('100%').constraintSize({ maxWidth: 680 }).padding(12)
      }.width('100%').layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%').backgroundColor(Studio.page)
  }
}

