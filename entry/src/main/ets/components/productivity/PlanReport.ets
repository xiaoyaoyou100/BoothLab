import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { PlanAnalysis } from '../../application/PlanAnalysis';
import { MaterialRow, MaterialGroup } from '../../application/MaterialInventory';
import { exportFilename, saveExport } from '../../application/FileExportService';
import { renderExport, encodeExport, ExportSettings } from '../../application/ExportRenderer';
import { preloadObjectImages } from '../catalog/ObjectImageLoader';
import { PlanThumbnail } from '../plan/PlanThumbnail';
import { Studio } from '../StudioTheme';
import { LayoutIssue } from '../../model/BoothModels';
import { formatPlanTimestamp } from '../plan/PlanLibraryPresentation';

export function square(area: number): string {
  return area.toFixed(2) + ' m²';
}

export function percent(rate: number): string {
  return (rate * 100).toFixed(2) + '%';
}

@Component
struct ExportToggle {
  @Prop label: string = '';
  @Prop disabled: boolean = false;
  @Link optionOn: boolean;
  onUpdated: () => void = () => {};

  build() {
    Row() {
      Text(this.label).layoutWeight(1).fontColor(Studio.text).fontSize(14)
      Toggle({ type: ToggleType.Switch, isOn: this.optionOn })
        .selectedColor(Studio.primary).enabled(!this.disabled).accessibilityText(this.label)
        .onChange((checked: boolean) => {
          if (this.optionOn !== checked) {
            this.optionOn = checked;
            this.onUpdated();
          }
        })
    }.width('100%')
  }
}

@Component
export struct PlanReport {
  @Require @Prop report: PlanAnalysis;
  @Link @Watch('onTabChange') tab: string;
  @Link busy: boolean;
  onBack: () => void = () => {};
  @State outputWidth: number = 2400;
  @State reportWidth: number = 0;
  @State grid: boolean = true;
  @State names: boolean = false;
  @State dimensions: boolean = true;
  @State title: boolean = true;
  @State issues: boolean = true;
  @State status: string = '';
  @State failed: boolean = false;
  private active: boolean = true;
  private contentScroller: Scroller = new Scroller();
  private preview: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private previewWidth: number = 0;

  aboutToDisappear(): void {
    this.active = false;
  }

  private onTabChange(): void {
    this.contentScroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }

  private settings(): ExportSettings {
    return { width: this.outputWidth, grid: this.grid, names: this.names, dimensions: this.dimensions,
      title: this.title, issues: this.issues };
  }

  private redraw(): void {
    if (this.active && (this.tab === 'export' || this.tab === 'preview') && this.previewWidth > 0) {
      renderExport(this.preview, this.report, this.settings(), this.previewWidth);
    }
  }

  private async exportFile(png: boolean): Promise<void> {
    if (this.busy) {
      return;
    }
    const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const settings = this.settings();
    this.busy = true;
    this.failed = false;
    this.status = png ? '正在生成布局图…' : '正在生成完整物料清单…';
    try {
      let bytes: ArrayBuffer;
      let fallback: string[] = [];
      if (png) {
        await preloadObjectImages(this.getUIContext());
        if (!this.active) {
          return;
        }
        const rendered = await encodeExport(this.report, settings);
        bytes = rendered.bytes;
        fallback = rendered.fallback;
      }
      const result = await saveExport(host, exportFilename(this.report.plan.name,
        png ? '布局图.png' : '物料清单.csv'), bytes, () => this.active);
      if (this.active) {
        this.status = result === 'CANCELLED' ? '已取消文件保存。' :
          (png ? 'PNG 已保存。' : 'CSV 已保存。') +
          (fallback.length > 0 ? ' 矢量回退：' + fallback.join('、') : '');
      }
    } catch (error) {
      if (this.active) {
        this.failed = true;
        this.status = (error as BusinessError).message || '生成成果文件失败，请重试。';
      }
    } finally {
      if (this.active) {
        this.busy = false;
      }
    }
  }

  private show(tab: string): void {
    this.status = '';
    this.tab = tab;
  }

  @Builder
  private action(label: string, id: string, action: () => void, primary: boolean = false) {
    Button(label).id(id).fontSize(14).height(40).fontColor(primary ? Studio.surface : Studio.brandInk)
      .backgroundColor(primary ? Studio.primary : Studio.tint).enabled(!this.busy).onClick(action)
  }

  @Builder
  private heading(label: string) {
    Text(label).fontSize(18).fontWeight(FontWeight.Bold).fontColor(Studio.text)
  }

  @Builder
  private metric(label: string, value: string) {
    Row({ space: 10 }) {
      Text(label).fontSize(14).fontColor(Studio.muted).layoutWeight(1)
      Text(value).fontSize(14).fontWeight(FontWeight.Medium).fontColor(Studio.text)
    }.width('100%')
  }

  @Builder
  private summaryCard(label: string, value: string) {
    Column({ space: 6 }) {
      Text(label).fontSize(13).fontColor(Studio.muted)
      Text(value).fontSize(20).fontWeight(FontWeight.Bold).fontColor(Studio.text)
    }.alignItems(HorizontalAlign.Start).layoutWeight(1).padding(12).backgroundColor(Studio.surface)
      .borderRadius(Studio.corner).border({ width: 1, color: Studio.line })
  }

  @Builder
  private overviewLayout() {
    this.heading(this.report.plan.name)
    Text(this.report.template.name + ' · ' + this.report.template.widthCm + ' × ' +
      this.report.template.heightCm + ' cm').fontSize(14).fontColor(Studio.muted)
    Text('更新于 ' + formatPlanTimestamp(this.report.plan.updatedAt))
      .id('fp-report-date').fontSize(13).fontColor(Studio.muted)
    PlanThumbnail({ plan: this.report.plan })
    Row({ space: 8 }) {
      this.summaryCard('总面积', square(this.report.space.total))
      this.summaryCard('实际占地', square(this.report.space.occupied))
    }.width('100%')
    Row({ space: 8 }) {
      this.summaryCard('剩余面积', square(this.report.space.free))
      this.summaryCard('物件数量', this.report.inventory.quantity + ' 件')
    }.width('100%')
    Row({ space: 12 }) {
      Progress({ value: Math.round(this.report.space.occupancy * 10000), total: 10000, type: ProgressType.Ring })
        .width(52).height(52).color(Studio.primary).backgroundColor(Studio.tint)
      Column({ space: 4 }) {
        Text('实际占地率').fontSize(13).fontColor(Studio.muted)
        Text(percent(this.report.space.occupancy)).fontSize(21).fontWeight(FontWeight.Bold).fontColor(Studio.text)
      }.alignItems(HorizontalAlign.Start)
    }.width('100%').padding(12).backgroundColor(Studio.surface).borderRadius(Studio.corner)
  }

  @Builder
  private overviewMetrics() {
    this.heading('分类累计占地')
    Text('分类面积按物件相加，重叠部分可能重复计入。').fontSize(12).fontColor(Studio.muted)
    if (this.report.inventory.groups.length === 0) {
      Text('暂无分类面积数据。').fontSize(14).fontColor(Studio.muted)
    }
    ForEach(this.report.inventory.groups, (group: MaterialGroup) => {
      Column({ space: 4 }) {
        this.metric(group.category, square(group.area))
        Progress({ value: Math.round(10000 * group.area / (this.report.inventory.area || 1)),
          total: 10000, type: ProgressType.Linear })
          .color(Studio.primary).backgroundColor(Studio.tint).width('100%')
      }.width('100%')
    }, (group: MaterialGroup): string => group.category)
    this.heading('重叠与预留区')
    this.metric('物件累计占地', square(this.report.space.cumulative))
    this.metric('重叠区域', square(this.report.space.overlap))
    this.metric('累计重复覆盖', square(this.report.space.repeated))
    this.metric('预留区占用', square(this.report.space.reservedOccupied) + ' / ' + square(this.report.space.reserved))
    this.metric('预留区占用率', percent(this.report.space.reservedOccupancy))
    Text('剩余面积不等于可安全通行面积。布局检查仅依据本应用的教学规则。')
      .fontSize(13).fontColor(Studio.muted)
    this.heading('布局检查')
    this.metric('错误 / 提醒', this.report.errors + ' / ' + this.report.warnings)
    if (this.report.issues.length === 0) {
      Text('当前布局无检查问题。').fontSize(14).fontColor(Studio.muted)
    }
    ForEach(this.report.issues, (issue: LayoutIssue) => {
      Text(issue.message).fontSize(14).fontColor(issue.severity === 'error' ? Studio.danger : Studio.warning)
    })
  }

  @Builder
  private overview() {
    if (this.reportWidth >= 670) {
      Row({ space: 20 }) {
        Column({ space: 12 }) {
          this.overviewLayout()
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Column({ space: 12 }) {
          this.overviewMetrics()
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.id('fp-report-two-columns').width('100%').alignItems(VerticalAlign.Top)
    } else {
      this.overviewLayout()
      this.overviewMetrics()
    }
    this.heading('物料与成果')
    Row({ space: 8 }) {
      this.action('导出 PNG', 'pd-export-panel', () => this.show('export'), true)
    }.width('100%')
  }

  @Builder
  private layoutPreview(previewWidth: Length) {
    Canvas(this.preview).width(previewWidth).aspectRatio(4 / 3).backgroundColor(Studio.surface)
      .id('pd-export-preview').onAreaChange((_old: Area, area: Area) => {
        this.previewWidth = Number(area.width);
        this.redraw();
      }).onReady(() => {
        preloadObjectImages(this.getUIContext()).then(() => this.redraw());
      })
  }

  @Builder
  private resolution(label: string, dimensions: string, width: number) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: 3 }) {
        Text(label).fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor(this.outputWidth === width ? Studio.surface : Studio.brandInk)
        Text(dimensions).fontSize(12)
          .fontColor(this.outputWidth === width ? Studio.surface : Studio.brandInk)
      }.width('100%')
    }
    .id('fp-resolution-' + width).height(54).layoutWeight(1).borderRadius(10).padding(0)
    .backgroundColor(this.outputWidth === width ? Studio.primary : Studio.tint)
    .enabled(!this.busy).onClick(() => { this.outputWidth = width; })
  }

  @Builder
  private exportPanel() {
    this.layoutPreview('100%')
    this.action('放大查看预览', 'fp-enlarge-preview', () => this.show('preview'))
    Row({ space: 6 }) {
      this.resolution('标准', '1200×900', 1200)
      this.resolution('高清', '2400×1800', 2400)
      this.resolution('超清', '3600×2700', 3600)
    }.width('100%')
    Text('当前输出 · ' + this.outputWidth + ' × ' + this.outputWidth * 0.75 + ' px')
      .id('fp-resolution-current').fontSize(13).fontColor(Studio.muted)
    ExportToggle({ label: '显示网格', optionOn: $grid, disabled: this.busy, onUpdated: () => this.redraw() })
    ExportToggle({ label: '显示物件名称', optionOn: $names, disabled: this.busy, onUpdated: () => this.redraw() })
    ExportToggle({ label: '显示展位尺寸', optionOn: $dimensions, disabled: this.busy, onUpdated: () => this.redraw() })
    ExportToggle({ label: '显示标题与品牌', optionOn: $title, disabled: this.busy, onUpdated: () => this.redraw() })
    ExportToggle({ label: '显示布局检查结果', optionOn: $issues, disabled: this.busy, onUpdated: () => this.redraw() })
    this.action('保存 PNG', 'pd-save-png', () => { this.exportFile(true); }, true)
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 12 }) {
        this.action('‹ 返回', 'pd-report-back', this.onBack)
        Text(this.tab === 'preview' ? '放大预览' : this.tab === 'export' ? '导出成果' :
          this.tab === 'inventory' ? '物料清单' : '设计报告')
          .fontSize(20).fontColor(Studio.text).fontWeight(FontWeight.Bold)
      }.width('100%').padding({ left: 12, top: 8, right: 12 })
      Text(this.report.unsaved ? '当前未保存版本' : '已保存方案')
        .id('pd-snapshot-status').fontColor(this.report.unsaved ? Studio.warning : Studio.primary).fontSize(13)
      if (this.status.length > 0) {
        Text(this.status).id('pd-export-status').fontColor(this.failed ? Studio.danger : Studio.primary)
          .fontSize(14).padding({ left: 12, right: 12 }).accessibilityText(this.status)
      }
      Scroll(this.contentScroller) {
        Column({ space: 12 }) {
          if (this.tab === 'preview') {
            Scroll() {
              this.layoutPreview(720)
            }.scrollable(ScrollDirection.Horizontal).width('100%')
          } else if (this.tab === 'export') {
            this.exportPanel()
          } else {
            this.overview()
          }
        }.width('100%').constraintSize({ maxWidth: this.tab === 'report' ? 940 : 740 })
          .padding(16).alignItems(HorizontalAlign.Start)
      }.width('100%').layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%').backgroundColor(Studio.page)
      .onAreaChange((_old: Area, area: Area) => { this.reportWidth = Number(area.width); })
  }
}

