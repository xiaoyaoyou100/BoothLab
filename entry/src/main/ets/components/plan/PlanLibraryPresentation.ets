
import { BoothPlan, BoothTemplate } from '../../model/BoothModels';

export type PlanSort = 'recent' | 'name';
export type LibraryStatusTone = 'none' | 'busy' | 'success' | 'notice' | 'error';

export function visiblePlans(plans: BoothPlan[], query: string, sort: PlanSort): BoothPlan[] {
  const normalized: string = query.trim().toLowerCase();
  const result: BoothPlan[] = plans.filter((plan: BoothPlan): boolean => plan.name.toLowerCase().includes(normalized));
  if (sort === 'name') {
    result.sort((a: BoothPlan, b: BoothPlan): number => a.name.localeCompare(b.name, 'zh-CN'));
  }
  return result;
}

export function canCreatePlan(busy: boolean, templates: BoothTemplate[], selectedId: string): boolean {
  return !busy && templates.some((template: BoothTemplate): boolean => template.id === selectedId);
}

export function canDecidePlanDeletion(busy: boolean, plans: BoothPlan[], planId: string): boolean {
  return !busy && plans.some((plan: BoothPlan): boolean => plan.id === planId);
}

export function libraryStatusTone(busy: boolean, message: string): LibraryStatusTone {
  if (busy) {
    return 'busy';
  }
  if (message === '' || message === '方案库已从主快照恢复。' || message === '方案库已就绪。' ||
    message === '首次启动，方案库为空。') {
    return 'none';
  }
  if (message.includes('失败') || message.startsWith('无法打开')) {
    return 'error';
  }
  if (message === '展位方案已保存。' || message === '展位方案已删除。' ||
    message === '已复制方案。' || message === '已重命名方案。' || message.includes('已归档')) {
    return 'success';
  }
  return 'notice';
}

export function formatPlanTimestamp(timestamp: number): string {
  const date = new Date(timestamp);
  if (!Number.isFinite(date.getTime())) {
    return '未知时间';
  }
  return date.getFullYear() + '-' + pad2(date.getMonth() + 1) + '-' +
    pad2(date.getDate()) + ' ' + pad2(date.getHours()) + ':' + pad2(date.getMinutes());
}

function pad2(value: number): string {
  return value.toString().padStart(2, '0');
}
