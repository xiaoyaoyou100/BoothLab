import { BoothPlan, BoothTemplate, LayoutIssue, Rect } from '../model/BoothModels';
import { getCatalogItemById } from '../catalog/ObjectCatalogData';
import { getTemplateById } from '../catalog/BoothTemplates';
import { getFootprintRect, isValidRect } from '../engine/GeometryEngine';
import { validateLayout } from '../engine/LayoutValidator';
import { clonePlan } from '../repository/PlanValidator';
import { Inventory, inventoryFor } from './MaterialInventory';

interface Edge {
  y: number;
  objects: number;
  reserved: number;
}

export interface SpaceMetrics {
  total: number;
  occupied: number;
  free: number;
  occupancy: number;
  cumulative: number;
  overlap: number;
  repeated: number;
  reserved: number;
  reservedOccupied: number;
  reservedOccupancy: number;
}

export interface PlanAnalysis {
  plan: BoothPlan;
  template: BoothTemplate;
  unsaved: boolean;
  inventory: Inventory;
  space: SpaceMetrics;
  issues: LayoutIssue[];
  errors: number;
  warnings: number;
}

export function measureSpace(width: number, height: number, objects: Rect[], reserved: Rect[]): SpaceMetrics {
  if (!Number.isFinite(width * height) || width <= 0 || height <= 0) {
    throw new Error('展位尺寸无效。');
  }
  const xs = new Set<number>();
  let cumulative = 0;
  let clippedCumulative = 0;
  let occupied = 0;
  let overlap = 0;
  let reservedArea = 0;
  let reservedOccupied = 0;
  const clippedObjects: Rect[] = [];
  const clippedReserved: Rect[] = [];
  for (let group = 0; group < 2; group++) {
    const input = group === 0 ? objects : reserved;
    const output = group === 0 ? clippedObjects : clippedReserved;
    for (const rect of input) {
      const right = rect.x + rect.width;
      const bottom = rect.y + rect.height;
      if (!isValidRect(rect) || !Number.isFinite(right) || !Number.isFinite(bottom) ||
        !Number.isFinite(rect.width * rect.height)) {
        throw new Error('占地或预留区矩形无效。');
      }
      if (group === 0) {
        cumulative += rect.width * rect.height;
      }
      const x = Math.max(0, rect.x);
      const y = Math.max(0, rect.y);
      const endX = Math.min(width, right);
      const endY = Math.min(height, bottom);
      if (endX > x && endY > y) {
        output.push({ x, y, width: endX - x, height: endY - y });
        xs.add(x);
        xs.add(endX);
        if (group === 0) {
          clippedCumulative += (endX - x) * (endY - y);
        }
      }
    }
  }
  const bands = Array.from(xs).sort((a, b) => a - b);
  for (let i = 1; i < bands.length; i++) {
    const left = bands[i - 1];
    const right = bands[i];
    const edges: Edge[] = [];
    for (let group = 0; group < 2; group++) {
      for (const rect of group === 0 ? clippedObjects : clippedReserved) {
        if (rect.x < right && rect.x + rect.width > left) {
          edges.push({ y: rect.y, objects: group === 0 ? 1 : 0, reserved: group });
          edges.push({ y: rect.y + rect.height, objects: group === 0 ? -1 : 0, reserved: -group });
        }
      }
    }
    edges.sort((a, b) => a.y - b.y);
    let objectCount = 0;
    let reservedCount = 0;
    let previous = 0;
    for (const edge of edges) {
      const area = (edge.y - previous) * (right - left);
      if (objectCount > 0) {
        occupied += area;
      }
      if (objectCount >= 2) {
        overlap += area;
      }
      if (reservedCount > 0) {
        reservedArea += area;
        if (objectCount > 0) {
          reservedOccupied += area;
        }
      }
      objectCount += edge.objects;
      reservedCount += edge.reserved;
      previous = edge.y;
    }
  }
  const total = width * height;
  return {
    total: total / 10000, occupied: occupied / 10000, free: Math.max(0, total - occupied) / 10000,
    occupancy: occupied / total, cumulative: cumulative / 10000, overlap: overlap / 10000,
    repeated: Math.max(0, clippedCumulative - occupied) / 10000, reserved: reservedArea / 10000,
    reservedOccupied: reservedOccupied / 10000,
    reservedOccupancy: reservedArea > 0 ? reservedOccupied / reservedArea : 0
  };
}

export function analyzePlan(input: BoothPlan, unsaved: boolean = false): PlanAnalysis {
  const template = getTemplateById(input.templateId);
  if (template === undefined) {
    throw new Error('未知的展位模板。');
  }
  const inventory = inventoryFor(input);
  const issues = validateLayout(template, input.objects);
  const invalid = issues.find((issue: LayoutIssue): boolean => issue.code === 'INVALID_ARGUMENT');
  if (invalid !== undefined) {
    throw new Error(invalid.message);
  }
  const plan = clonePlan(input);
  const footprints: Rect[] = [];
  for (const object of plan.objects) {
    const item = getCatalogItemById(object.catalogId);
    if (item === undefined) {
      throw new Error('未知物件：' + object.catalogId);
    }
    const rect = getFootprintRect(object, item).data;
    if (rect === undefined) {
      throw new Error('物件占地无效：' + object.id);
    }
    footprints.push(rect);
  }
  const space = measureSpace(template.widthCm, template.heightCm, footprints, template.reservedAreas);
  const errors = issues.filter((issue: LayoutIssue): boolean => issue.severity === 'error').length;
  return { plan, template, unsaved, inventory, space, issues, errors, warnings: issues.length - errors };
}

