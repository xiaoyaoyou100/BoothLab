
import { KeyboardAvoidMode } from '@kit.ArkUI';
import { BoothPlan, BoothTemplate } from '../../model/BoothModels';
import { getTemplateById, listTemplates } from '../../catalog/BoothTemplates';
import { MAX_PLAN_NAME_LENGTH } from '../../repository/PlanValidator';
import { Studio, StudioBrand, StudioStatus } from '../StudioTheme';
import { PlanThumbnail } from './PlanThumbnail';
import { TemplateCard } from './TemplateCard';
import { canCreatePlan, canDecidePlanDeletion, LibraryStatusTone, libraryStatusTone,
  PlanSort, visiblePlans, formatPlanTimestamp } from './PlanLibraryPresentation';

@Component
export struct PlanLibrary {
  @Prop plans: BoothPlan[] = [];
  @Prop busy: boolean = false;
  @Prop message: string = '';
  @Link createExpanded: boolean;
  onCreate: (name: string, templateId: string) => void = () => {};
  onOpen: (planId: string) => void = () => {};
  onProductivity: (mode: string, planId: string) => void = () => {};
  onDelete: (planId: string, confirmed: boolean) => void = () => {};
  onCreateFormChange: () => void = () => {};

  @State planName: string = '';
  @State selectedTemplateId: string = 'standard';
  @State query: string = '';
  @State sort: PlanSort = 'recent';
  private templates: BoothTemplate[] = listTemplates();
  private previousKeyboardAvoidMode: KeyboardAvoidMode = KeyboardAvoidMode.OFFSET;

  aboutToAppear(): void {
    this.previousKeyboardAvoidMode = this.getUIContext().getKeyboardAvoidMode();
    this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
  }

  aboutToDisappear(): void {
    this.getUIContext().setKeyboardAvoidMode(this.previousKeyboardAvoidMode);
  }

  build() {
    Column({ space: 8 }) {
      if (this.createExpanded) {
        this.createForm()
      } else {
        this.libraryView()
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: Studio.pageInset, right: Studio.pageInset, top: 12, bottom: 8 })
    .backgroundColor(Studio.page)
  }

  @Builder
  private status() {
    if (libraryStatusTone(this.busy, this.message) !== 'none') {
      StudioStatus({
        message: this.message.length > 0 ? this.message : '处理中…',
        busy: this.busy,
        color: this.statusColor(libraryStatusTone(this.busy, this.message)),
        fill: this.statusFill(libraryStatusTone(this.busy, this.message)),
        elementId: 'library-message'
      })
    }
  }

  @Builder
  private newPlanButton() {
    Button('＋ 新建展位方案', { type: ButtonType.Normal })
      .id('create-plan-toggle')
      .width('100%')
      .constraintSize({ minHeight: Studio.control, maxWidth: 440 })
      .fontSize(16)
      .fontWeight(FontWeight.Medium)
      .backgroundColor(Studio.primary)
      .fontColor(Studio.surface)
      .borderRadius(Studio.corner)
      .enabled(!this.busy)
      .opacity(this.busy ? Studio.disabled : 1)
      .accessibilityText('新建展位方案')
      .onClick(() => {
        if (!this.busy) {
          this.planName = '';
          this.selectedTemplateId = this.templates[0]?.id ?? '';
          this.onCreateFormChange();
          this.createExpanded = true;
        }
      })
  }

  @Builder
  private libraryView() {
    Row() {
      StudioBrand()
    }
    .id('brand-header')
    .width('100%')
    .margin({ bottom: 8 })

    Row({ space: 8 }) {
      Text('我的展位方案')
        .layoutWeight(1)
        .fontSize(26)
        .fontWeight(FontWeight.Bold)
        .fontColor(Studio.brandInk)
      Text(this.plans.length.toString() + ' 个方案')
        .id('plan-count')
        .fontSize(13)
        .fontColor(Studio.muted)
        .accessibilityText('共 ' + this.plans.length.toString() + ' 个方案')
    }
    .width('100%')

    this.status()

    if (this.plans.length > 0) {
      Row({ space: 8 }) {
        TextInput({ placeholder: '搜索方案名称', text: this.query })
          .id('plan-search')
          .layoutWeight(1)
          .height(Studio.control)
          .fontSize(14)
          .fontColor(Studio.text)
          .placeholderColor(Studio.muted)
          .backgroundColor(Studio.tint)
          .borderRadius(Studio.corner)
          .cancelButton({ style: CancelButtonStyle.INPUT })
          .accessibilityText('搜索方案名称')
          .onChange((value: string) => { this.query = value; })
        Button(this.sort === 'recent' ? '最近更新 ▾' : '方案名称 ▾', { type: ButtonType.Normal })
          .id('plan-sort')
          .height(Studio.control)
          .fontSize(13)
          .fontColor(Studio.brandInk)
          .backgroundColor(Studio.tint)
          .borderRadius(Studio.corner)
          .accessibilityText(this.sort === 'recent' ? '当前按最近更新排序' : '当前按方案名称排序')
          .bindMenu(this.sortMenu())
      }
      .width('100%')
    }

    Scroll() {
      if (this.plans.length === 0 && !this.busy) {
        this.emptyLibrary()
      } else if (visiblePlans(this.plans, this.query, this.sort).length === 0 && this.plans.length > 0) {
        Column({ space: 8 }) {
          Text('没有匹配的方案').fontSize(18).fontWeight(FontWeight.Medium).fontColor(Studio.text)
          Button('清除搜索', { type: ButtonType.Normal })
            .id('plan-clear-search')
            .height(Studio.control)
            .fontColor(Studio.brandInk)
            .backgroundColor(Studio.tint)
            .borderRadius(Studio.corner)
            .onClick(() => { this.query = ''; })
        }
        .id('plan-search-empty')
        .width('100%')
        .padding(32)
      } else {
        Column({ space: 10 }) {
          ForEach(visiblePlans(this.plans, this.query, this.sort), (plan: BoothPlan) => {
            this.planCard(plan)
          }, (plan: BoothPlan): string => plan.id + ':' + plan.updatedAt + ':' + plan.name)
        }
        .id('plan-list')
        .width('100%')
        .padding({ top: 4, bottom: 8 })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .align(this.plans.length === 0 ? Alignment.Center : Alignment.Top)
    .scrollBar(BarState.Auto)

    if (this.plans.length > 0) {
      this.newPlanButton()
    }
  }

  @Builder
  private emptyLibrary() {
    Column({ space: 18 }) {
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width('100%')
          .height(168)
          .backgroundColor(Studio.tint)
          .borderRadius(24)
        Row()
          .width('72%')
          .height(104)
          .border({ width: 1, color: Studio.line })
          .borderRadius(14)
          .rotate({ angle: -10 })
        Row()
          .width('72%')
          .height(104)
          .backgroundColor(Studio.paper)
          .borderRadius(14)
          .rotate({ angle: 7 })
        Image($r('app.media.startIcon'))
          .width(100)
          .height(100)
          .draggable(false)
          .accessibilityLevel('no')
      }
      .width('100%')
      .accessibilityLevel('no')

      Column({ space: 6 }) {
        Text('还没有展位方案')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(Studio.brandInk)
          .accessibilityText('方案库为空，还没有展位方案')
        Text('选择一个展位模板，开始布置你的空间。')
          .fontSize(14)
          .fontColor(Studio.muted)
          .textAlign(TextAlign.Center)
      }
      this.newPlanButton()
    }
    .id('plan-empty')
    .width('100%')
    .constraintSize({ maxWidth: 440 })
    .padding({ left: 8, right: 8, top: 16, bottom: 16 })
  }

  @Builder
  private createForm() {
    Row({ space: 12 }) {
      Button('‹ 返回', { type: ButtonType.Normal })
        .id('create-plan-cancel')
        .height(Studio.control)
        .fontColor(Studio.brandInk)
        .backgroundColor(Studio.tint)
        .borderRadius(Studio.corner)
        .enabled(!this.busy)
        .accessibilityText('取消新建并返回方案库')
        .onClick(() => {
          if (!this.busy) {
            this.onCreateFormChange();
            this.createExpanded = false;
          }
        })
      Text('新建展位方案')
        .layoutWeight(1)
        .fontSize(22)
        .fontColor(Studio.brandInk)
        .fontWeight(FontWeight.Bold)
    }
    .width('100%')

    this.status()

    Scroll() {
      Column({ space: 12 }) {
        Text('方案名称').fontSize(16).fontColor(Studio.text).fontWeight(FontWeight.Medium)
        TextInput({ placeholder: '输入展位方案名称', text: this.planName })
          .id('plan-name-input')
          .width('100%')
          .height(48)
          .fontSize(16)
          .fontColor(Studio.text)
          .placeholderColor(Studio.muted)
          .backgroundColor(Studio.surface)
          .borderRadius(Studio.corner)
          .border({ width: 1, color: Studio.line })
          .enabled(!this.busy)
          .onChange((value: string) => { this.planName = value; })
          .accessibilityText('展位方案名称输入框，去除首尾空白后输入 1 到 ' + MAX_PLAN_NAME_LENGTH + ' 个字符')
        Text('去除首尾空白后需为 1–' + MAX_PLAN_NAME_LENGTH + ' 个字符')
          .fontSize(12)
          .fontColor(Studio.muted)
        Text('选择展位模板')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(Studio.text)
          .margin({ top: 12 })
        Row({ space: 8 }) {
          ForEach(this.templates, (template: BoothTemplate) => {
            Column() {
              TemplateCard({
                template: template,
                selected: this.selectedTemplateId === template.id,
                disabled: this.busy,
                onSelect: (id: string) => { this.selectedTemplateId = id; }
              })
            }
            .layoutWeight(1)
          }, (template: BoothTemplate): string => template.id)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        StudioStatus({ message: '当前选择 · ' + this.templateName(this.selectedTemplateId) })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ top: 8, bottom: 8 })
    }
    .width('100%')
    .layoutWeight(1)
    .align(Alignment.Top)
    .scrollBar(BarState.Auto)

    Button(this.busy ? '正在创建…' : '创建并开始设计', { type: ButtonType.Normal })
      .id('create-plan')
      .width('100%')
      .constraintSize({ minHeight: Studio.control })
      .fontSize(16)
      .fontWeight(FontWeight.Medium)
      .backgroundColor(Studio.primary)
      .fontColor(Studio.surface)
      .borderRadius(Studio.corner)
      .enabled(!this.busy)
      .opacity(this.busy ? Studio.disabled : 1)
      .accessibilityText('使用当前名称和模板新建展位方案')
      .onClick(() => {
        if (canCreatePlan(this.busy, this.templates, this.selectedTemplateId)) {
          this.onCreate(this.planName.trim(), this.selectedTemplateId);
        }
      })
  }

  @Builder
  private sortMenu() {
    Menu() {
      MenuItem({ content: '最近更新' })
        .id('plan-sort-recent')
        .selected(this.sort === 'recent')
        .onClick(() => { this.sort = 'recent'; })
      MenuItem({ content: '方案名称' })
        .id('plan-sort-name')
        .selected(this.sort === 'name')
        .onClick(() => { this.sort = 'name'; })
    }
  }

  @Builder
  private planCard(plan: BoothPlan) {
    Row({ space: 8 }) {
      Row({ space: 12 }) {
        Column() {
          PlanThumbnail({ plan: plan })
        }
        .width('43%')
        Column({ space: 5 }) {
          Text(plan.name)
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(Studio.brandInk)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .accessibilityText('展位方案名称：' + plan.name)
          Text(this.planSummary(plan))
            .fontSize(12)
            .fontColor(Studio.muted)
          Text(plan.objects.length.toString() + ' 件物件')
            .fontSize(12)
            .fontColor(Studio.text)
          Text('更新 ' + formatPlanTimestamp(plan.updatedAt))
            .fontSize(11)
            .fontColor(Studio.muted)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .layoutWeight(1)
      .id('open-plan-' + plan.id)
      .enabled(!this.busy)
      .focusable(true)
      .accessibilityText('继续编辑 ' + plan.name + '，' + this.planSummary(plan) + '，' +
        plan.objects.length.toString() + ' 件物件，更新于 ' + formatPlanTimestamp(plan.updatedAt))
      .onClick(() => {
        if (!this.busy) {
          this.onOpen(plan.id);
        }
      })

      Button('⋯', { type: ButtonType.Normal })
        .id('manage-plan-' + plan.id)
        .width(Studio.control)
        .height(Studio.control)
        .padding(0)
        .fontSize(23)
        .fontColor(Studio.brandInk)
        .backgroundColor(Studio.tint)
        .borderRadius(12)
        .enabled(!this.busy)
        .accessibilityText('管理展位方案：' + plan.name)
        .bindMenu(this.planMenu(plan))
    }
    .width('100%')
    .padding(8)
    .alignItems(VerticalAlign.Top)
    .backgroundColor(Studio.surface)
    .borderRadius(Studio.corner)
    .border({ width: 1, color: Studio.line })
  }

  @Builder
  private planMenu(plan: BoothPlan) {
    Menu() {
      MenuItem({ content: '继续编辑' })
        .id('continue-plan-' + plan.id)
        .onClick(() => {
          if (!this.busy) {
            this.onOpen(plan.id);
          }
        })
      MenuItem({ content: '重命名' }).id('pd-rename-' + plan.id)
        .onClick(() => this.onProductivity('rename', plan.id))
      MenuItem({ content: '复制方案' }).id('pd-duplicate-' + plan.id)
        .onClick(() => this.onProductivity('duplicate', plan.id))
      MenuItem({ content: '比较方案' }).id('pd-compare-select-' + plan.id)
        .onClick(() => this.onProductivity('compare', plan.id))
      MenuItem({ content: '设计分析' }).id('pd-analysis-' + plan.id)
        .onClick(() => this.onProductivity('report', plan.id))
      MenuItem({ content: '导出成果' }).id('pd-deliver-' + plan.id)
        .onClick(() => this.onProductivity('export', plan.id))
      MenuItem({ content: '删除方案' })
        .id('delete-plan-' + plan.id)
        .contentFontColor(Studio.danger)
        .onClick(() => { this.confirmDelete(plan); })
    }
  }

  private statusColor(tone: LibraryStatusTone): string {
    return tone === 'error' ? Studio.danger : tone === 'notice' ? Studio.warning : Studio.brandInk;
  }

  private statusFill(tone: LibraryStatusTone): string {
    return tone === 'error' ? Studio.dangerTint : tone === 'notice' ? Studio.warningTint : Studio.tint;
  }

  private templateName(templateId: string): string {
    return getTemplateById(templateId)?.name ?? '未知模板';
  }

  private planSummary(plan: BoothPlan): string {
    const template = getTemplateById(plan.templateId);
    if (template === undefined) {
      return '未知模板';
    }
    return template.name + ' · ' + template.widthCm + ' × ' + template.heightCm + ' cm';
  }

  private confirmDelete(plan: BoothPlan): void {
    if (!canDecidePlanDeletion(this.busy, this.plans, plan.id)) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '删除展位方案',
      message: '确定删除“' + plan.name + '”吗？删除后无法恢复。',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      backgroundColor: Studio.surface,
      cornerRadius: Studio.corner,
      primaryButton: {
        value: '取消',
        fontColor: Studio.brandInk,
        action: () => { this.finishDelete(plan.id, false); }
      },
      secondaryButton: {
        value: '删除',
        fontColor: Studio.danger,
        action: () => { this.finishDelete(plan.id, true); }
      },
      cancel: () => { this.finishDelete(plan.id, false); }
    });
  }

  private finishDelete(id: string, confirmed: boolean): void {
    if (canDecidePlanDeletion(this.busy, this.plans, id)) {
      this.onDelete(id, confirmed);
    }
  }
}
