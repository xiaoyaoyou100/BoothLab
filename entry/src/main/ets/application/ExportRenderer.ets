import { LengthMetricsUnit } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { getCatalogItemById } from '../catalog/ObjectCatalogData';
import { CatalogItem, LayoutIssue, PlacedObject, Rect } from '../model/BoothModels';
import { drawObjectVisual } from '../components/catalog/ObjectVisuals';
import { getTemplatePreviewGeometry, TemplateSideSegment } from '../components/plan/PlanThumbnail';
import { BOOTH_FLOOR, BOOTH_WALL, ENTRY_EDGE, ENTRY_FILL, OPEN_EDGE } from '../components/CanvasVisualTheme';
import { Studio } from '../components/StudioTheme';
import { PlanAnalysis } from './PlanAnalysis';
import { getFootprintRect, overlapsPositive } from '../engine/GeometryEngine';
import { resolveCanvasLabel } from '../components/editor/EditorWorkspace';

export interface ExportSettings {
  width: number;
  grid: boolean;
  names: boolean;
  dimensions: boolean;
  title: boolean;
  issues: boolean;
}

export interface PngExport {
  bytes: ArrayBuffer;
  fallback: string[];
}

interface ExportObject {
  placement: PlacedObject;
  item: CatalogItem;
  rect: Rect;
}

interface ExportLabel {
  text: string;
  rect: Rect;
}

interface ExportLegend {
  name: string;
  number: number;
  quantity: number;
}

export interface ExportHighlights {
  overlaps: Rect[];
  zones: Rect[];
}

export function exportHighlights(issues: LayoutIssue[], footprints: Map<string, Rect>,
  reserved: Rect[]): ExportHighlights {
  const overlaps: Rect[] = [];
  const seen = new Set<string>();
  const occupied = new Set<string>();
  for (const issue of issues) {
    if (issue.code === 'OVERLAP' && issue.objectIds.length === 2) {
      const a = footprints.get(issue.objectIds[0]);
      const b = footprints.get(issue.objectIds[1]);
      if (a !== undefined && b !== undefined && overlapsPositive(a, b)) {
        const x = Math.max(a.x, b.x);
        const y = Math.max(a.y, b.y);
        const width = Math.min(a.x + a.width, b.x + b.width) - x;
        const height = Math.min(a.y + a.height, b.y + b.height) - y;
        const key = [x, y, width, height].join(',');
        if (!seen.has(key)) {
          overlaps.push({ x, y, width, height });
          seen.add(key);
        }
      }
    } else if (issue.code === 'ENTRY_OCCUPIED') {
      issue.objectIds.forEach((id: string) => { occupied.add(id); });
    }
  }
  const zones = reserved.filter((zone: Rect): boolean => Array.from(occupied).some((id: string): boolean => {
    const footprint = footprints.get(id);
    return footprint !== undefined && overlapsPositive(zone, footprint);
  }));
  return { overlaps, zones };
}

function paintHighlights(context: CanvasRenderer, regions: Rect[], color: string, fill: string): void {
  context.strokeStyle = color;
  context.fillStyle = fill;
  context.lineWidth = 2.3;
  for (const rect of regions) {
    context.fillRect(rect.x, rect.y, rect.width, rect.height);
    context.strokeRect(rect.x, rect.y, rect.width, rect.height);
  }
}

function paintLabels(context: CanvasRenderer, objects: ExportObject[], bounds: Rect, reserved: Rect[]): ExportLegend[] {
  const avoid = reserved.concat(objects.map((object: ExportObject): Rect => object.rect));
  const labels: ExportLabel[] = [];
  context.font = '11px sans-serif';
  context.textAlign = 'center';
  context.textBaseline = 'middle';
  for (const object of objects) {
    const name = object.item.name;
    const label = resolveCanvasLabel(object.rect, context.measureText(name).width + 8, 14, bounds, avoid, false);
    if (label === null) {
      return paintNumberedLabels(context, objects, bounds, reserved);
    }
    labels.push({ text: name, rect: label });
    avoid.push(label);
  }
  for (const label of labels) {
    paintLabel(context, label.text, label.rect);
  }
  return [];
}

function paintNumberedLabels(context: CanvasRenderer, objects: ExportObject[], bounds: Rect,
  reserved: Rect[]): ExportLegend[] {
  const legend = new Map<string, ExportLegend>();
  const avoid = reserved.concat(objects.map((object: ExportObject): Rect => object.rect));
  const badges: Rect[] = [];
  context.font = 'bold 11px sans-serif';
  for (const object of objects) {
    const item = object.item;
    const entry: ExportLegend = legend.get(item.id) ??
      { name: item.name, number: legend.size + 1, quantity: 0 };
    entry.quantity++;
    legend.set(item.id, entry);
    const number = entry.number.toString();
    const badgeWidth = context.measureText(number).width + 8;
    const anchor: Rect = { x: object.placement.centerX, y: object.placement.centerY, width: 0, height: 0 };
    const badge = resolveCanvasLabel(object.rect, badgeWidth, 13, bounds, avoid, false) ??
      resolveCanvasLabel(anchor, badgeWidth, 13, object.rect, badges, true);
    if (badge !== null) {
      paintLabel(context, number, badge);
      badges.push(badge);
      avoid.push(badge);
    }
  }
  return Array.from(legend.values());
}

function paintLabel(context: CanvasRenderer, text: string, box: Rect): void {
  context.fillStyle = '#FFFFFF';
  context.fillRect(box.x, box.y, box.width, box.height);
  context.fillStyle = Studio.brandInk;
  context.fillText(text, box.x + box.width / 2, box.y + box.height / 2);
}

function strokeSides(context: CanvasRenderer, sides: TemplateSideSegment[], color: string, width: number): void {
  context.strokeStyle = color;
  context.lineWidth = width;
  context.beginPath();
  for (const side of sides) {
    context.moveTo(side.x1, side.y1);
    context.lineTo(side.x2, side.y2);
  }
  context.stroke();
}

export function renderExport(context: CanvasRenderer, report: PlanAnalysis, settings: ExportSettings,
  width: number): string[] {
  const template = report.template;
  const fallback = new Set<string>();
  const height = width * 0.75;
  const fontScale = width / 1200;
  const margin = 65 * fontScale;
  const top = (settings.title ? 116 : report.unsaved ? 67 : 53) * fontScale;
  const bottom = ((settings.issues ? 145 : 47) + (settings.dimensions ? 25 : 0) +
    (settings.names ? 80 : 0)) * fontScale;
  const scale = Math.min((width - margin * 2) / template.widthCm,
    (height - top - bottom) / template.heightCm);
  const x = (width - template.widthCm * scale) / 2;
  const y = top + (height - top - bottom - template.heightCm * scale) / 2;
  context.fillStyle = Studio.page;
  context.fillRect(0, 0, width, height);
  context.fillStyle = Studio.text;
  context.textAlign = 'left';
  context.textBaseline = 'middle';
  if (settings.title) {
    context.font = 'bold ' + (34 * fontScale) + 'px sans-serif';
    context.fillText(report.plan.name, margin, 48 * fontScale, width - 2 * margin);
    context.font = (20 * fontScale) + 'px sans-serif';
    context.fillText('展构 · BoothLab  /  ' + template.name, margin, 87 * fontScale);
  }
  if (report.unsaved) {
    const message = '草稿 · 当前未保存版本';
    context.font = 'bold ' + (17 * fontScale) + 'px sans-serif';
    const badgeWidth = context.measureText(message).width + 24 * fontScale;
    const badgeX = width - margin - badgeWidth;
    const badgeY = (settings.title ? 87 : 31) * fontScale;
    context.fillStyle = Studio.warningTint;
    context.fillRect(badgeX, badgeY - 14 * fontScale, badgeWidth, 28 * fontScale);
    context.fillStyle = Studio.warning;
    context.fillText(message, badgeX + 12 * fontScale, badgeY);
  }
  const geometry = getTemplatePreviewGeometry(template);
  if (geometry === null) {
    throw new Error('无法绘制展位模板。');
  }
  context.save();
  context.translate(x, y);
  context.scale(scale, scale);
  context.fillStyle = BOOTH_FLOOR;
  context.fillRect(0, 0, template.widthCm, template.heightCm);
  for (const region of geometry.reservedAreas) {
    context.fillStyle = ENTRY_FILL;
    context.fillRect(region.x, region.y, region.width, region.height);
    context.strokeStyle = ENTRY_EDGE;
    context.lineWidth = 1;
    context.strokeRect(region.x, region.y, region.width, region.height);
  }
  if (settings.grid) {
    for (let step = 50; step <= 100; step += 50) {
      context.strokeStyle = step === 100 ? '#C0D3CB' : '#DBE6E0';
      context.lineWidth = 0.65;
      context.beginPath();
      for (let gx = step; gx < template.widthCm; gx += step) {
        context.moveTo(gx, 0);
        context.lineTo(gx, template.heightCm);
      }
      for (let gy = step; gy < template.heightCm; gy += step) {
        context.moveTo(0, gy);
        context.lineTo(template.widthCm, gy);
      }
      context.stroke();
    }
  }
  strokeSides(context, geometry.walls, BOOTH_WALL, 4);
  context.setLineDash([8, 6]);
  strokeSides(context, geometry.openSides, OPEN_EDGE, 2);
  context.setLineDash([]);
  const objects: ExportObject[] = [];
  const footprints = new Map<string, Rect>();
  const ordered = report.plan.objects.slice().sort((a: PlacedObject, b: PlacedObject): number => a.zIndex - b.zIndex);
  for (const placement of ordered) {
    const item = getCatalogItemById(placement.catalogId);
    if (item !== undefined) {
      const rect = getFootprintRect(placement, item).data;
      if (rect !== undefined) {
        footprints.set(placement.id, rect);
        objects.push({ placement, item, rect });
      }
      if (!drawObjectVisual(context, item.imageKey, placement.centerX, placement.centerY,
        item.widthCm, item.heightCm, placement.rotation)) {
        fallback.add(item.name);
      }
    }
  }
  if (settings.issues) {
    const highlights = exportHighlights(report.issues, footprints, geometry.reservedAreas);
    paintHighlights(context, highlights.zones, '#E38322', 'rgba(245, 158, 66, 0.20)');
    paintHighlights(context, highlights.overlaps, '#BA362D', 'rgba(234, 84, 75, 0.21)');
  }
  const booth: Rect = { x: 0, y: 0, width: template.widthCm, height: template.heightCm };
  const legend = settings.names ? paintLabels(context, objects, booth, geometry.reservedAreas) : [];
  context.restore();
  context.fillStyle = Studio.text;
  context.font = (18 * fontScale) + 'px sans-serif';
  if (settings.dimensions) {
    context.textAlign = 'center';
    context.fillText(template.widthCm + ' cm', width / 2, y + template.heightCm * scale + 20 * fontScale);
    context.save();
    context.translate(x - 21 * fontScale, y + template.heightCm * scale / 2);
    context.rotate(-Math.PI / 2);
    context.fillText(template.heightCm + ' cm', 0, 0);
    context.restore();
  }
  if (legend.length > 0) {
    const legendTop = y + template.heightCm * scale + (settings.dimensions ? 44 : 22) * fontScale;
    const cell = (width - 2 * margin) / 4;
    context.textAlign = 'left';
    context.fillStyle = Studio.text;
    context.font = (16 * fontScale) + 'px sans-serif';
    legend.forEach((entry: ExportLegend, index: number): void => {
      context.fillText(entry.number + ' · ' + entry.name + ' × ' + entry.quantity,
        margin + index % 4 * cell, legendTop + Math.floor(index / 4) * 20 * fontScale, cell - 8 * fontScale);
    });
  }
  if (settings.issues) {
    context.textAlign = 'left';
    const policyY = height - 124 * fontScale;
    context.fillText('布局检查（教学规则）  ·  ' + report.errors + ' 项错误  ·  ' + report.warnings + ' 项提醒',
      margin, policyY, width - 2 * margin);
    const descriptions = new Set<string>();
    for (const issue of report.issues) {
      descriptions.add(issueDescription(issue));
    }
    context.font = (15 * fontScale) + 'px sans-serif';
    Array.from(descriptions).slice(0, 4).forEach((message: string, index: number): void => {
      context.fillText(message, margin, policyY + (22 + index * 20) * fontScale, width - 2 * margin);
    });
  }
  return Array.from(fallback);
}

function issueDescription(issue: LayoutIssue): string {
  switch (issue.code) {
    case 'OVERLAP': return '物件占位重叠，请调整间距。';
    case 'ENTRY_OCCUPIED': return '物件占用提示性预留区，请确认是否需要保持空置。';
    case 'OUT_OF_BOUNDS': return '物件超出展位边界，请移回展位内。';
    case 'BLOCKED_AREA': return '物件位于禁放区，请移出该区域。';
    default: return issue.message;
  }
}

export async function encodeExport(report: PlanAnalysis, settings: ExportSettings): Promise<PngExport> {
  const width = settings.width;
  const height = width * 0.75;
  const canvas = new OffscreenCanvas(width, height, LengthMetricsUnit.PX);
  const context = canvas.getContext('2d', new RenderingContextSettings(true));
  const fallback = renderExport(context, report, settings, width);
  const pixels = context.getPixelMap(0, 0, width, height);
  const packer = image.createImagePacker();
  try {
    const bytes = await packer.packToData(pixels, { format: 'image/png', quality: 100 });
    return { bytes, fallback };
  } finally {
    try {
      await pixels.release();
    } finally {
      await packer.release();
    }
  }
}

