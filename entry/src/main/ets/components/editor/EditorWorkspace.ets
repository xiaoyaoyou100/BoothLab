/**
 * BoothLab M2-I01 editor workspace.
 *
 * Mechanical extraction of the M1/M2-A editor page: one Canvas draws the booth,
 * the 10 cm logical grid, walls/open sides from the catalog template, reserved
 * reminder areas, committed objects, selection and the drag preview. Hit
 * testing is geometric; there is no second overlay layer.
 *
 * The component is a child of the application shell. It receives an opening
 * plan snapshot and imports it once in aboutToAppear; the plan prop is never
 * re-applied after that, so parent rebuilds and save completions cannot erase
 * the editor's local history. Only effective formal changes (when the
 * controller's session revision advances) are reported through onChanged.
 *
 * All drawing uses Canvas-local vp. The viewport converts world cm to vp
 * exactly once, and touch coordinates are already Canvas-local vp, so no
 * density multiplication is applied here.
 */

import {
  BoothPlan,
  BoothTemplate,
  CatalogItem,
  LayoutIssue,
  OperationCode,
  PlacedObject,
  Point,
  Rect,
  Rotation,
  Side,
  Viewport
} from '../../model/BoothModels';
import { SaveState } from '../../model/M2Contracts';
import { listCatalogItems } from '../../catalog/ObjectCatalogData';
import { EditorController } from '../../engine/EditorController';
import { EditorChangeNotifier } from '../../application/EditorChangeNotifier';
import {
  DEFAULT_VIEWPORT_PADDING_VP,
  screenToWorld,
  worldToScreen
} from '../../engine/GeometryEngine';
import {
  BOOTH_FLOOR,
  BOOTH_WALL,
  BOUNDS_ERROR,
  CANVAS_BACKGROUND,
  ENTRY_EDGE,
  ENTRY_FILL,
  ENTRY_WARNING,
  MAJOR_GRID,
  MINOR_GRID,
  OBJECT_LABEL,
  OPEN_EDGE,
  OVERLAP_WARNING,
  SELECTED_LABEL,
  SELECTION_COLOR
} from '../CanvasVisualTheme';
import {
  EditorViewState,
  EditorViewBookmark,
  bookmarkEditorView, createEditorView, zoomEditorView, panEditorView,
  focusEditorView, fitEditorView, VIEW_ZOOM_STEP, VIEW_ZOOM_MIN, VIEW_ZOOM_MAX
} from './EditorViewTransform';
import { drawObjectVisual } from '../catalog/ObjectVisuals';
import { observeObjectImages } from '../catalog/ObjectImageLoader';
import { ObjectCatalogPicker } from '../catalog/ObjectCatalogPicker';
import { EditorBackAction, editorBackAction } from '../../application/EditorOrientationCoordinator';
import { EditorBackHandler } from './EditorBackHandler';

import { Studio } from '../StudioTheme';

const COLOR_PAGE: string = Studio.page;
const COLOR_PRIMARY: string = Studio.primary;
const COLOR_TEXT: string = Studio.text;
const COLOR_CANVAS: string = CANVAS_BACKGROUND;
const COLOR_MUTED: string = Studio.muted;
const COLOR_DANGER: string = Studio.danger;
const COLOR_WARNING: string = Studio.warning;

export const GRID_MINOR_STEP_CM: number = 50;
export const GRID_MAJOR_STEP_CM: number = 100;
export const GRID_MIN_SPACING_VP: number = 8;
export const WALL_LINE_WIDTH_VP: number = 3;
export const OPEN_LINE_WIDTH_VP: number = 1.2;
export const SELECTION_LINE_WIDTH_VP: number = 1.8;
export const ISSUE_LINE_WIDTH_VP: number = 1.7;
export const NORMAL_LABEL_FONT_VP: number = 10;
export const SELECTED_LABEL_FONT_VP: number = 12;
const LABEL_GAP_VP: number = 5;

const OPEN_SIDE_DASH: number[] = [5, 4];

function lengthToVp(value: Length): number {
  if (typeof value === 'number') {
    return Number.isFinite(value) && value > 0 ? value : 0;
  }
  if (typeof value === 'string') {
    const parsed: number = parseFloat(value);
    return Number.isFinite(parsed) && parsed > 0 ? parsed : 0;
  }
  return 0;
}

export function formatCm(value: number): string {
  if (!Number.isFinite(value)) {
    return '—';
  }
  if (Number.isInteger(value)) {
    return value.toString();
  }
  return value.toFixed(1);
}

export function formatMeters(cm: number): string {
  if (!Number.isFinite(cm)) {
    return '—';
  }
  const metres: number = cm / 100;
  if (Number.isInteger(metres)) {
    return metres.toString();
  }
  return metres.toFixed(1);
}

/**
 * Truthful save/closing label. The externally owned saveState remains the
 * source of truth; saveBusy and closing only refine the wording while a real
 * save/leave is in progress. A real SaveError always wins over the transient
 * closing wording.
 */
export function formatSaveStateLabel(saveState: SaveState, saveBusy: boolean,
  closing: boolean): string {
  if (saveState === 'SaveError') {
    return '保存失败';
  }
  if (closing) {
    return saveState === 'Saving' || saveBusy ? '正在保存并返回' : '正在返回';
  }
  if (saveBusy || saveState === 'Saving') {
    return '保存中';
  }
  if (saveState === 'Saved') {
    return '已保存';
  }
  if (saveState === 'Dirty') {
    return '未保存';
  }
  return '未保存';
}

export function formatSaveButtonLabel(saveState: SaveState, saveBusy: boolean,
  closing: boolean): string {
  if (closing) {
    return '返回中';
  }
  if (saveBusy || saveState === 'Saving') {
    return '保存中';
  }
  if (saveState === 'SaveError') {
    return '重试';
  }
  return '保存';
}

export function canSaveAction(locked: boolean, saveBusy: boolean,
  saveState: SaveState): boolean {
  if (locked || saveBusy || saveState === 'Saving') {
    return false;
  }
  return true;
}

export function canBackAction(closing: boolean): boolean {
  return !closing;
}

export function canUndoAction(canUndo: boolean, dragging: boolean, locked: boolean): boolean {
  return canUndo && !dragging && !locked;
}

export function canRedoAction(canRedo: boolean, dragging: boolean, locked: boolean): boolean {
  return canRedo && !dragging && !locked;
}

export function canDeleteAction(hasSelection: boolean, dragging: boolean,
  locked: boolean): boolean {
  return hasSelection && !dragging && !locked;
}

export function canRotateAction(hasSelection: boolean, dragging: boolean,
  locked: boolean): boolean {
  return hasSelection && !dragging && !locked;
}

export function canCenterAction(hasSelection: boolean, dragging: boolean,
  locked: boolean): boolean {
  return hasSelection && !dragging && !locked;
}

export function canAddAction(locked: boolean, dragging: boolean): boolean {
  return !locked && !dragging;
}

export function formatObjectCount(count: number): string {
  if (!Number.isFinite(count) || count < 0) {
    return '物件 0 件';
  }
  return '物件 ' + Math.floor(count).toString() + ' 件';
}

export function formatLayoutIssueSummary(count: number): string {
  if (!Number.isFinite(count) || count <= 0) {
    return '布局正常';
  }
  return '布局提醒 ' + Math.floor(count).toString() + ' 条';
}

export function formatSelectedCenterText(centerX: number, centerY: number): string {
  if (!Number.isFinite(centerX) || !Number.isFinite(centerY)) {
    return '中心坐标无效';
  }
  return '中心 (' + formatCm(centerX) + ', ' + formatCm(centerY) + ') cm';
}

export function formatFootprintText(widthCm: number, heightCm: number): string {
  if (!Number.isFinite(widthCm) || !Number.isFinite(heightCm) ||
    widthCm <= 0 || heightCm <= 0) {
    return '占位尺寸未知';
  }
  return '占位 ' + formatCm(widthCm) + '×' + formatCm(heightCm) + ' cm';
}

export function formatRotationText(rotation: number): string {
  if (!Number.isFinite(rotation)) {
    return '旋转 —';
  }
  return '旋转 ' + Math.round(rotation).toString() + '°';
}

export function formatIssueTypeLabel(code: string): string {
  if (code === 'OVERLAP') {
    return '重叠';
  }
  if (code === 'ENTRY_OCCUPIED') {
    return '预留区';
  }
  if (code === 'BLOCKED_AREA') {
    return '禁放区';
  }
  if (code === 'OUT_OF_BOUNDS') {
    return '越界';
  }
  return '数据异常';
}

export function formatIssueSeverityLabel(severity: string): string {
  if (severity === 'error') {
    return '错误';
  }
  if (severity === 'warning') {
    return '提醒';
  }
  return '提示';
}

export function formatIssueIdsLabel(objectIds: string[]): string {
  if (objectIds.length === 0) {
    return '展位或数据';
  }
  let text: string = '';
  for (let i = 0; i < objectIds.length; i++) {
    if (i > 0) {
      text += ' / ';
    }
    text += objectIds[i];
  }
  return text;
}

/**
 * Highest-severity issue linked to one object. Used only for selected-object
 * presentation (outline colour and the property badge), never for placement.
 */
export function findIssueSeverityForObject(issues: LayoutIssue[], objectId: string): string {
  if (objectId === '') {
    return '';
  }
  let hasWarning: boolean = false;
  for (let i = 0; i < issues.length; i++) {
    const issue: LayoutIssue = issues[i];
    let linked: boolean = false;
    for (let j = 0; j < issue.objectIds.length; j++) {
      if (issue.objectIds[j] === objectId) {
        linked = true;
        break;
      }
    }
    if (!linked) {
      continue;
    }
    if (issue.severity === 'error') {
      return 'error';
    }
    if (issue.severity === 'warning') {
      hasWarning = true;
    }
  }
  return hasWarning ? 'warning' : '';
}

/**
 * Screen-space draw request for one committed/preview object. widthVp and
 * heightVp are always the UNROTATED catalog extents scaled once by the
 * existing viewport; rotation is passed through unchanged exactly once.
 */
export interface ObjectVisualDraw {
  imageKey: string;
  centerX: number;
  centerY: number;
  widthVp: number;
  heightVp: number;
  rotation: Rotation;
}

/**
 * Resolves one object's Canvas-local draw request. The world centre goes
 * through the existing worldToScreen transform; the drawn extents come from
 * the real catalog's unrotated widthCm/heightCm multiplied by viewport.scale.
 * No rotated footprint is used here, so 90/270 cannot be swapped twice.
 */
export function resolveObjectVisualDraw(viewport: Viewport | null,
  object: PlacedObject, catalog: CatalogItem): ObjectVisualDraw | null {
  if (viewport === null) {
    return null;
  }
  if (!Number.isFinite(catalog.widthCm) || !Number.isFinite(catalog.heightCm) ||
    catalog.widthCm <= 0 || catalog.heightCm <= 0) {
    return null;
  }
  const world: Point = { x: object.centerX, y: object.centerY };
  const screen = worldToScreen(world, viewport);
  if (screen.code !== 'OK' || screen.data === undefined) {
    return null;
  }
  const widthVp: number = viewport.scale * catalog.widthCm;
  const heightVp: number = viewport.scale * catalog.heightCm;
  if (!Number.isFinite(widthVp) || !Number.isFinite(heightVp) ||
    widthVp <= 0 || heightVp <= 0) {
    return null;
  }
  const draw: ObjectVisualDraw = {
    imageKey: typeof catalog.imageKey === 'string' ? catalog.imageKey : '',
    centerX: screen.data.x,
    centerY: screen.data.y,
    widthVp: widthVp,
    heightVp: heightVp,
    rotation: object.rotation
  };
  return draw;
}

/**
 * Resolves one committed/preview object through the frozen controller catalog
 * lookup and then the cm -> vp draw helper. An unknown catalog id returns null
 * so the Canvas skips it instead of inventing a footprint or image key.
 */
export function resolveObjectVisualForCatalogId(controller: EditorController,
  viewport: Viewport | null, object: PlacedObject): ObjectVisualDraw | null {
  const catalogResult = controller.getCatalogItem(object.catalogId);
  if (catalogResult.code !== 'OK' || catalogResult.data === undefined) {
    return null;
  }
  return resolveObjectVisualDraw(viewport, object, catalogResult.data);
}

/**
 * Finds a legal centre near the booth centre for a catalog item. Overlap is
 * allowed (the layout panel reports it); only complete containment in the
 * booth is required. Unknown/invalid dimensions have no legal centre.
 */
export function findLegalAddCenter(template: BoothTemplate,
  item: CatalogItem): Point | null {
  if (!Number.isFinite(item.widthCm) || !Number.isFinite(item.heightCm) ||
    item.widthCm <= 0 || item.heightCm <= 0) {
    return null;
  }
  const halfWidth: number = item.widthCm / 2;
  const halfHeight: number = item.heightCm / 2;
  const minX: number = halfWidth;
  const maxX: number = template.widthCm - halfWidth;
  const minY: number = halfHeight;
  const maxY: number = template.heightCm - halfHeight;
  if (minX > maxX || minY > maxY) {
    return null;
  }
  const centerX: number = Math.min(Math.max(template.widthCm / 2, minX), maxX);
  const centerY: number = Math.min(Math.max(template.heightCm / 2, minY), maxY);
  const center: Point = { x: centerX, y: centerY };
  return center;
}

/** Picker selection is blocked while dragging or while the editor is locked. */
export function isPickerDisabled(locked: boolean, dragging: boolean): boolean {
  return locked || dragging;
}

// ------------------------------------------------------------------
// CV-01-A visual-contract helpers (pure, unit-testable)
// ------------------------------------------------------------------

/** Grid lines are suppressed once their world spacing drops below 8 vp. */
export function isGridVisible(stepCm: number, scale: number): boolean {
  return Number.isFinite(stepCm) && Number.isFinite(scale) &&
    stepCm > 0 && scale > 0 && stepCm * scale >= GRID_MIN_SPACING_VP;
}

/** ArkUI Canvas measureText returns vp on the default vp context. */
export function canvasLabelFont(selected: boolean): string {
  return selected ? 'bold ' + SELECTED_LABEL_FONT_VP + 'vp sans-serif' :
    NORMAL_LABEL_FONT_VP + 'vp sans-serif';
}


const DRAW_OVERLAP: number = 1;
const DRAW_ENTRY: number = 2;
const DRAW_ERROR: number = 4;

interface CanvasObjectFrame {
  id: string;
  catalogId: string;
  rect: Rect;
  committed: Rect;
  issue: number;
  preview: boolean;
}


export function collectCanvasIssues(issues: LayoutIssue[]): Map<string, number> {
  const result: Map<string, number> = new Map<string, number>();
  for (const issue of issues) {
    const flag: number = issue.code === 'OVERLAP' ? DRAW_OVERLAP :
      (issue.code === 'ENTRY_OCCUPIED' ? DRAW_ENTRY : (issue.severity === 'error' ? DRAW_ERROR : 0));
    if (flag !== 0) {
      for (const id of issue.objectIds) {
        result.set(id, (result.get(id) ?? 0) | flag);
      }
    }
  }
  return result;
}

function rectIntersects(a: Rect, b: Rect): boolean {
  return a.x < b.x + b.width && a.x + a.width > b.x &&
    a.y < b.y + b.height && a.y + a.height > b.y;
}

function paddedRect(rect: Rect, padding: number): Rect {
  return { x: rect.x - padding, y: rect.y - padding,
    width: rect.width + padding * 2, height: rect.height + padding * 2 };
}

export function resolveCanvasLabel(rect: Rect, width: number, height: number,
  bounds: Rect, avoid: Rect[], allowCornerFallback: boolean): Rect | null {
  if (!(width > 0) || !(height > 0) || !Number.isFinite(width) || !Number.isFinite(height)) {
    return null;
  }
  const gap: number = LABEL_GAP_VP;
  const cx: number = rect.x + (rect.width - width) / 2;
  const cy: number = rect.y + (rect.height - height) / 2;
  const positions: Point[] = [
    { x: cx, y: rect.y - height - gap },
    { x: cx, y: rect.y + rect.height + gap },
    { x: rect.x + rect.width + gap, y: cy },
    { x: rect.x - width - gap, y: cy }
  ];
  const right: number = bounds.x + bounds.width;
  const bottom: number = bounds.y + bounds.height;
  if (allowCornerFallback) {
    positions.push(
      { x: bounds.x + gap, y: bounds.y + gap }, { x: right - width - gap, y: bounds.y + gap },
      { x: bounds.x + gap, y: bottom - height - gap }, { x: right - width - gap, y: bottom - height - gap });
  }
  for (let i = 0; i < positions.length; i++) {
    const pos: Point = positions[i];
    const box: Rect = { x: pos.x, y: pos.y, width: width, height: height };
    if (box.x >= bounds.x + 1 && box.y >= bounds.y + 1 &&
      box.x + width <= right - 1 && box.y + height <= bottom - 1 &&
      !avoid.some((other: Rect): boolean => rectIntersects(box, other))) {
      return box;
    }
  }
  return null;
}

/** Truthful outcome of one picker selection attempt. */
export interface CatalogAddAttempt {
  code: OperationCode;
  message: string;
  catalogId: string;
  catalogItem: CatalogItem | null;
  center: Point | null;
  addedObject: PlacedObject | null;
}

/**
 * The single picker -> existing-add-path adapter. It validates the catalogId
 * through the frozen controller/catalog lookup, finds a legal centre and calls
 * the existing Controller add path exactly once. It never selects the new
 * object, never changes preview/drag/history state itself, and never reports a
 * success before Controller confirms one.
 */
export function addCatalogObject(controller: EditorController,
  catalogId: string, disabled: boolean): CatalogAddAttempt {
  if (disabled) {
    return {
      code: 'INVALID_ARGUMENT',
      message: '添加失败：当前不可添加物件，请先结束拖动或等待操作完成',
      catalogId: catalogId,
      catalogItem: null,
      center: null,
      addedObject: null
    };
  }
  const catalogResult = controller.getCatalogItem(catalogId);
  if (catalogResult.code !== 'OK' || catalogResult.data === undefined) {
    return {
      code: 'NOT_FOUND',
      message: '添加失败：物件类型不在目录中',
      catalogId: catalogId,
      catalogItem: null,
      center: null,
      addedObject: null
    };
  }
  const item: CatalogItem = catalogResult.data;
  const center: Point | null = findLegalAddCenter(controller.getTemplate(), item);
  if (center === null) {
    return {
      code: 'OUT_OF_BOUNDS',
      message: '添加失败：展位内没有可容纳该物件的中心位置',
      catalogId: catalogId,
      catalogItem: item,
      center: null,
      addedObject: null
    };
  }
  const added = controller.addObject(catalogId, center);
  if (added.code === 'OK' && added.data !== undefined) {
    return {
      code: 'OK',
      message: '添加成功',
      catalogId: catalogId,
      catalogItem: item,
      center: center,
      addedObject: added.data
    };
  }
  let message: string = '添加失败：' + added.message;
  if (added.code === 'OUT_OF_BOUNDS') {
    message = '添加被拒绝：物件占位会超出展位边界';
  } else if (added.code === 'NOT_FOUND') {
    message = '添加失败：物件类型不在目录中';
  } else if (added.code === 'INVALID_ARGUMENT') {
    message = '添加失败：输入无效，未添加物件';
  }
  return {
    code: added.code,
    message: message,
    catalogId: catalogId,
    catalogItem: item,
    center: center,
    addedObject: null
  };
}

function findTouch(touches: TouchObject[], id: number): TouchObject | null {
  for (let i = 0; i < touches.length; i++) {
    if (touches[i].id === id) {
      return touches[i];
    }
  }
  return null;
}

@Component
struct WorkspaceTool {
  @Prop label: string = '';
  @Prop elementId: string = '';
  @Prop available: boolean = true;
  @Prop active: boolean = false;
  @Prop buttonWidth: Length = 44;
  @Prop danger: boolean = false;
  @Prop description: string = '';
  action: () => void = () => {};

  build() {
    Button(this.label)
      .id(this.elementId)
      .type(ButtonType.Normal)
      .height(Studio.control)
      .width(this.buttonWidth)
      .padding(0)
      .borderRadius(Studio.corner)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .backgroundColor(this.danger ? Studio.dangerTint : this.active ? COLOR_PRIMARY : Studio.tint)
      .fontColor(this.danger ? COLOR_DANGER : this.active ? Studio.surface : Studio.brandInk)
      .enabled(this.available)
      .opacity(this.available ? 1 : Studio.disabled)
      .accessibilityText(this.description || this.label)
      .onClick(() => { this.action(); })
  }
}

@Component
export struct EditorWorkspace {
  /** Opening snapshot. Imported once; later local edits stay inside the controller. */
  @Prop plan: BoothPlan;
  @Prop saveState: SaveState = 'Dirty';
  @Prop saveBusy: boolean = false;
  /** Set by the shell while it waits for the final save before leaving. */
  @Prop closing: boolean = false;
  @Prop message: string = '';
  @Prop @Watch('onLandscapeChanged') landscape: boolean = false;
  @Prop @Watch('onDirectionPendingChanged') orientationPending: boolean = false;
  @Prop directionMessage: string = '';
  @Prop windowWidth: number = 0;
  backHandler: EditorBackHandler = new EditorBackHandler();
  onOrientationRequest: (landscape: boolean) => boolean = () => false;
  onChanged: (plan: BoothPlan) => void = () => {};
  onSave: () => void = () => {};
  onResults: () => void = () => {};
  onBack: () => void = () => {};

  private controller: EditorController = new EditorController('standard');
  private context: CanvasRenderingContext2D =
    new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private viewport: Viewport | null = null;
  private viewState: EditorViewState | null = null;
  private panLast: Point | null = null;
  private portraitView: EditorViewBookmark | null = null;
  private transitionView: EditorViewBookmark | null = null;
  private laidOutLandscape: boolean = false;
  @State viewMenuVisible: boolean = false;
  @State panMode: boolean = false;
  @State viewZoom: number = 1;
  @State viewAvailable: boolean = false;
  private canvasWidthVp: number = 0;
  private canvasHeightVp: number = 0;
  private activeTouchId: number = -1;
  private touchStartedDrag: boolean = false;
  private dragMoved: boolean = false;
  private canvasReady: boolean = false;
  private stopObservingImages: () => void = () => {};
  private changeNotifier: EditorChangeNotifier = new EditorChangeNotifier();

  private catalogItems: CatalogItem[] = listCatalogItems();

  @State editorReady: boolean = false;
  @State importError: string = '';
  @State planNameTitle: string = '';
  @State objectCount: number = 0;
  @State hasSelection: boolean = false;
  @State selectedId: string = '';
  @State selectedName: string = '';
  @State selectedFootprintText: string = '';
  @State selectedRotationDeg: number = 0;
  @State selectedIssueSeverity: string = '';
  @State dragging: boolean = false;
  @State canUndo: boolean = false;
  @State canRedo: boolean = false;
  @State pickerVisible: boolean = false;
  @State pickerMessage: string = '';
  @State templateSummary: string = '';
  @State committedSummary: string = '点按画布中的物件进行选择或拖动';
  @State previewSummary: string = '预览：无';
  @State layoutIssues: LayoutIssue[] = [];
  @State statusText: string = '点按物件可选择或拖动；拖动结束才提交位置';
  @State layoutDetailsExpanded: boolean = false;
  @State selectionDetailsExpanded: boolean = false;

  aboutToAppear(): void {
    this.backHandler.attach(() => this.handleWorkspaceBack());
    // The formal plan replaces the M1 demo seed entirely. A rejected import
    // leaves the editor disabled with an explicit error and never shows demo
    // content as if it were the user's plan.
    const imported = this.controller.importPlan(this.plan);
    if (imported.code !== 'OK' || imported.data === undefined) {
      this.importError = imported.message.length > 0 ? imported.message : '展位方案数据无效。';
      this.editorReady = false;
      return;
    }
    // Baseline is set before the first refresh so importing alone never looks
    // like a formal edit to the parent.
    this.changeNotifier.reset(this.controller.getChangeRevision());
    this.planNameTitle = imported.data.name;
    this.editorReady = true;
    this.stopObservingImages = observeObjectImages(this.getUIContext(), () => this.drawCanvas());
    this.refreshUi();
  }

  aboutToDisappear(): void {
    this.backHandler.detach();
    this.stopObservingImages();
  }

  build() {
    Column() {
      // Header: navigation, real plan/template identity, object count and the
      // externally owned save/closing state. Back and save stay in this fixed
      // header, so they remain reachable without scrolling the editor body.
      Row({ space: 8 }) {
        Button(this.landscape ? '‹ 退出横屏' : '‹ 返回')
          .id(this.landscape ? 'exit-landscape' : 'back-library')
          .type(ButtonType.Normal)
          .backgroundColor(Studio.tint)
          .fontColor(COLOR_TEXT)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .height(Studio.control)
          .borderRadius(12)
          .width(this.landscape ? 86 : 56)
          .padding(0)
          .enabled(canBackAction(this.closing) && !this.orientationPending &&
            (!this.landscape || !this.directionSaveBusy()))
          .accessibilityText(this.landscape ? '退出横屏并继续编辑' : '返回展位方案库')
          .onClick(() => {
            this.handleBackClick();
          })

        Image($r('app.media.startIcon'))
          .width(26)
          .height(26)
          .draggable(false)
          .accessibilityLevel('no')

        Column({ space: 3 }) {
          Text(this.planNameTitle.length > 0 ? this.planNameTitle : '展位方案')
            .id('editor-plan-name')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(COLOR_TEXT)
            .width('100%')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .accessibilityText('当前展位方案：' + this.planNameTitle)
          Text(this.saveLabelNow())
            .id('save-status')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.saveStateColor())
            .backgroundColor(this.saveStateBackground())
            .borderRadius(6)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .maxLines(1)
            .accessibilityText('保存状态：' + this.saveLabelNow())
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.landscape) {
          this.landscapeToolbar()
        } else if (this.editorReady) {
          WorkspaceTool({
            label: '横屏', elementId: 'enter-landscape', buttonWidth: 58,
            description: '进入横屏工作台',
            available: !this.isLocked() && !this.directionSaveBusy(),
            action: () => this.requestDirection(true)
          })
        }

        WorkspaceTool({
          label: '成果', elementId: 'pd-editor-results', buttonWidth: 48,
          description: '查看当前布局的设计成果',
          available: this.editorReady && !this.isLocked(),
          action: this.onResults
        })

        Button(this.saveButtonLabelNow())
          .id('save-plan')
          .type(ButtonType.Normal)
          .backgroundColor(COLOR_PRIMARY)
          .fontColor(Studio.surface)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .height(Studio.control)
          .borderRadius(12)
          .width(68)
          .enabled(this.canPressSave())
          .opacity(this.canPressSave() ? 1 : 0.45)
          .accessibilityText('保存当前展位方案')
          .onClick(() => {
            this.handleSaveClick();
          })
      }
      .width('100%')
      .padding(this.landscape ? { left: 10, right: 10, top: 4, bottom: 4 } :
        { left: 12, right: 12, top: 6, bottom: 6 })
      .backgroundColor(Studio.surface)
      .alignItems(VerticalAlign.Center)
      .border({ width: { bottom: 1 }, color: Studio.line })

      if (this.orientationPending || this.directionMessage.length > 0) {
        Text(this.orientationPending ? '正在切换窗口方向…' : this.directionMessage)
          .id('orientation-status')
          .fontSize(11)
          .fontColor(this.orientationPending ? COLOR_PRIMARY : COLOR_WARNING)
          .width('100%')
          .padding({ left: 16, right: 16, top: 3, bottom: 3 })
      }

      if (this.closing && this.saveState !== 'SaveError') {
        Row({ space: 6 }) {
          Text('●')
            .fontSize(9)
            .fontColor(COLOR_PRIMARY)
          Text('正在保存并返回，请稍候…')
            .fontSize(11)
            .fontColor(COLOR_PRIMARY)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .id('closing-state')
        .width('100%')
        .padding({ left: 18, right: 18, top: 4, bottom: 4 })
        .backgroundColor(Studio.tint)
        .accessibilityText('正在保存并返回，请稍候')
      }


      if (this.importError.length > 0) {
        Column({ space: 8 }) {
          Text('无法打开展位方案')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(COLOR_DANGER)
          Text(this.importError)
            .id('editor-import-error')
            .fontSize(13)
            .fontColor(COLOR_TEXT)
            .textAlign(TextAlign.Center)
          Text('请返回方案库并重新打开该方案。')
            .fontSize(12)
            .fontColor(Studio.muted)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .layoutWeight(1)
        .padding(24)
        .justifyContent(FlexAlign.Center)
      } else {
        if (!this.landscape) {
          this.portraitTools()
        }

        Row() {
          Column() {
            this.editorCanvas()
            if (this.landscape) {
              this.editorFeedback()
            }
          }
          .height('100%')
          .layoutWeight(1)
          if (this.landscape) {
            this.landscapePanel()
          }
        }
        .width('100%')
        .layoutWeight(1)
        .constraintSize({ minHeight: 200 })
        .padding(this.landscape ? { left: 8, right: 8, top: 4, bottom: 4 } : {})

        if (!this.landscape) {
          this.portraitDetails()
        }
      }

      if (!this.landscape) {
        this.editorFeedback()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COLOR_PAGE)
    .bindSheet($$this.pickerVisible, this.pickerSheetBuilder(), {
      height: this.landscape ? SheetSize.LARGE : 560,
      showClose: true,
      dragBar: true,
      backgroundColor: COLOR_PAGE,
      onDisappear: () => { this.pickerVisible = false; }
    })
  }

  @Builder
  private portraitTools() {
    Row({ space: 8 }) {
      Column({ space: 2 }) {
        Text(this.templateSummary)
          .id('object-catalog')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(Studio.text)
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .accessibilityText('当前模板：' + this.templateSummary)
        Row({ space: 4 }) {
          Text(formatObjectCount(this.objectCount))
            .id('object-count')
            .fontSize(11)
            .fontColor(Studio.primary)
            .accessibilityText('当前物件数量：' + this.objectCount.toString() + ' 件')
          Text('· ' + this.catalogSummaryText())
            .id('catalog-summary')
            .fontSize(11)
            .fontColor(Studio.muted)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Button((this.panMode ? '平移 ' : '视图 ') + Math.round(this.viewZoom * 100).toString() + '%',
        { type: ButtonType.Normal })
        .id('view-tools')
        .width(84)
        .height(Studio.control)
        .padding(0)
        .fontSize(12)
        .borderRadius(Studio.corner)
        .backgroundColor(this.panMode ? Studio.primary : Studio.tint)
        .fontColor(this.panMode ? Studio.surface : Studio.brandInk)
        .enabled(this.canChangeView())
        .accessibilityText((this.panMode ? '平移模式' : '编辑模式') + '，打开视图工具')
        .onClick(() => { this.viewMenuVisible = true; })
        .bindMenu(this.viewMenuVisible, this.viewMenuBuilder(), {
          onDisappear: () => { this.viewMenuVisible = false; }
        })

      WorkspaceTool({
        label: '＋ 添加物件', elementId: 'add-object', buttonWidth: 94, active: true,
        available: this.canOpenPickerNow(), description: '打开物件库，点选一个物件添加到展位',
        action: () => this.handlePickerToggle()
      })
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 4, bottom: 4 })
  }

  @Builder
  private editorCanvas() {
    Canvas(this.context)
      .id('editor-canvas')
      .width('100%')
      .layoutWeight(1)
      .backgroundColor(COLOR_CANVAS)
      .borderRadius(12)
      .enabled(!this.isLocked())
      .accessibilityText('展位编辑画布：' + this.templateSummary +
        (this.panMode ? '；平移模式：单指移动视野' : '；编辑模式：点按物件可选择或拖动') +
        '；入口与预留区提醒为教学提示')
      .onReady(() => {
        this.handleReady();
      })
      .onAreaChange((_oldValue: Area, newValue: Area) => {
        this.handleAreaChange(newValue);
      })
      .onTouch((event: TouchEvent) => {
        this.handleTouch(event);
      })
  }

  @Builder
  private portraitDetails() {
    Column({ space: 4 }) {
      Column({ space: 4 }) {
        Row({ space: 4 }) {
          Column({ space: 2 }) {
            Text(this.hasSelection ? this.selectedName : '未选中物件')
              .id('selection-title')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(Studio.brandInk)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .accessibilityText(this.hasSelection ? '所选物件：' + this.selectedName : '未选中物件')
            if (this.hasSelection) {
              Row({ space: 4 }) {
                Text(formatRotationText(this.selectedRotationDeg))
                  .id('selected-rotation')
                  .fontSize(11)
                  .fontColor(Studio.muted)
                  .maxLines(1)
                if (this.selectedIssueSeverity.length > 0) {
                  Text(this.selectedIssueSeverity === 'error' ? '布局错误' : '布局提醒')
                    .id('selected-issue')
                    .fontSize(10)
                    .fontColor(this.selectedIssueSeverity === 'error' ? Studio.danger : Studio.warning)
                    .maxLines(1)
                }
              }
            } else {
              Text('点按选中，拖动调整位置')
                .fontSize(11)
                .fontColor(Studio.muted)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          if (this.hasSelection) {
            WorkspaceTool({
              label: '旋转', elementId: 'rotate-object', available: this.canRotateNow(),
              description: '将选中的物件顺时针旋转九十度', action: () => this.handleRotateClick()
            })
            WorkspaceTool({
              label: '聚焦', elementId: 'focus-object', available: this.canChangeView(),
              description: '放大并聚焦所选物件', action: () => this.changeView('focus')
            })
            WorkspaceTool({
              label: '回中', elementId: 'center-object', available: this.canCenterNow(),
              description: '将选中的物件移动到展位中心', action: () => this.handleCenterClick()
            })
            WorkspaceTool({
              label: '删除', elementId: 'delete-object', available: this.canDeleteNow(),
              description: '删除选中的物件', danger: true, action: () => this.handleDeleteClick()
            })
          }
          WorkspaceTool({
            label: this.selectionDetailsExpanded ? '收起' : this.hasSelection ? '详情' : '说明',
            elementId: 'selection-details-toggle', available: !this.dragging,
            description: this.selectionDetailsExpanded ? '收起选中详情' : '展开选中详情',
            active: this.selectionDetailsExpanded, action: () => {
              this.selectionDetailsExpanded = !this.selectionDetailsExpanded;
              this.layoutDetailsExpanded = false;
            }
          })
        }
        .id('editor-context-slot')
        .width('100%')
        .constraintSize({ minHeight: Studio.control })

        if (this.selectionDetailsExpanded) {
          Scroll() {
            Column({ space: 4 }) {
              if (this.hasSelection) {
                Text(this.committedSummary).id('selected-summary').fontSize(12).fontColor(Studio.text)
                Text(this.selectedFootprintText).id('selected-footprint').fontSize(12).fontColor(Studio.muted)
              } else {
                Text('选中物件后可查看中心坐标、占位及旋转角度。')
                  .fontSize(12)
                  .fontColor(Studio.muted)
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .height(68)
          .align(Alignment.TopStart)
          .scrollBar(BarState.Auto)
        }
      }
      .width('100%')
      .padding({ left: 8, right: 4, top: 3, bottom: 3 })
      .backgroundColor(Studio.surface)
      .borderRadius(Studio.corner)
      .border({ width: 1, color: Studio.line })

      Row({ space: 6 }) {
        WorkspaceTool({
          label: '↶ 撤销', elementId: 'undo', buttonWidth: 62, available: this.canUndoNow(),
          description: '撤销上一步有效编辑', action: () => this.handleUndoClick()
        })
        WorkspaceTool({
          label: '↷ 重做', elementId: 'redo', buttonWidth: 62, available: this.canRedoNow(),
          description: '重做已撤销的编辑', action: () => this.handleRedoClick()
        })
        this.layoutStatus(false)
      }
      .id('editor-history-toolbar')
      .width('100%')

      if (this.layoutDetailsExpanded) {
        Scroll() { this.issueList() }
          .width('100%')
          .height(128)
          .align(Alignment.TopStart)
          .scrollBar(BarState.Auto)
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 4 })
  }

  @Builder
  private layoutStatus(inLandscape: boolean) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: 2 }) {
        Text(formatLayoutIssueSummary(this.layoutIssues.length) +
          (this.layoutDetailsExpanded ? ' · 收起' : ' · 展开'))
          .id(inLandscape ? 'landscape-layout-issues-title' : 'layout-issues-title')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.layoutColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text('错误 ' + this.layoutIssues.filter((issue: LayoutIssue): boolean => issue.severity === 'error').length +
          ' / 提醒 ' + this.layoutIssues.filter((issue: LayoutIssue): boolean => issue.severity === 'warning').length)
          .fontSize(10)
          .fontColor(Studio.muted)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .id(inLandscape ? 'landscape-layout-details-toggle' : 'layout-details-toggle')
    .height(Studio.control)
    .width(inLandscape ? '100%' : undefined)
    .layoutWeight(inLandscape ? 0 : 1)
    .padding({ left: 10, right: 8 })
    .backgroundColor(this.layoutFill())
    .borderRadius(Studio.corner)
    .enabled(!this.dragging && !this.orientationPending)
    .accessibilityText(this.layoutDetailsExpanded ? '收起布局检查' : '展开布局检查')
    .onClick(() => {
      if (!this.dragging && !this.orientationPending) {
        this.layoutDetailsExpanded = !this.layoutDetailsExpanded;
        this.selectionDetailsExpanded = false;
      }
    })
  }

  private layoutColor(): string {
    if (this.layoutIssues.some((issue: LayoutIssue): boolean => issue.severity === 'error')) {
      return Studio.danger;
    }
    return this.layoutIssues.length === 0 ? Studio.brandInk : Studio.warning;
  }

  private layoutFill(): string {
    if (this.layoutIssues.some((issue: LayoutIssue): boolean => issue.severity === 'error')) {
      return Studio.dangerTint;
    }
    return this.layoutIssues.length === 0 ? Studio.tint : Studio.warningTint;
  }

  @Builder
  private issueList() {
    Column({ space: 6 }) {
      Text('教学提示：入口/预留区提醒仅用于布局练习，不构成消防或安全合规结论。')
        .id('issue-teaching-note')
        .fontSize(11)
        .fontColor(Studio.muted)
        .width('100%')
        .accessibilityText('教学提示：入口和预留区提醒仅用于布局练习，不构成消防或安全合规结论')
      Text('点按提醒定位物件；滚动查看全部')
        .fontSize(11)
        .fontColor(Studio.muted)
        .width('100%')
      if (this.layoutIssues.length > 0) {
        ForEach(this.layoutIssues, (issue: LayoutIssue, index: number) => {
          Row({ space: 6 }) {
            Text(formatIssueSeverityLabel(issue.severity))
              .fontSize(9)
              .fontWeight(FontWeight.Medium)
              .fontColor(issue.severity === 'error' ? COLOR_DANGER : COLOR_WARNING)
              .backgroundColor(issue.severity === 'error' ? Studio.dangerTint : Studio.warningTint)
              .borderRadius(4)
              .padding({ left: 4, right: 4, top: 1, bottom: 1 })
              .width(32)
              .textAlign(TextAlign.Center)
              .maxLines(1)
            Column({ space: 2 }) {
              Text(formatIssueTypeLabel(issue.code) + ' · ' +
                formatIssueIdsLabel(issue.objectIds))
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(COLOR_TEXT)
                .width('100%')
              Text(issue.message)
                .fontSize(11)
                .fontColor(Studio.muted)
                .width('100%')
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .id(this.issueElementId(issue, index))
          .width('100%')
          .constraintSize({ minHeight: 44 })
          .padding({ left: 8, right: 8, top: 6, bottom: 6 })
          .backgroundColor(issue.severity === 'error' ? Studio.dangerTint : '#FFF7ED')
          .borderRadius(6)
          .onClick(() => {
            this.handleIssueClick(issue);
          })
          .accessibilityText(formatIssueSeverityLabel(issue.severity) + '：' +
            formatIssueTypeLabel(issue.code) + '。' + issue.message +
            ' 相关物件：' + formatIssueIdsLabel(issue.objectIds))
        }, (issue: LayoutIssue, index: number) => this.issueElementId(issue, index))
      } else {
        Text('没有布局提醒')
          .fontSize(11)
          .fontColor(Studio.muted)
          .width('100%')
          .padding({ top: 4, bottom: 4 })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 6, bottom: 4 })
  }

  @Builder
  private landscapeToolbar() {
    Scroll() {
      Row({ space: 4 }) {
        WorkspaceTool({ label: '↶ 撤销', description: '撤销上一步有效编辑', elementId: 'undo', buttonWidth: 58, available: this.canUndoNow(),
            action: () => this.handleUndoClick() })
        WorkspaceTool({ label: '↷ 重做', description: '重做已撤销的编辑', elementId: 'redo', buttonWidth: 58, available: this.canRedoNow(),
            action: () => this.handleRedoClick() })
        WorkspaceTool({ label: '适配', elementId: 'landscape-fit', available: this.canChangeView(),
            action: () => this.changeView('fit') })
        WorkspaceTool({
          label: '−', description: '缩小视图', elementId: 'landscape-zoom-out',
          available: this.canChangeView() && this.viewZoom !== VIEW_ZOOM_MIN,
          action: () => this.changeView('out')
        })
        Text(Math.round(this.viewZoom * 100).toString() + '%')
          .id('landscape-zoom')
          .width(40)
          .fontSize(12)
          .fontColor(COLOR_TEXT)
          .textAlign(TextAlign.Center)
        WorkspaceTool({
          label: '＋', description: '放大视图', elementId: 'landscape-zoom-in',
          available: this.canChangeView() && this.viewZoom !== VIEW_ZOOM_MAX,
          action: () => this.changeView('in')
        })
        WorkspaceTool({
          label: '平移', elementId: 'landscape-pan', available: this.canChangeView(),
          active: this.panMode, action: () => this.changeView('mode')
        })
      }
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width(Math.min(368, Math.max(232, this.windowWidth - 272)))
  }

  @Builder
  private landscapePanel() {
    Scroll() {
      Column({ space: 6 }) {
        WorkspaceTool({
          label: '＋ 添加物件', elementId: 'landscape-add-object', available: this.canOpenPickerNow(),
          action: () => this.handlePickerToggle(), active: true, buttonWidth: '100%',
          description: '打开物件库，点选一个物件添加到展位'
        })
        Column({ space: 2 }) {
          Text(formatObjectCount(this.objectCount))
            .id('landscape-object-count')
            .fontSize(11)
            .fontColor(Studio.muted)
          Text(this.hasSelection ? this.selectedName : '未选中物件')
            .id('landscape-selection-title')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(Studio.brandInk)
            .width('100%')
            .accessibilityText(this.hasSelection ? '所选物件：' + this.selectedName : '未选中物件')
          if (this.hasSelection) {
            Text(this.selectedFootprintText)
              .id('landscape-selected-footprint')
              .fontSize(12)
              .fontColor(Studio.muted)
            Text(this.committedSummary)
              .id('landscape-selected-summary')
              .fontSize(12)
              .fontColor(Studio.text)
            Text(formatRotationText(this.selectedRotationDeg))
              .id('landscape-selected-rotation')
              .fontSize(12)
              .fontColor(Studio.primary)
          } else {
            Text('点按画布上的物件查看详情').fontSize(12).fontColor(Studio.muted)
          }
        }
        .width('100%')
        .padding(6)
        .alignItems(HorizontalAlign.Start)
        .backgroundColor(Studio.paper)
        .borderRadius(12)
        if (this.hasSelection) {
          Row({ space: 6 }) {
            WorkspaceTool({ label: '旋转', elementId: 'landscape-rotate-object', buttonWidth: '47%',
              available: this.canRotateNow(), action: () => this.handleRotateClick() })
            WorkspaceTool({ label: '聚焦', elementId: 'landscape-focus', buttonWidth: '47%',
              available: this.canChangeView(), action: () => this.changeView('focus') })
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceBetween)
          Row({ space: 6 }) {
            WorkspaceTool({ label: '回中', elementId: 'landscape-center-object', buttonWidth: '47%',
              available: this.canCenterNow(), action: () => this.handleCenterClick() })
            WorkspaceTool({ label: '删除', elementId: 'landscape-delete-object', buttonWidth: '47%',
              available: this.canDeleteNow(), danger: true, action: () => this.handleDeleteClick() })
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceBetween)
        }
        this.layoutStatus(true)
        if (this.layoutDetailsExpanded) {
          this.issueList()
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(6)
    }
    .id('landscape-panel')
    .width(Math.max(150, Math.min(190, Math.round(this.windowWidth * 0.22))))
    .height('100%')
    .margin({ left: 8 })
    .align(Alignment.TopStart)
    .backgroundColor(Studio.surface)
    .borderRadius(Studio.corner)
    .border({ width: 1, color: Studio.line })
    .scrollBar(BarState.Auto)
  }

  @Builder
  private editorFeedback() {
    Scroll() {
      this.editorFeedbackContent()
    }
    .width('100%')
    // Feedback can change during a drag. Keep the Canvas area stable.
    .height(this.landscape ? 32 : 40)
    .align(Alignment.TopStart)
    .id('editor-feedback')
    .scrollBar(BarState.Auto)
  }

  @Builder
  private editorFeedbackContent() {
    Column({ space: 2 }) {
      if (this.dragging) {
        Text(this.previewSummary)
          .id('preview-summary')
          .fontSize(11)
          .fontColor(Studio.muted)
          .width('100%')
          .accessibilityText('拖动预览：' + this.previewSummary)
      }
      if (this.message.length > 0) {
        Text(this.message)
          .id('editor-message')
          .accessibilityText('编辑状态：' + this.message)
          .fontSize(12)
          .fontColor(this.saveState === 'SaveError' ? Studio.danger : Studio.warning)
          .backgroundColor(this.saveState === 'SaveError' ? Studio.dangerTint : Studio.warningTint)
          .borderRadius(8)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .width('100%')
      }
      Text(this.editorFeedbackText())
        .id('editor-state')
        .fontSize(11)
        .fontColor(COLOR_TEXT)
        .width('100%')
        .accessibilityText('操作状态：' + this.editorFeedbackText())
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 4, bottom: 4 })
  }

  private editorFeedbackText(): string {
    if (this.statusText.startsWith('平移模式：') || this.statusText.startsWith('编辑模式：')) {
      return this.panMode ? '平移模式：单指移动视野，不编辑物件' : '编辑模式：点按选择，拖动移动物件';
    }
    return this.statusText;
  }

  /**
   * Bounded picker sheet. The picker receives the real catalog snapshot and is
   * disabled while locked or dragging. A failed add stays in the sheet with its
   * truthful reason; the card highlight alone is never treated as success.
   */
  @Builder
  pickerSheetBuilder() {
    Column({ space: 8 }) {
      if (this.pickerMessage.length > 0) {
        Text(this.pickerMessage)
          .id('picker-add-message')
          .fontSize(12)
          .fontColor(COLOR_DANGER)
          .backgroundColor(Studio.dangerTint)
          .width('100%')
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .borderRadius(8)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .accessibilityText('添加结果：' + this.pickerMessage)
      }
      ObjectCatalogPicker({
        items: this.catalogItems,
        disabled: this.pickerDisabledNow(),
        onSelect: (catalogId: string) => {
          this.handleCatalogSelection(catalogId);
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COLOR_PAGE)
  }

  // ------------------------------------------------------------------
  // Save/back presentation
  // ------------------------------------------------------------------

  private isLocked(): boolean {
    return !this.editorReady || this.closing || this.orientationPending;
  }

  private canPressSave(): boolean {
    return canSaveAction(this.isLocked(), this.saveBusy, this.saveState);
  }

  private canUndoNow(): boolean {
    return canUndoAction(this.canUndo, this.dragging, this.isLocked());
  }

  private canRedoNow(): boolean {
    return canRedoAction(this.canRedo, this.dragging, this.isLocked());
  }

  private canDeleteNow(): boolean {
    return canDeleteAction(this.hasSelection, this.dragging, this.isLocked());
  }

  private canRotateNow(): boolean {
    return canRotateAction(this.hasSelection, this.dragging, this.isLocked());
  }

  private canCenterNow(): boolean {
    return canCenterAction(this.hasSelection, this.dragging, this.isLocked());
  }

  private saveLabelNow(): string {
    return formatSaveStateLabel(this.saveState, this.saveBusy, this.closing);
  }

  private saveButtonLabelNow(): string {
    return formatSaveButtonLabel(this.saveState, this.saveBusy, this.closing);
  }

  private saveStateColor(): string {
    if (this.saveState === 'SaveError') {
      return COLOR_DANGER;
    }
    if (this.saveState === 'Dirty' && !this.closing) {
      return COLOR_WARNING;
    }
    return COLOR_PRIMARY;
  }

  private saveStateBackground(): string {
    if (this.saveState === 'SaveError') {
      return Studio.dangerTint;
    }
    if (this.saveState === 'Dirty' && !this.closing) {
      return Studio.warningTint;
    }
    return Studio.tint;
  }

  private handleSaveClick(): void {
    if (!this.canPressSave()) {
      return;
    }
    this.onSave();
  }

  private handleBackClick(): void {
    if (this.landscape) {
      this.requestDirection(false);
    } else if (!this.closing && !this.handleWorkspaceBack()) {
      this.onBack();
    }
  }

  private directionSaveBusy(): boolean {
    return this.saveBusy || this.saveState === 'Saving';
  }

  private handleWorkspaceBack(): boolean {
    const action = editorBackAction(this.pickerVisible || this.viewMenuVisible ||
      this.layoutDetailsExpanded || this.selectionDetailsExpanded,
      this.activeTouchId !== -1 || this.controller.isDragging(),
      this.orientationPending, this.landscape, this.directionSaveBusy());
    if (action === EditorBackAction.DISMISS) {
      this.dismissWorkspaceOverlay();
    } else if (action === EditorBackAction.CANCEL_GESTURE) {
      this.cancelWorkspaceGesture();
    } else if (action === EditorBackAction.EXIT_LANDSCAPE) {
      this.requestDirection(false);
    }
    return action !== EditorBackAction.LEAVE_EDITOR;
  }

  private dismissWorkspaceOverlay(): void {
    if (this.pickerVisible) {
      this.pickerVisible = false;
    } else if (this.viewMenuVisible) {
      this.viewMenuVisible = false;
    } else {
      this.layoutDetailsExpanded = false;
      this.selectionDetailsExpanded = false;
    }
  }

  private cancelWorkspaceGesture(): void {
    if (this.controller.isDragging()) {
      this.controller.cancelDrag();
      this.statusText = '拖动已取消，位置未改变';
    }
    this.activeTouchId = -1;
    this.touchStartedDrag = false;
    this.dragMoved = false;
    this.panLast = null;
    this.refreshUi();
    this.drawCanvas();
  }

  private requestDirection(landscape: boolean): void {
    if (this.isLocked() || this.directionSaveBusy() || this.pickerVisible) { return; }
    if (landscape) {
      this.portraitView = bookmarkEditorView(this.viewState, this.panMode);
    }
    this.dismissWorkspaceOverlay();
    if (this.controller.isDragging() || this.activeTouchId !== -1) {
      this.cancelWorkspaceGesture();
    }
    if (!this.onOrientationRequest(landscape) && landscape) {
      this.portraitView = null;
    }
  }

  private onLandscapeChanged(): void {
    if (this.landscape === this.laidOutLandscape) { return; }
    this.laidOutLandscape = this.landscape;
    if (this.landscape) {
      const selected = this.controller.getSelectedObject();
      const focus: Point | null = selected === null ? this.portraitView?.focus ?? null :
        { x: selected.centerX, y: selected.centerY };
      this.transitionView = { zoom: 1, focus: focus, pan: false };
      this.panMode = false;
      this.refreshViewport();
    } else {
      this.restorePortraitView();
    }
  }

  private onDirectionPendingChanged(): void {
    if (!this.orientationPending && !this.landscape && !this.laidOutLandscape) {
      this.restorePortraitView();
    }
  }

  private restorePortraitView(): void {
    if (this.portraitView === null) { return; }
    this.transitionView = this.portraitView;
    this.panMode = this.portraitView.pan;
    this.portraitView = null;
    this.refreshViewport();
  }

  // ------------------------------------------------------------------
  // Object library (B picker -> existing legal-centre/add path)
  // ------------------------------------------------------------------

  private catalogSummaryText(): string {
    return this.catalogItems.length.toString() + ' 类可选';
  }

  private pickerDisabledNow(): boolean {
    return isPickerDisabled(this.isLocked(), this.dragging);
  }

  private canOpenPickerNow(): boolean {
    return !this.pickerDisabledNow();
  }

  private handlePickerToggle(): void {
    if (this.pickerVisible) {
      this.pickerVisible = false;
      return;
    }
    if (!this.canOpenPickerNow()) {
      this.statusText = this.dragging ? '拖动中不能添加物件' : '当前不可添加物件';
      return;
    }
    this.pickerMessage = '';
    this.pickerVisible = true;
  }

  /**
   * One enabled picker selection performs exactly one add attempt through the
   * shared adapter. Success closes the sheet and reports the committed result;
   * failure keeps it open with the truthful reason. The picker's local highlight
   * is never interpreted as a successful add.
   */
  private handleCatalogSelection(catalogId: string): void {
    if (this.pickerDisabledNow()) {
      this.pickerMessage = '添加失败：当前不可添加物件，请先结束拖动或等待操作完成';
      return;
    }
    const attempt: CatalogAddAttempt =
      addCatalogObject(this.controller, catalogId, false);
    if (attempt.code === 'OK' && attempt.addedObject !== null &&
      attempt.catalogItem !== null) {
      this.statusText = '已添加' + attempt.catalogItem.name + '，中心 (' +
        formatCm(attempt.addedObject.centerX) + ', ' +
        formatCm(attempt.addedObject.centerY) + ') cm';
      this.pickerMessage = '';
      this.pickerVisible = false;
    } else {
      this.statusText = attempt.message;
      this.pickerMessage = attempt.message;
    }
    this.refreshUi();
    this.drawCanvas();
  }

  // ------------------------------------------------------------------
  // State and viewport
  // ------------------------------------------------------------------

  private handleReady(): void {
    if (!this.editorReady) {
      return;
    }
    this.canvasReady = true;
    this.refreshViewport();
    this.drawCanvas();
  }

  private handleAreaChange(newValue: Area): void {
    if (!this.editorReady) {
      return;
    }
    const width: number = lengthToVp(newValue.width);
    const height: number = lengthToVp(newValue.height);
    if (width === this.canvasWidthVp && height === this.canvasHeightVp) {
      return;
    }
    this.panLast = null;
    this.canvasWidthVp = width;
    this.canvasHeightVp = height;
    if (this.controller.isDragging()) {
      this.controller.cancelDrag();
      this.statusText = '画布尺寸变化，已取消拖动，位置未改变';
    }
    this.activeTouchId = -1;
    this.touchStartedDrag = false;
    this.dragMoved = false;
    this.refreshViewport();
    if (!this.orientationPending && width > 0 && height > 0) {
      this.transitionView = null;
    }
    this.refreshUi();
    this.drawCanvas();
  }

  private refreshViewport(): void {
    const template: BoothTemplate = this.controller.getTemplate();
    const next = createEditorView(this.canvasWidthVp, this.canvasHeightVp,
      template.widthCm, template.heightCm, DEFAULT_VIEWPORT_PADDING_VP,
      this.transitionView?.zoom ?? this.viewState?.zoom ?? 1,
      this.transitionView !== null ? this.transitionView.focus : this.viewState?.worldFocus ?? null);
    this.applyView(next);
  }

  private applyView(next: EditorViewState | null): void {
    // Keep the last valid world focus through a transient zero-size layout.
    this.viewport = next === null ? null : next.viewport;
    this.viewAvailable = next !== null;
    if (next !== null) {
      this.viewState = next;
      this.viewZoom = next.zoom;
    }
    this.drawCanvas();
  }

  private canChangeView(): boolean {
    return this.viewAvailable && !this.isLocked() && !this.saveBusy &&
      this.saveState !== 'Saving' && !this.pickerVisible &&
      !this.dragging && !this.controller.isDragging() && this.activeTouchId === -1;
  }

  @Builder
  private viewMenuBuilder() {
    Menu() {
      MenuItem({ content: '放大 +25%' })
        .height(44)
        .enabled(this.viewZoom < VIEW_ZOOM_MAX)
        .onClick(() => { this.chooseView('in'); })
      MenuItem({ content: '缩小 −25%' })
        .height(44)
        .enabled(this.viewZoom > VIEW_ZOOM_MIN)
        .onClick(() => { this.chooseView('out'); })
      MenuItem({ content: '适配全图' })
        .height(44)
        .onClick(() => { this.chooseView('fit'); })
      MenuItem({ content: '聚焦选中物件（160%）' })
        .height(44)
        .enabled(this.hasSelection)
        .onClick(() => { this.chooseView('focus'); })
      MenuItem({ content: this.panMode ? '退出平移，恢复编辑' : '进入平移模式' })
        .height(44)
        .onClick(() => { this.chooseView('mode'); })
    }
  }

  private chooseView(action: string): void {
    this.viewMenuVisible = false;
    this.changeView(action);
  }

  private changeView(action: string): void {
    if (!this.canChangeView() || this.viewState === null) {
      return;
    }
    this.transitionView = null;
    if (action === 'mode') {
      this.panLast = null;
      this.panMode = !this.panMode;
      this.statusText = this.panMode ? '平移模式：单指移动视野，不编辑物件' :
        '编辑模式：点按选择，拖动物件；空白取消选择';
      return;
    }
    if (action === 'fit') {
      this.applyView(fitEditorView(this.viewState));
    } else if (action === 'focus') {
      const selected = this.controller.getSelectedObject();
      if (selected === null) { return; }
      const center: Point = { x: selected.centerX, y: selected.centerY };
      this.applyView(focusEditorView(this.viewState, center));
    } else {
      const anchor: Point = { x: this.canvasWidthVp / 2, y: this.canvasHeightVp / 2 };
      this.applyView(zoomEditorView(this.viewState,
        this.viewState.zoom + (action === 'in' ? VIEW_ZOOM_STEP : -VIEW_ZOOM_STEP), anchor));
    }
  }

  /** Presentation-only branch; never reaches hitTest/beginDrag/commit/notify. */
  private handlePanTouch(event: TouchEvent): void {
    if (event.type === TouchType.Cancel || this.isLocked() || this.saveBusy ||
      this.saveState === 'Saving' || this.pickerVisible || this.viewport === null) {
      this.activeTouchId = -1;
      this.panLast = null;
      return;
    }
    if (event.type === TouchType.Down) {
      if (this.activeTouchId !== -1 || event.changedTouches.length === 0) { return; }
      const touch: TouchObject = event.changedTouches[0];
      if (!Number.isFinite(touch.x) || !Number.isFinite(touch.y)) { return; }
      this.activeTouchId = touch.id;
      this.panLast = { x: touch.x, y: touch.y };
      return;
    }
    if (this.activeTouchId === -1) { return; }
    const touch: TouchObject | null = findTouch(event.changedTouches, this.activeTouchId);
    if (touch !== null && this.panLast !== null && this.viewState !== null &&
      Number.isFinite(touch.x) && Number.isFinite(touch.y)) {
      this.transitionView = null;
      this.applyView(panEditorView(this.viewState,
        touch.x - this.panLast.x, touch.y - this.panLast.y));
      this.panLast = { x: touch.x, y: touch.y };
    }
    if ((event.type === TouchType.Up && touch !== null) ||
      findTouch(event.touches, this.activeTouchId) === null) {
      this.activeTouchId = -1;
      this.panLast = null;
    }
  }

  private refreshUi(): void {
    if (!this.editorReady) {
      return;
    }
    const template: BoothTemplate = this.controller.getTemplate();
    this.templateSummary = template.name + ' ' + formatMeters(template.widthCm) +
      'm×' + formatMeters(template.heightCm) + 'm';
    // Recompute from committed state on every refresh; preview/selection never
    // feed the validator, so this panel cannot go stale.
    this.layoutIssues = this.controller.getLayoutIssues();

    const committed: PlacedObject[] = this.controller.getObjects();
    this.objectCount = committed.length;

    const selected: PlacedObject | null = this.controller.getSelectedObject();
    if (selected === null) {
      this.hasSelection = false;
      this.selectedId = '';
      this.selectedName = '';
      this.selectedFootprintText = '';
      this.selectedRotationDeg = 0;
      this.selectedIssueSeverity = '';
      this.committedSummary = '点按画布中的物件进行选择或拖动';
    } else {
      this.hasSelection = true;
      this.selectedId = selected.id;
      this.selectedName = this.catalogName(selected.catalogId);
      this.committedSummary = formatSelectedCenterText(selected.centerX, selected.centerY);
      const footprint = this.controller.getFootprint(selected);
      if (footprint.code === 'OK' && footprint.data !== undefined) {
        this.selectedFootprintText = formatFootprintText(footprint.data.width,
          footprint.data.height);
      } else {
        this.selectedFootprintText = '占位尺寸未知';
      }
      this.selectedRotationDeg = selected.rotation;
      // Presentation-only link from the selected object to its highest
      // severity issue. It is recomputed from committed state on every
      // refresh and never feeds validator, history or persistence.
      this.selectedIssueSeverity =
        findIssueSeverityForObject(this.layoutIssues, selected.id);
    }

    const preview: PlacedObject | null = this.controller.getPreviewObject();
    if (preview === null) {
      this.previewSummary = '预览：无';
    } else {
      this.previewSummary = '预览：中心 (' + formatCm(preview.centerX) + ', ' +
        formatCm(preview.centerY) + ') cm（未提交）';
    }
    this.dragging = this.controller.isDragging();
    this.canUndo = this.controller.canUndo();
    this.canRedo = this.controller.canRedo();
    this.notifyFormalChangeIfNeeded();
  }

  /**
   * Reports a formal snapshot only when the controller's independent session
   * revision advanced. updatedAt is persisted metadata only and may not change
   * at very large finite values. Selection, preview, viewport resize and
   * save-state rebuilds never advance the revision, so they never reach the
   * parent.
   */
  private notifyFormalChangeIfNeeded(): void {
    if (!this.editorReady) {
      return;
    }
    const exported = this.controller.exportPlan();
    if (exported.code !== 'OK' || exported.data === undefined) {
      return;
    }
    if (!this.changeNotifier.shouldNotify(this.controller.getChangeRevision())) {
      return;
    }
    this.onChanged(exported.data);
  }

  private catalogName(catalogId: string): string {
    const result = this.controller.getCatalogItem(catalogId);
    if (result.code === 'OK' && result.data !== undefined) {
      return result.data.name;
    }
    return catalogId;
  }

  /** Stable clickable id: issue-<code>-<objectIds>; empty ids get an index. */
  private issueElementId(issue: LayoutIssue, index: number): string {
    let elementId: string = 'issue-' + issue.code;
    for (let i = 0; i < issue.objectIds.length; i++) {
      elementId += '-' + issue.objectIds[i];
    }
    if (issue.objectIds.length === 0) {
      elementId += '-none-' + index;
    }
    return elementId;
  }

  /** Selects the first affected committed object; never shifts any object. */
  private handleIssueClick(issue: LayoutIssue): void {
    if (this.isLocked()) {
      return;
    }
    if (this.dragging) {
      this.statusText = '拖动中不能切换选中，请先松开手指';
      return;
    }
    if (issue.objectIds.length === 0) {
      this.statusText = '该提醒不对应具体物件，请检查展位或数据';
      this.refreshUi();
      this.drawCanvas();
      return;
    }
    const targetId: string = issue.objectIds[0];
    const selected = this.controller.selectObject(targetId);
    if (selected.code === 'OK') {
      this.statusText = '已选中 ' + targetId + '，请按提醒调整位置';
    } else {
      this.statusText = '该提醒对应的物件已不存在';
    }
    this.refreshUi();
    this.drawCanvas();
  }

  // ------------------------------------------------------------------
  // Toolbar actions
  // ------------------------------------------------------------------

  private handleDeleteClick(): void {
    if (this.isLocked()) {
      return;
    }
    if (this.dragging) {
      this.statusText = '拖动中不能删除物件';
      return;
    }
    if (this.selectedId === '') {
      this.statusText = '请先选择一个物件再删除';
      return;
    }
    const result = this.controller.removeObject(this.selectedId);
    if (result.code === 'OK') {
      this.statusText = '已删除所选物件；可撤销恢复';
    } else if (result.code === 'NOT_FOUND') {
      this.statusText = '删除失败：所选物件不存在';
    } else {
      this.statusText = '删除失败：' + result.message;
    }
    this.refreshUi();
    this.drawCanvas();
  }

  private handleUndoClick(): void {
    if (this.isLocked()) {
      return;
    }
    if (this.dragging) {
      this.statusText = '拖动中不能撤销';
      return;
    }
    const result = this.controller.undo();
    if (result.code === 'OK') {
      this.statusText = '已撤销上一步有效编辑';
    } else if (result.code === 'NO_HISTORY') {
      this.statusText = '没有可撤销的操作';
    } else {
      this.statusText = '撤销失败：' + result.message;
    }
    this.refreshUi();
    this.drawCanvas();
  }

  private handleRedoClick(): void {
    if (this.isLocked()) {
      return;
    }
    if (this.dragging) {
      this.statusText = '拖动中不能重做';
      return;
    }
    const result = this.controller.redo();
    if (result.code === 'OK') {
      this.statusText = '已重做上一步撤销的编辑';
    } else if (result.code === 'NO_HISTORY') {
      this.statusText = '没有可重做的操作';
    } else {
      this.statusText = '重做失败：' + result.message;
    }
    this.refreshUi();
    this.drawCanvas();
  }

  private handleRotateClick(): void {
    if (this.isLocked()) {
      return;
    }
    if (this.selectedId === '' || this.dragging) {
      this.statusText = '请选择一个未在拖动中的物件';
      return;
    }
    const result = this.controller.rotateObject(this.selectedId);
    if (result.code === 'OK') {
      this.statusText = '已顺时针旋转 90°';
    } else if (result.code === 'OUT_OF_BOUNDS') {
      this.statusText = '旋转被拒绝：旋转后会超出展位边界，已保持原方向';
    } else if (result.code === 'NOT_FOUND') {
      this.statusText = '旋转失败：所选物件不存在';
    } else {
      this.statusText = '旋转失败：输入无效';
    }
    this.refreshUi();
    this.drawCanvas();
  }

  private handleCenterClick(): void {
    if (this.isLocked()) {
      return;
    }
    if (this.selectedId === '' || this.dragging) {
      this.statusText = '请选择一个未在拖动中的物件';
      return;
    }
    const template: BoothTemplate = this.controller.getTemplate();
    const center: Point = { x: template.widthCm / 2, y: template.heightCm / 2 };
    const result = this.controller.moveObject(this.selectedId, center);
    if (result.code === 'OK') {
      this.statusText = '已回到展位中心';
    } else if (result.code === 'OUT_OF_BOUNDS') {
      this.statusText = '回到中心被拒绝：物件占位会超出展位';
    } else if (result.code === 'NOT_FOUND') {
      this.statusText = '回到中心失败：所选物件不存在';
    } else {
      this.statusText = '回到中心失败：输入无效';
    }
    this.refreshUi();
    this.drawCanvas();
  }

  // ------------------------------------------------------------------
  // Touch handling: one initiating finger controls the gesture
  // ------------------------------------------------------------------

  private handleTouch(event: TouchEvent): void {
    event.stopPropagation();
    if (this.panMode) {
      this.handlePanTouch(event);
      return;
    }
    if (this.isLocked()) {
      return;
    }
    if (this.viewport === null) {
      this.statusText = '画布不可用：视口尺寸无效';
      return;
    }
    if (event.type === TouchType.Down) {
      this.handleTouchDown(event);
    } else if (event.type === TouchType.Move) {
      this.handleTouchMove(event);
    } else if (event.type === TouchType.Up) {
      this.handleTouchUp(event);
    } else if (event.type === TouchType.Cancel) {
      this.handleTouchCancel(event);
    }
  }

  private handleTouchDown(event: TouchEvent): void {
    if (this.activeTouchId !== -1) {
      return;
    }
    if (event.changedTouches.length === 0) {
      return;
    }
    const touch: TouchObject = event.changedTouches[0];
    this.activeTouchId = touch.id;
    this.touchStartedDrag = false;
    this.dragMoved = false;

    const world: Point | null = this.toWorld(touch.x, touch.y);
    if (world === null) {
      this.activeTouchId = -1;
      this.statusText = '坐标转换失败，未开始拖动';
      this.refreshUi();
      this.drawCanvas();
      return;
    }

    const hit = this.controller.hitTest(world);
    if (hit.code !== 'OK') {
      this.activeTouchId = -1;
      this.statusText = '选择失败：' + hit.message;
      this.refreshUi();
      this.drawCanvas();
      return;
    }
    if (hit.data === null || hit.data === undefined) {
      this.controller.selectObject(null);
      this.statusText = '已取消选择';
      this.refreshUi();
      this.drawCanvas();
      return;
    }
    const hitId: string = hit.data;

    const begin = this.controller.beginDrag(hitId, world);
    if (begin.code === 'OK') {
      this.touchStartedDrag = true;
      this.statusText = '拖动中；松开后若完全在展位内才提交';
    } else {
      this.controller.selectObject(hitId);
      this.statusText = '拖动开始失败：' + begin.message;
    }
    this.refreshUi();
    this.drawCanvas();
  }

  private handleTouchMove(event: TouchEvent): void {
    if (this.activeTouchId === -1 || !this.touchStartedDrag) {
      return;
    }
    const touch: TouchObject | null = findTouch(event.changedTouches, this.activeTouchId);
    if (touch === null) {
      return;
    }
    const world: Point | null = this.toWorld(touch.x, touch.y);
    if (world === null) {
      this.controller.cancelDrag();
      this.activeTouchId = -1;
      this.touchStartedDrag = false;
      this.dragMoved = false;
      this.statusText = '坐标转换失败，已取消拖动，位置未改变';
      this.refreshUi();
      this.drawCanvas();
      return;
    }
    const update = this.controller.updateDrag(world);
    if (update.code !== 'OK') {
      this.statusText = '拖动更新失败：' + update.message;
    } else {
      this.dragMoved = true;
    }
    this.refreshUi();
    this.drawCanvas();
  }

  private handleTouchUp(event: TouchEvent): void {
    if (this.activeTouchId === -1) {
      return;
    }
    if (!this.touchStartedDrag) {
      this.activeTouchId = -1;
      this.dragMoved = false;
      this.refreshUi();
      this.drawCanvas();
      return;
    }

    let touch: TouchObject | null = findTouch(event.changedTouches, this.activeTouchId);
    if (touch === null) {
      if (event.changedTouches.length > 0) {
        // Another finger lifted; the initiating touch still owns the drag.
        return;
      }
      touch = findTouch(event.touches, this.activeTouchId);
    }
    if (touch === null) {
      this.controller.cancelDrag();
      this.activeTouchId = -1;
      this.touchStartedDrag = false;
      this.dragMoved = false;
      this.statusText = '未找到结束触点，已取消拖动，位置未改变';
      this.refreshUi();
      this.drawCanvas();
      return;
    }

    // Push the final UP point through updateDrag before committing, so the
    // last small move is not lost.
    const world: Point | null = this.toWorld(touch.x, touch.y);
    if (world === null) {
      this.controller.cancelDrag();
      this.activeTouchId = -1;
      this.touchStartedDrag = false;
      this.dragMoved = false;
      this.statusText = '坐标转换失败，已取消拖动，位置未改变';
      this.refreshUi();
      this.drawCanvas();
      return;
    }
    const update = this.controller.updateDrag(world);
    if (update.code !== 'OK') {
      this.controller.cancelDrag();
      this.activeTouchId = -1;
      this.touchStartedDrag = false;
      this.dragMoved = false;
      this.statusText = '最终触点无效，已取消拖动';
      this.refreshUi();
      this.drawCanvas();
      return;
    }

    const end = this.controller.endDrag();
    if (end.code === 'OK') {
      this.statusText = this.dragMoved ? '已提交移动' : '已选择物件';
    } else if (end.code === 'OUT_OF_BOUNDS') {
      this.statusText = '超出展位边界，已恢复上次位置';
    } else {
      this.statusText = '移动提交失败：' + end.message;
    }
    this.activeTouchId = -1;
    this.touchStartedDrag = false;
    this.dragMoved = false;
    this.refreshUi();
    this.drawCanvas();
  }

  private handleTouchCancel(event: TouchEvent): void {
    if (this.activeTouchId === -1) {
      return;
    }
    if (event.changedTouches.length > 0 &&
      findTouch(event.changedTouches, this.activeTouchId) === null) {
      // Cancel belongs to another finger; keep the initiating drag alive.
      return;
    }
    if (this.touchStartedDrag) {
      this.controller.cancelDrag();
      this.statusText = '拖动已取消，位置未改变';
    }
    this.activeTouchId = -1;
    this.touchStartedDrag = false;
    this.dragMoved = false;
    this.refreshUi();
    this.drawCanvas();
  }

  private toWorld(screenX: number, screenY: number): Point | null {
    if (this.viewport === null) {
      return null;
    }
    const point: Point = { x: screenX, y: screenY };
    const result = screenToWorld(point, this.viewport);
    if (result.code !== 'OK' || result.data === undefined) {
      return null;
    }
    return result.data;
  }

  // ------------------------------------------------------------------
  // Drawing
  // ------------------------------------------------------------------


  private drawCanvas(): void {
    if (!this.editorReady || !this.canvasReady ||
      this.canvasWidthVp <= 0 || this.canvasHeightVp <= 0) {
      return;
    }
    this.context.save();
    try {
      this.context.beginPath();
      this.context.setLineDash([]);
      this.context.globalAlpha = 1;
      this.context.shadowBlur = 0;
      this.context.shadowColor = 'transparent';
      this.context.clearRect(0, 0, this.canvasWidthVp, this.canvasHeightVp);
      this.context.fillStyle = CANVAS_BACKGROUND;
      this.context.fillRect(0, 0, this.canvasWidthVp, this.canvasHeightVp);
      if (this.viewport === null) {
        this.drawCenteredMessage('画布尺寸不足，无法绘制展位');
        return;
      }
      const template: BoothTemplate = this.controller.getTemplate();
      const booth = this.worldRectToScreen({ x: 0, y: 0, width: template.widthCm, height: template.heightCm });
      if (booth === null) {
        return;
      }
      this.context.fillStyle = BOOTH_FLOOR;
      this.context.fillRect(booth.x, booth.y, booth.width, booth.height);
      this.drawGrid(booth, template);
      const reserved: Rect[] = this.drawReservedAreas(template);
      this.drawWalls(template);
      this.drawOpenSides(template);
      this.drawObjects(booth, reserved);
    } finally {
      this.context.restore();
      this.context.beginPath();
    }
  }

  private drawGrid(booth: Rect, template: BoothTemplate): void {
    if (this.viewport === null) {
      return;
    }
    if (isGridVisible(GRID_MINOR_STEP_CM, this.viewport.scale)) {
      this.drawGridLayer(booth, template, GRID_MINOR_STEP_CM, MINOR_GRID, 0.5);
    }
    this.drawGridLayer(booth, template, GRID_MAJOR_STEP_CM, MAJOR_GRID, 0.8);
  }

  private drawGridLayer(booth: Rect, template: BoothTemplate, step: number, color: string, lineWidth: number): void {
    const left: number = Math.max(booth.x, 0);
    const top: number = Math.max(booth.y, 0);
    const right: number = Math.min(booth.x + booth.width, this.canvasWidthVp);
    const bottom: number = Math.min(booth.y + booth.height, this.canvasHeightVp);
    if (left >= right || top >= bottom) {
      return;
    }
    this.context.beginPath();
    this.context.strokeStyle = color;
    this.context.lineWidth = lineWidth;
    const scaleX: number = booth.width / template.widthCm;
    const scaleY: number = booth.height / template.heightCm;
    for (let x = step; x < template.widthCm; x += step) {
      const vx: number = booth.x + x * scaleX;
      if (vx >= left && vx <= right && (step !== GRID_MINOR_STEP_CM || x % GRID_MAJOR_STEP_CM !== 0)) {
        this.context.moveTo(vx, top);
        this.context.lineTo(vx, bottom);
      }
    }
    for (let y = step; y < template.heightCm; y += step) {
      const vy: number = booth.y + y * scaleY;
      if (vy >= top && vy <= bottom && (step !== GRID_MINOR_STEP_CM || y % GRID_MAJOR_STEP_CM !== 0)) {
        this.context.moveTo(left, vy);
        this.context.lineTo(right, vy);
      }
    }
    this.context.stroke();
  }

  private drawReservedAreas(template: BoothTemplate): Rect[] {
    const reserved: Rect[] = [];
    for (const area of template.reservedAreas) {
      const screen = this.worldRectToScreen(area);
      if (screen === null) {
        continue;
      }
      reserved.push(screen);
      this.context.fillStyle = ENTRY_FILL;
      this.context.fillRect(screen.x, screen.y, screen.width, screen.height);
      this.context.strokeStyle = ENTRY_EDGE;
      this.context.lineWidth = 1;
      if (screen.width > 1 && screen.height > 1) {
        this.context.strokeRect(screen.x + 0.5, screen.y + 0.5, screen.width - 1, screen.height - 1);
      }
      const fromRight: boolean = template.openSides.indexOf('right') >= 0 &&
        area.x + area.width === template.widthCm;
      const fromBottom: boolean = template.openSides.indexOf('bottom') >= 0 &&
        area.y + area.height === template.heightCm;
      if (!fromRight && !fromBottom) {
        continue;
      }
      const cx: number = screen.x + screen.width / 2;
      const cy: number = screen.y + screen.height / 2;
      const text: string = '预留区';
      this.context.font = '9vp sans-serif';
      const textWidth: number = this.context.measureText(text).width;
      if (screen.width < 14 || screen.height < 14 || !this.rectVisible(screen)) {
        continue;
      }
      this.context.beginPath();
      if (fromRight) {
        this.context.moveTo(cx + 4, cy);
        this.context.lineTo(cx - 4, cy);
        this.context.lineTo(cx - 1, cy - 3);
        this.context.moveTo(cx - 4, cy);
        this.context.lineTo(cx - 1, cy + 3);
      } else {
        this.context.moveTo(cx, cy + 3);
        this.context.lineTo(cx, cy - 5);
        this.context.lineTo(cx - 3, cy - 2);
        this.context.moveTo(cx, cy - 5);
        this.context.lineTo(cx + 3, cy - 2);
      }
      this.context.stroke();
      if (screen.width >= textWidth + 6 && screen.height >= 29) {
        this.context.fillStyle = ENTRY_EDGE;
        this.context.textAlign = 'center';
        this.context.textBaseline = 'middle';
        this.context.fillText(text, cx, cy + 9);
      }
    }
    return reserved;
  }

  private drawWalls(template: BoothTemplate): void {
    this.context.strokeStyle = BOOTH_WALL;
    this.context.lineWidth = WALL_LINE_WIDTH_VP;
    for (let i = 0; i < template.wallSides.length; i++) {
      this.drawSideLine(template.wallSides[i], template);
    }
  }

  private drawOpenSides(template: BoothTemplate): void {
    this.context.setLineDash(OPEN_SIDE_DASH);
    this.context.strokeStyle = OPEN_EDGE;
    this.context.lineWidth = OPEN_LINE_WIDTH_VP;
    for (let i = 0; i < template.openSides.length; i++) {
      this.drawSideLine(template.openSides[i], template);
    }
    this.context.setLineDash([]);
  }

  private drawSideLine(side: Side, template: BoothTemplate): void {
    let start: Point;
    let end: Point;
    if (side === 'left') {
      start = { x: 0, y: 0 };
      end = { x: 0, y: template.heightCm };
    } else if (side === 'top') {
      start = { x: 0, y: 0 };
      end = { x: template.widthCm, y: 0 };
    } else if (side === 'right') {
      start = { x: template.widthCm, y: 0 };
      end = { x: template.widthCm, y: template.heightCm };
    } else {
      start = { x: 0, y: template.heightCm };
      end = { x: template.widthCm, y: template.heightCm };
    }
    const a: Point | null = this.worldPointToScreen(start.x, start.y);
    const b: Point | null = this.worldPointToScreen(end.x, end.y);
    if (a === null || b === null) {
      return;
    }
    this.context.beginPath();
    this.context.moveTo(a.x, a.y);
    this.context.lineTo(b.x, b.y);
    this.context.stroke();
  }

  private drawObjects(booth: Rect, reserved: Rect[]): void {
    const objects: PlacedObject[] = this.controller.getObjects();
    const preview: PlacedObject | null = this.controller.getPreviewObject();
    const styles: Map<string, number> = collectCanvasIssues(this.layoutIssues);
    const frames: CanvasObjectFrame[] = [];
    objects.sort((a: PlacedObject, b: PlacedObject) => a.zIndex - b.zIndex);
    for (const committed of objects) {
      const committedFootprint = this.controller.getFootprint(committed);
      if (committedFootprint.code !== 'OK' || committedFootprint.data === undefined) {
        continue;
      }
      const rect = this.worldRectToScreen(committedFootprint.data);
      const inPreview = preview !== null && preview.id === committed.id;
      const object = inPreview && preview !== null ? preview : committed;
      let display = rect;
      if (inPreview) {
        const footprint = this.controller.getFootprint(object);
        if (footprint.code === 'OK' && footprint.data !== undefined) {
          display = this.worldRectToScreen(footprint.data);
        }
      }
      const visual = resolveObjectVisualForCatalogId(this.controller, this.viewport, object);
      if (rect === null || display === null || visual === null) {
        continue;
      }
      drawObjectVisual(this.context, visual.imageKey, visual.centerX,
        visual.centerY, visual.widthVp, visual.heightVp, visual.rotation);
      frames.push({
        id: object.id, catalogId: object.catalogId, rect: display, committed: rect,
        issue: styles.get(object.id) ?? 0, preview: inPreview
      });
    }
    for (const frame of frames) {
      if (frame.preview) {
        this.context.strokeStyle = SELECTION_COLOR;
        this.context.globalAlpha = 0.65;
        this.context.lineWidth = 1.2;
        this.context.setLineDash([4, 3]);
        this.strokeFootprint(frame.rect);
        this.context.setLineDash([]);
        this.context.globalAlpha = 1;
      }
      this.drawIssueOutline(frame);
    }
    this.drawLabels(frames, booth, reserved);
  }

  private strokeFootprint(rect: Rect): void {
    this.context.strokeRect(rect.x, rect.y, rect.width, rect.height);
  }

  private drawIssueOutline(frame: CanvasObjectFrame): void {
    const overlap: boolean = (frame.issue & DRAW_OVERLAP) !== 0;
    const entry: boolean = (frame.issue & DRAW_ENTRY) !== 0;
    const error: boolean = (frame.issue & DRAW_ERROR) !== 0;
    if (!overlap && !entry && !error) {
      return;
    }
    this.context.lineWidth = ISSUE_LINE_WIDTH_VP;
    this.context.strokeStyle = error ? BOUNDS_ERROR : (overlap ? OVERLAP_WARNING : ENTRY_WARNING);
    this.context.setLineDash(overlap || error ? [] : [4, 3]);
    this.strokeFootprint(frame.committed);
    this.context.setLineDash([]);
    if (entry && (overlap || error)) {
      const rect: Rect = frame.committed;
      const width: number = Math.min(rect.width * 0.45, 12);
      this.context.strokeStyle = ENTRY_WARNING;
      this.context.beginPath();
      this.context.moveTo(rect.x + (rect.width - width) / 2, rect.y + rect.height + 3);
      this.context.lineTo(rect.x + (rect.width + width) / 2, rect.y + rect.height + 3);
      this.context.stroke();
    }
  }

  private drawSelectionCorners(rect: Rect): void {
    const left: number = rect.x - 3;
    const top: number = rect.y - 3;
    const right: number = rect.x + rect.width + 3;
    const bottom: number = rect.y + rect.height + 3;
    const arm: number = Math.min(7, rect.width / 3, rect.height / 3);
    this.context.strokeStyle = SELECTION_COLOR;
    this.context.lineWidth = SELECTION_LINE_WIDTH_VP;
    this.context.beginPath();
    this.context.moveTo(left, top + arm);
    this.context.lineTo(left, top);
    this.context.lineTo(left + arm, top);
    this.context.moveTo(right - arm, top);
    this.context.lineTo(right, top);
    this.context.lineTo(right, top + arm);
    this.context.moveTo(right, bottom - arm);
    this.context.lineTo(right, bottom);
    this.context.lineTo(right - arm, bottom);
    this.context.moveTo(left + arm, bottom);
    this.context.lineTo(left, bottom);
    this.context.lineTo(left, bottom - arm);
    this.context.stroke();
  }

  private rectVisible(rect: Rect): boolean {
    return rect.x >= 1 && rect.y >= 1 &&
      rect.x + rect.width <= this.canvasWidthVp - 1 && rect.y + rect.height <= this.canvasHeightVp - 1;
  }

  private drawLabels(frames: CanvasObjectFrame[], booth: Rect, reserved: Rect[]): void {
    const protectedRects: Rect[] = reserved.slice();
    let selected: CanvasObjectFrame | undefined = undefined;
    for (const frame of frames) {
      protectedRects.push(frame.rect);
      if (frame.issue !== 0) {
        protectedRects.push(paddedRect(frame.committed, 4));
      }
      if (frame.id === this.selectedId) {
        selected = frame;
      }
    }
    this.context.textAlign = 'center';
    this.context.textBaseline = 'middle';
    if (selected !== undefined) {
      this.drawSelectionCorners(selected.rect);
      const text: string = this.catalogName(selected.catalogId);
      this.context.font = canvasLabelFont(true);
      const width: number = this.context.measureText(text).width + 8;
      const canvas: Rect = { x: 0, y: 0, width: this.canvasWidthVp, height: this.canvasHeightVp };
      const label = resolveCanvasLabel(selected.rect, width, 18, canvas, protectedRects, true);
      if (label !== null) {
        protectedRects.push(label);
        this.drawNamePlate(text, label, SELECTED_LABEL, true);
      }
      protectedRects.push(paddedRect(selected.rect, 5));
    }
    const left: number = Math.max(0, booth.x);
    const top: number = Math.max(0, booth.y);
    const visibleBooth: Rect = { x: left, y: top,
      width: Math.min(this.canvasWidthVp, booth.x + booth.width) - left,
      height: Math.min(this.canvasHeightVp, booth.y + booth.height) - top };
    this.context.font = canvasLabelFont(false);
    for (let i = frames.length - 1; i >= 0; i--) {
      const frame: CanvasObjectFrame = frames[i];
      const rect: Rect = frame.rect;
      if (frame.id === this.selectedId || frame.issue !== 0 || rect.width < 30 || rect.height < 18 ||
        !this.rectVisible(rect)) {
        continue;
      }
      const text: string = this.catalogName(frame.catalogId);
      const width: number = this.context.measureText(text).width + 6;
      if (width > rect.width) {
        continue;
      }
      const label = resolveCanvasLabel(rect, width, 14, visibleBooth, protectedRects, false);
      if (label !== null) {
        protectedRects.push(label);
        this.drawNamePlate(text, label, OBJECT_LABEL, false);
      }
    }
  }

  private drawNamePlate(text: string, box: Rect, color: string, selected: boolean): void {
    this.context.globalAlpha = selected ? 1 : 0.87;
    this.context.fillStyle = BOOTH_FLOOR;
    this.context.fillRect(box.x, box.y, box.width, box.height);
    this.context.globalAlpha = 1;
    this.context.fillStyle = color;
    this.context.fillText(text, box.x + box.width / 2, box.y + box.height / 2);
  }

  private drawCenteredMessage(message: string): void {
    this.context.font = '13vp sans-serif';
    this.context.fillStyle = COLOR_TEXT;
    this.context.textAlign = 'center';
    this.context.textBaseline = 'middle';
    this.context.fillText(message, this.canvasWidthVp / 2, this.canvasHeightVp / 2);
  }

  private worldPointToScreen(x: number, y: number): Point | null {
    if (this.viewport === null) {
      return null;
    }
    const world: Point = { x: x, y: y };
    const result = worldToScreen(world, this.viewport);
    if (result.code !== 'OK' || result.data === undefined) {
      return null;
    }
    return result.data;
  }

  private worldRectToScreen(rect: Rect): Rect | null {
    const topLeft: Point | null = this.worldPointToScreen(rect.x, rect.y);
    const bottomRight: Point | null =
      this.worldPointToScreen(rect.x + rect.width, rect.y + rect.height);
    if (topLeft === null || bottomRight === null) {
      return null;
    }
    const screen: Rect = {
      x: topLeft.x,
      y: topLeft.y,
      width: bottomRight.x - topLeft.x,
      height: bottomRight.y - topLeft.y
    };
    return screen;
  }
}
