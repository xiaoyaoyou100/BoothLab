import { BoothPlan, CatalogItem } from '../model/BoothModels';
import { listCatalogItems } from '../catalog/ObjectCatalogData';

export interface MaterialRow {
  item: CatalogItem;
  quantity: number;
  unitArea: number;
  totalArea: number;
}

export interface MaterialGroup {
  category: string;
  quantity: number;
  area: number;
}

export interface Inventory {
  rows: MaterialRow[];
  groups: MaterialGroup[];
  quantity: number;
  area: number;
}

export function inventoryFor(plan: BoothPlan): Inventory {
  const counts = new Map<string, number>();
  for (const object of plan.objects) {
    if (object === undefined || object === null) {
      throw new Error('物件数据缺失。');
    }
    counts.set(object.catalogId, (counts.get(object.catalogId) ?? 0) + 1);
  }
  const rows: MaterialRow[] = [];
  const groups = new Map<string, MaterialGroup>();
  let area = 0;
  for (const item of listCatalogItems()) {
    const quantity = counts.get(item.id);
    if (quantity === undefined) {
      continue;
    }
    counts.delete(item.id);
    const unitArea = item.widthCm * item.heightCm / 10000;
    if (!Number.isFinite(unitArea) || item.widthCm <= 0 || item.heightCm <= 0) {
      throw new Error('目录规格无效：' + item.name);
    }
    const totalArea = unitArea * quantity;
    rows.push({ item, quantity, unitArea, totalArea });
    const group: MaterialGroup = groups.get(item.category) ?? { category: item.category, quantity: 0, area: 0 };
    group.quantity += quantity;
    group.area += totalArea;
    groups.set(item.category, group);
    area += totalArea;
  }
  if (counts.size > 0) {
    throw new Error('包含未知物件，无法计算完整物料清单。');
  }
  return { rows, groups: Array.from(groups.values()), quantity: plan.objects.length, area };
}

