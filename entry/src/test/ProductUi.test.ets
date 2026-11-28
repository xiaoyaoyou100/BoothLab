
import { describe, expect, it } from '@ohos/hypium';
import { listCatalogItems } from '../main/ets/catalog/ObjectCatalogData';
import { listTemplates } from '../main/ets/catalog/BoothTemplates';
import { BoothPlan, CatalogItem } from '../main/ets/model/BoothModels';
import { canCreatePlan, canDecidePlanDeletion, libraryStatusTone,
  visiblePlans, formatPlanTimestamp } from '../main/ets/components/plan/PlanLibraryPresentation';
import { ALL_CATEGORIES, catalogCategories, catalogColumns, filterCatalog,
  dispatchCatalogSelection, uniqueCatalogItems } from '../main/ets/components/catalog/CatalogPresentation';

function plan(name: string, id: string, updatedAt: number): BoothPlan {
  return { id: id, name: name, templateId: 'standard', objects: [], createdAt: 1, updatedAt: updatedAt };
}

export default function productUiTest(): void {
  describe('ProductUi', () => {
    it('shows management success and uses one local date format', 0, () => {
      expect(libraryStatusTone(false, '已复制方案。')).assertEqual('success');
      expect(libraryStatusTone(false, '已重命名方案。')).assertEqual('success');
      expect(libraryStatusTone(true, '已复制方案。')).assertEqual('busy');
      expect(formatPlanTimestamp(new Date(2026, 0, 2, 3, 4).getTime())).assertEqual('2026-01-02 03:04');
      expect(formatPlanTimestamp(Number.MAX_VALUE)).assertEqual('未知时间');
    });

    it('searches names and keeps repository order as the default', 0, () => {
      const original: BoothPlan[] = [
        plan('交互 Studio', 'latest', 5), plan('上海展位', 'shanghai', 3), plan('Studio A', 'earlier', 2)
      ];
      const found = visiblePlans(original, '  STUDIO ', 'recent');
      expect(found.map((item: BoothPlan): string => item.id).join(',')).assertEqual('latest,earlier');
      expect(visiblePlans(original, '上海', 'recent')[0].id).assertEqual('shanghai');
      expect(visiblePlans(original, '无结果', 'recent').length).assertEqual(0);
      found.reverse();
      expect(original[0].id).assertEqual('latest');
    });

    it('sorts a name search on a copy', 0, () => {
      const original: BoothPlan[] = [plan('Zebra', 'z', 2), plan('Alpha', 'a', 1)];
      expect(visiblePlans(original, 'a', 'name')[0].id).assertEqual('a');
      expect(original[0].id).assertEqual('z');
      expect(visiblePlans(original, '', 'recent')[0].id).assertEqual('z');
    });

    it('gates creation on real templates and busy state', 0, () => {
      const templates = listTemplates();
      expect(canCreatePlan(false, templates, 'standard')).assertTrue();
      expect(canCreatePlan(false, templates, 'corner')).assertTrue();
      expect(canCreatePlan(false, templates, 'unknown')).assertFalse();
      expect(canCreatePlan(true, templates, 'standard')).assertFalse();
    });

    it('guards a deletion decision when busy or the plan disappeared', 0, () => {
      const plans: BoothPlan[] = [plan('A', 'a', 2)];
      expect(canDecidePlanDeletion(false, plans, 'a')).assertTrue();
      expect(canDecidePlanDeletion(true, plans, 'a')).assertFalse();
      expect(canDecidePlanDeletion(false, plans, 'missing')).assertFalse();
    });

    it('binds feedback severity to the actual operation state', 0, () => {
      expect(libraryStatusTone(true, '')).assertEqual('busy');
      expect(libraryStatusTone(false, '方案库已从主快照恢复。')).assertEqual('none');
      expect(libraryStatusTone(false, '首次启动，方案库为空。')).assertEqual('none');
      expect(libraryStatusTone(false, '方案库已从主快照恢复；备份快照读取失败。')).assertEqual('error');
      expect(libraryStatusTone(false, '展位方案已保存。')).assertEqual('success');
      expect(libraryStatusTone(false, '创建失败：名称无效。')).assertEqual('error');
      expect(libraryStatusTone(false, '已取消删除。')).assertEqual('notice');
    });

    it('combines real category and Chinese name filters', 0, () => {
      const items = listCatalogItems();
      const first: CatalogItem = items[0];
      const id = first.id;
      expect(filterCatalog(items, ALL_CATEGORIES, '').length).assertEqual(10);
      expect(catalogCategories(items).includes(first.category)).assertTrue();
      expect(filterCatalog(items, first.category, ' ' + first.name + ' ')[0].id).assertEqual(id);
      expect(filterCatalog(items, '未纳入目录的分类', first.name).length).assertEqual(0);
      expect(filterCatalog(items, first.category, '未找到的物件').length).assertEqual(0);
    });

    it('normalizes duplicate IDs and uncategorized records without editing the input', 0, () => {
      const items = listCatalogItems();
      const uncategorized: CatalogItem = { id: 'uncategorized', category: '', name: '',
        widthCm: 40, heightCm: 40, imageKey: '' };
      items.push(items[0], uncategorized);
      const cleaned = uniqueCatalogItems(items);
      expect(items.length).assertEqual(12);
      expect(cleaned.length).assertEqual(11);
      expect(catalogCategories(cleaned).includes('未分类')).assertTrue();
      expect(filterCatalog(cleaned, '未分类', '未命名')[0].id).assertEqual(uncategorized.id);
    });

    it('dispatches one selection and suppresses disabled or invalid clicks', 0, () => {
      const item = listCatalogItems()[0];
      const ids: string[] = [];
      const select = (id: string): void => { ids.push(id); };
      dispatchCatalogSelection(item, true, select);
      dispatchCatalogSelection(item, false, select);
      expect(ids.join(',')).assertEqual(item.id);
      item.id = '';
      dispatchCatalogSelection(item, false, select);
      expect(ids.length).assertEqual(1);
    });

    it('sizes the catalog grid from its actual host width', 0, () => {
      expect(catalogColumns(250)).assertEqual(1);
      expect(catalogColumns(350)).assertEqual(2);
      expect(catalogColumns(420)).assertEqual(2);
      expect(catalogColumns(500)).assertEqual(3);
      expect(catalogColumns(800)).assertEqual(4);
    });
  });
}
