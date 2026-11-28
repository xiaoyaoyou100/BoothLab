import { describe, expect, it } from '@ohos/hypium';
import { listCatalogItems } from '../main/ets/catalog/ObjectCatalogData';
import { BoothPlan, LayoutIssue, OperationResult, PlacedObject, Rect } from '../main/ets/model/BoothModels';
import { PlanRepository } from '../main/ets/repository/PlanRepository';
import { MemorySnapshotStorage } from '../main/ets/repository/MemorySnapshotStorage';
import { errorResult } from '../main/ets/repository/PlanValidator';
import { analyzePlan, measureSpace } from '../main/ets/application/PlanAnalysis';
import { exportHighlights } from '../main/ets/application/ExportRenderer';
import { csvTextField, inventoryCsv } from '../main/ets/application/InventoryCsv';
import { duplicateName } from '../main/ets/components/productivity/PlanManagement';

class FailingStorage extends MemorySnapshotStorage {
  fail: boolean = false;
  writes: number = 0;

  write(primary: string, backup: string | null): Promise<OperationResult<boolean>> {
    this.writes++;
    return this.fail ? Promise.resolve(errorResult<boolean>('PERSISTENCE_ERROR', 'Test failure')) :
      super.write(primary, backup);
  }
}

function near(actual: number, value: number): void {
  expect(Math.abs(actual - value) < 1e-9).assertTrue();
}

function fixture(objects: PlacedObject[], templateId: string = 'standard'): BoothPlan {
  return { id: 'fixture', name: '样例', templateId, objects, createdAt: 1, updatedAt: 1 };
}

export default function productivityTest(): void {
  describe('Productivity', () => {
    it('usesOnlyRealIntersectionsAndAffectedReservedZonesForPng', 0, () => {
      const rects = new Map<string, Rect>();
      rects.set('a', { x: 270, y: 340, width: 50, height: 50 });
      rects.set('b', { x: 300, y: 350, width: 50, height: 50 });
      rects.set('edge', { x: 350, y: 350, width: 40, height: 40 });
      const issues: LayoutIssue[] = [
        { code: 'OVERLAP', severity: 'warning', message: '', objectIds: ['a', 'b'] },
        { code: 'OVERLAP', severity: 'warning', message: '', objectIds: ['b', 'a'] },
        { code: 'OVERLAP', severity: 'warning', message: '', objectIds: ['b', 'edge'] },
        { code: 'OVERLAP', severity: 'warning', message: '', objectIds: ['a', 'absent'] },
        { code: 'ENTRY_OCCUPIED', severity: 'warning', message: '', objectIds: ['a'] }
      ];
      const reserved: Rect[] = [{ x: 240, y: 340, width: 120, height: 60 },
        { x: 540, y: 140, width: 60, height: 120 }];
      const highlights = exportHighlights(issues, rects, reserved);
      expect(highlights.overlaps.length).assertEqual(1);
      expect(highlights.overlaps[0].x).assertEqual(300);
      expect(highlights.overlaps[0].y).assertEqual(350);
      expect(highlights.overlaps[0].width).assertEqual(20);
      expect(highlights.overlaps[0].height).assertEqual(40);
      expect(highlights.zones.length).assertEqual(1);
      expect(highlights.zones[0].x).assertEqual(240);
    });

    it('sumsTenRealCatalogItems', 0, () => {
      const items = listCatalogItems();
      const objects: PlacedObject[] = items.map((item, index): PlacedObject => ({
        id: 'obj-' + index, catalogId: item.id, centerX: 75 + (index % 4) * 150,
        centerY: 55 + Math.floor(index / 4) * 115, rotation: 0, zIndex: index
      }));
      const analysis = analyzePlan(fixture(objects));
      expect(analysis.inventory.rows.length).assertEqual(10);
      expect(analysis.inventory.quantity).assertEqual(10);
      near(analysis.inventory.area, 4.54);
      near(analysis.space.occupied, 4.54);
      near(analysis.space.total, 24);
      near(analysis.space.free, 19.46);
      near(analysis.space.occupancy, 4.54 / 24);
    });

    it('computesPairAndTripleCoverage', 0, () => {
      const pair: Rect[] = [{ x: 0, y: 0, width: 120, height: 60 },
        { x: 100, y: 10, width: 80, height: 80 }];
      const union = measureSpace(600, 400, pair, []);
      near(union.occupied, 1.26);
      near(union.overlap, 0.10);
      const same: Rect = { x: 0, y: 0, width: 100, height: 100 };
      const triple = measureSpace(600, 400, [same, same, same], []);
      near(triple.cumulative, 3);
      near(triple.occupied, 1);
      near(triple.overlap, 1);
      near(triple.repeated, 2);
    });

    it('clipsFootprintsAndUnionsReservedRegions', 0, () => {
      const rectangles: Rect[] = [{ x: -50, y: 0, width: 100, height: 100 },
        { x: 50, y: 0, width: 50, height: 100 }];
      const zones: Rect[] = [{ x: 0, y: 0, width: 80, height: 100 },
        { x: 40, y: 20, width: 60, height: 60 }];
      const space = measureSpace(100, 100, rectangles, zones);
      near(space.occupied, 1);
      near(space.cumulative, 1.5);
      near(space.overlap, 0);
      near(space.repeated, 0);
      near(space.reserved, 0.92);
      near(space.reservedOccupied, 0.92);
      near(space.reservedOccupancy, 1);
    });

    it('usesRotatedFootprintsAndReportsBounds', 0, () => {
      const object: PlacedObject = { id: 'obj', catalogId: 'display_table',
        centerX: 571, centerY: 200, rotation: 90, zIndex: 0 };
      const analysis = analyzePlan(fixture([object], 'corner'), true);
      near(analysis.space.reserved, 1.44);
      near(analysis.space.reservedOccupied, 0.708);
      near(analysis.space.occupied, 0.708);
      near(analysis.inventory.area, 0.72);
      expect(analysis.errors).assertEqual(1);
      expect(analysis.warnings).assertEqual(1);
      object.centerX = 300;
      expect(analysis.plan.objects[0].centerX).assertEqual(571);
      expect(analysis.unsaved).assertTrue();
    });

    it('rejectsUnknownItemsAndNonfiniteGeometry', 0, () => {
      expect(() => analyzePlan(fixture([{ id: 'a', catalogId: 'missing', centerX: 0, centerY: 0,
        rotation: 0, zIndex: 0 }]))).assertThrowError("包含未知物件，无法计算完整物料清单。");
      expect(() => measureSpace(600, 400, [{ x: NaN, y: 0, width: 10, height: 10 }], []))
        .assertThrowError("占地或预留区矩形无效。");
      near(measureSpace(600, 400, [], []).reservedOccupancy, 0);
      near(analyzePlan(fixture([])).space.free, 24);
    });

    it('writesBomCRLFAndQuotesText', 0, () => {
      const csv = inventoryCsv(analyzePlan(fixture([])).inventory);
      expect(csv.charCodeAt(0)).assertEqual(65279);
      expect(csv.split('\r\n').length).assertEqual(3);
      expect(csvTextField('中,"\n文')).assertEqual('"中,""\n文"');
      expect(csvTextField('  =2+3')).assertEqual('"\'  =2+3"');
      expect(csv.includes('合计,,,,0,,0.00')).assertTrue();
    });

    it('trimsDuplicateSuffixWithoutSplittingSurrogate', 0, () => {
      const name = duplicateName('a'.repeat(25) + '😀' + '末');
      expect(name).assertEqual('a'.repeat(25) + '（副本）');
      expect(duplicateName('样例')).assertEqual('样例（副本）');
    });

    it('renamesLatestPersistedPlanAndSkipsNoOpWrite', 0, async () => {
      const storage = new FailingStorage();
      const repository = new PlanRepository(storage);
      const created = (await repository.createPlan('原方案', 'standard')).data as BoothPlan;
      const draft = repository.loadPlan(created.id).data as BoothPlan;
      draft.objects.push({ id: 'one', catalogId: 'chair', centerX: 50, centerY: 50, rotation: 90, zIndex: 2 });
      const pending = repository.savePlan(draft);
      const rename = repository.renamePlan(created.id, '  新名称  ');
      expect((await pending).code).assertEqual('OK');
      const updated = (await rename).data as BoothPlan;
      expect(updated.id).assertEqual(created.id);
      expect(updated.name).assertEqual('新名称');
      expect(updated.createdAt).assertEqual(created.createdAt);
      expect(updated.updatedAt > created.updatedAt).assertTrue();
      expect(updated.objects[0].rotation).assertEqual(90);
      expect((await repository.renamePlan(created.id, '新名称')).code).assertEqual('OK');
      expect(storage.writes).assertEqual(3);
      expect((await repository.renamePlan(created.id, '  ')).code).assertEqual('INVALID_ARGUMENT');
      expect((await repository.renamePlan(created.id, '甲'.repeat(31))).code).assertEqual('INVALID_ARGUMENT');
    });

    it('keepsFailedWritesAtomicAndBuildsIndependentCopy', 0, async () => {
      const storage = new FailingStorage();
      const repository = new PlanRepository(storage);
      const source = (await repository.createPlan('原方案', 'corner')).data as BoothPlan;
      source.objects.push({ id: 'one', catalogId: 'chair', centerX: 50, centerY: 50, rotation: 90, zIndex: 2 });
      expect((await repository.savePlan(source)).code).assertEqual('OK');
      storage.fail = true;
      expect((await repository.renamePlan(source.id, '改名')).code).assertEqual('PERSISTENCE_ERROR');
      expect((await repository.duplicatePlan(source.id, '副本')).code).assertEqual('PERSISTENCE_ERROR');
      expect(repository.listPlans().length).assertEqual(1);
      expect(repository.listPlans()[0].name).assertEqual('原方案');
      storage.fail = false;
      const copy = (await repository.duplicatePlan(source.id, '副本')).data as BoothPlan;
      expect(copy.id !== source.id).assertTrue();
      expect(copy.templateId).assertEqual(source.templateId);
      expect(copy.objects[0].id).assertEqual('one');
      expect(copy.objects[0].rotation).assertEqual(90);
      expect(copy.objects[0].zIndex).assertEqual(2);
      copy.objects[0].centerX = 100;
      expect((await repository.savePlan(copy)).code).assertEqual('OK');
      const restored = new PlanRepository(storage);
      expect((await restored.recoverStore()).code).assertEqual('OK');
      expect((restored.loadPlan(source.id).data as BoothPlan).objects[0].centerX).assertEqual(50);
      expect((restored.loadPlan(copy.id).data as BoothPlan).objects[0].centerX).assertEqual(100);
      const deletion = repository.deletePlan(source.id, true);
      const missing = repository.duplicatePlan(source.id, '副本');
      expect((await deletion).code).assertEqual('OK');
      expect((await missing).code).assertEqual('NOT_FOUND');
    });
  });
}

