import { BoothPlan } from '../../model/BoothModels';
import { getTemplateById } from '../../catalog/BoothTemplates';
import { MAX_PLAN_NAME_LENGTH } from '../../repository/PlanValidator';
import { Studio } from '../StudioTheme';

export function duplicateName(original: string): string {
  const suffix = '（副本）';
  const max = MAX_PLAN_NAME_LENGTH - suffix.length;
  let name = original.trim().slice(0, max);
  if (/[\uD800-\uDBFF]$/.test(name)) {
    name = name.slice(0, -1);
  }
  return name.trimEnd() + suffix;
}

@Component
export struct PlanManagement {
  @Require @Prop source: BoothPlan;
  candidates: BoothPlan[] = [];
  @Require @Prop mode: string;
  @Prop busy: boolean = false;
  @Prop message: string = '';
  @Prop savedCopy: boolean = false;
  @State name: string = '';
  @State openCopy: boolean = false;
  onBack: () => void = () => {};
  onSubmit: (name: string, openCopy: boolean) => void = () => {};
  onCompare: (targetId: string) => void = () => {};

  aboutToAppear(): void {
    this.name = this.mode === 'duplicate' ? duplicateName(this.source.name) : this.source.name;
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Button('‹ 返回').id('pd-management-back').backgroundColor(Studio.tint).fontColor(Studio.brandInk)
          .enabled(!this.busy).onClick(this.onBack)
        Text(this.mode === 'compare' ? '选择比较方案' : this.mode === 'duplicate' ? '复制方案' : '重命名')
          .fontSize(21).fontColor(Studio.text).fontWeight(FontWeight.Bold)
      }.width('100%')
      Scroll() {
        Column({ space: 14 }) {
          Text(this.source.name).fontSize(18).fontColor(Studio.text).width('100%')
          Text((getTemplateById(this.source.templateId)?.name ?? '未知模板') + ' · ' + this.source.objects.length + ' 件')
            .fontSize(14).fontColor(Studio.muted).width('100%')
          if (this.mode === 'compare') {
            if (this.candidates.length === 0) {
              Text('暂无其他已保存方案。').fontColor(Studio.muted)
            }
            ForEach(this.candidates, (candidate: BoothPlan) => {
              Button(candidate.name).id('pd-compare-' + candidate.id).width('100%')
                .backgroundColor(Studio.surface).fontColor(Studio.brandInk)
                .onClick(() => this.onCompare(candidate.id))
            }, (candidate: BoothPlan): string => candidate.id)
          } else {
            TextInput({ text: this.name, placeholder: '方案名称' }).id('pd-plan-name')
              .backgroundColor(Studio.surface).enabled(!this.busy)
              .onChange((value: string) => { this.name = value; })
            Text(this.name.trim().length + ' / ' + MAX_PLAN_NAME_LENGTH + ' · 去除首尾空白后须为 1～30 个字符单位')
              .fontSize(13).width('100%').fontColor(this.valid() ? Studio.muted : Studio.danger)
            if (!this.valid()) {
              Text(this.name.length === 0 ? '请输入方案名称。' :
                this.name.trim() === '' ? '方案名称不能全为空白。' : '方案名称最多 30 个字符单位。')
                .id('fp-name-error').fontSize(13).fontColor(Studio.danger).width('100%')
            }
            if (this.mode === 'duplicate') {
              Row() {
                Text('复制完成后立即编辑副本').fontColor(Studio.text).layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.openCopy }).id('pd-open-copy').enabled(!this.busy)
                  .selectedColor(Studio.primary).onChange((value: boolean) => { this.openCopy = value; })
              }.width('100%')
            }
            Row({ space: 8 }) {
              Button('取消').backgroundColor(Studio.tint).fontColor(Studio.brandInk)
                .enabled(!this.busy).onClick(this.onBack)
              Button(this.savedCopy ? '已复制' : this.busy ? '正在保存…' : '确认').id('pd-submit-plan')
                .backgroundColor(Studio.primary).enabled(this.valid() && !this.busy)
                .onClick(() => this.onSubmit(this.name, this.openCopy))
            }.width('100%')
          }
          if (this.message.length > 0) {
            Text(this.message).id('pd-management-message').fontColor(Studio.danger).width('100%')
          }
        }.width('100%').constraintSize({ maxWidth: 600 }).padding(12)
      }.width('100%').layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%').padding(12).backgroundColor(Studio.page)
  }

  private valid(): boolean {
    return this.name.trim().length > 0 && this.name.trim().length <= MAX_PLAN_NAME_LENGTH;
  }
}

