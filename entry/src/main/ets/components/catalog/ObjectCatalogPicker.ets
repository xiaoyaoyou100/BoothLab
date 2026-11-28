/**
 * BoothLab M3-B01 object catalog picker.
 *
 * Presentation-only component: the parent owns plans and passes the catalog
 * items it wants to expose. A tap produces exactly one `onSelect(catalogId)`
 * call; the parent validates the id, finds a legal centre and calls the
 * existing add path. This component never imports Controller, Repository or
 * Preferences and never mutates the caller's items.
 *
 * Category filtering and the highlighted card are local presentation state.
 * `disabled` (for example while dragging or while the editor is locked)
 * suppresses selection callbacks and is shown explicitly on every card.
 * Each card renders the shared top view from ObjectVisuals.
 */

import { BOOTH_FLOOR } from '../CanvasVisualTheme';
import { CatalogItem, Rotation } from '../../model/BoothModels';
import { drawObjectVisual } from './ObjectVisuals';
import { observeObjectImages } from './ObjectImageLoader';

import { Studio } from '../StudioTheme';
import { ALL_CATEGORIES, catalogCategories, catalogCategory, catalogColumns, catalogName,
  dispatchCatalogSelection, filterCatalog, uniqueCatalogItems } from './CatalogPresentation';

const NO_ROTATION: Rotation = 0;
const PREVIEW_WIDTH_VP: number = 72;
const PREVIEW_HEIGHT_VP: number = 44;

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

function isPositiveNumber(value: number): boolean {
  return typeof value === 'number' && Number.isFinite(value) && value > 0;
}

function formatDimension(value: number): string {
  if (!isPositiveNumber(value)) {
    return '—';
  }
  if (Number.isInteger(value)) {
    return value.toString();
  }
  return value.toFixed(1);
}

export interface CatalogPreviewSize {
  width: number;
  height: number;
}

export function resolveCatalogPreviewSize(widthCm: number, heightCm: number,
  canvasWidthVp: number, canvasHeightVp: number): CatalogPreviewSize | null {
  let width: number = PREVIEW_WIDTH_VP * 0.72;
  let height: number = PREVIEW_HEIGHT_VP * 0.6;
  if (isPositiveNumber(widthCm) && isPositiveNumber(heightCm)) {
    const scale: number = Math.min((canvasWidthVp - 12) / widthCm, (canvasHeightVp - 10) / heightCm);
    width = widthCm * scale;
    height = heightCm * scale;
  }
  return isPositiveNumber(width) && isPositiveNumber(height) ? { width: width, height: height } : null;
}

/**
 * One object preview. The Canvas has a fixed touch-friendly size; the
 * object is scaled uniformly from its real catalog aspect ratio solely for
 * presentation, so ObjectVisuals still receives vp extents and no cm values.
 */
@Component
struct ObjectCatalogVisual {
  @Prop @Watch('handleItemChanged') item: CatalogItem;

  private context: CanvasRenderingContext2D =
    new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private canvasWidthVp: number = 0;
  private canvasHeightVp: number = 0;
  private canvasReady: boolean = false;
  private stopObservingImages: () => void = () => {};

  aboutToAppear(): void {
    this.stopObservingImages = observeObjectImages(this.getUIContext(), () => this.redraw());
  }

  aboutToDisappear(): void {
    this.stopObservingImages();
  }

  private handleItemChanged(): void {
    this.redraw();
  }

  build() {
    Canvas(this.context)
      .width('100%')
      .height(86)
      .backgroundColor(BOOTH_FLOOR)
      .borderRadius(8)
      .onReady(() => {
        this.canvasReady = true;
        this.redraw();
      })
      .onAreaChange((_oldValue: Area, newValue: Area) => {
        this.canvasWidthVp = lengthToVp(newValue.width);
        this.canvasHeightVp = lengthToVp(newValue.height);
        this.redraw();
      })
  }

  private redraw(): void {
    if (!this.canvasReady || this.canvasWidthVp <= 0 || this.canvasHeightVp <= 0) {
      return;
    }
    this.context.clearRect(0, 0, this.canvasWidthVp, this.canvasHeightVp);
    this.context.fillStyle = BOOTH_FLOOR;
    this.context.fillRect(0, 0, this.canvasWidthVp, this.canvasHeightVp);

    if (this.item === null || this.item === undefined) {
      return;
    }
    const imageKey: string = typeof this.item.imageKey === 'string' ? this.item.imageKey : '';

    const size = resolveCatalogPreviewSize(this.item.widthCm, this.item.heightCm,
      this.canvasWidthVp, this.canvasHeightVp);
    if (size === null) {
      return;
    }
    drawObjectVisual(this.context, imageKey, this.canvasWidthVp * 0.5, this.canvasHeightVp * 0.5,
      size.width, size.height, NO_ROTATION);
  }
}


@Component
export struct ObjectCatalogPicker {
  @Prop items: CatalogItem[] = [];
  @Prop disabled: boolean = false;
  onSelect: (catalogId: string) => void = () => {};

  @State selectedCatalogId: string = '';
  @State activeCategory: string = ALL_CATEGORIES;
  @State query: string = '';
  @State columns: number = 2;

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Image($r('app.media.startIcon')).width(32).height(32).draggable(false).accessibilityLevel('no')
        Text('物件库')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(Studio.brandInk)
          .layoutWeight(1)
        Text(this.disabled ? '已锁定' : this.safeItems().length.toString() + ' 件可选')
          .fontSize(13)
          .fontColor(Studio.muted)
      }
      .width('100%')
      .height(44)
      .padding({ right: 46 })
      .accessibilityText('物件库，点按卡片添加物件')

      if (this.safeItems().length > 0) {
        TextInput({ placeholder: '搜索物件名称', text: this.query })
          .id('catalog-search')
          .width('100%')
          .height(Studio.control)
          .fontSize(14)
          .fontColor(Studio.text)
          .placeholderColor(Studio.muted)
          .backgroundColor(Studio.tint)
          .borderRadius(Studio.corner)
          .cancelButton({ style: CancelButtonStyle.INPUT })
          .accessibilityText('搜索物件名称')
          .enabled(!this.disabled)
          .onChange((value: string) => { this.query = value; })

        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.categoryOptions(), (category: string) => {
              Button(category, { type: ButtonType.Normal })
                .id('catalog-category-' + category)
                .height(Studio.control)
                .constraintSize({ minWidth: Studio.control })
                .padding({ left: 12, right: 12 })
                .fontSize(13)
                .fontColor(this.activeFilter() === category ? Studio.surface : Studio.brandInk)
                .backgroundColor(this.activeFilter() === category ? Studio.primary : Studio.tint)
                .borderRadius(Studio.corner)
                .enabled(!this.disabled)
                .opacity(this.disabled ? Studio.disabled : 1)
                .onClick(() => {
                  if (!this.disabled) {
                    this.activeCategory = category;
                  }
                })
                .accessibilityText('筛选物件分类：' + category +
                  (this.activeFilter() === category ? '，已选中' : ''))
            }, (category: string): string => category)
          }
        }
        .width('100%')
        .height(Studio.control)
        .scrollable(ScrollDirection.Horizontal)
        .align(Alignment.Start)
        .scrollBar(BarState.Off)
        .accessibilityText('物件分类，可左右滑动')
      }

      if (this.safeItems().length === 0 || this.visibleItems().length === 0) {
        Column({ space: 8 }) {
          Text(this.safeItems().length === 0 ? '暂无可添加的物件' : '没有匹配的物件')
            .fontSize(16)
            .fontColor(Studio.text)
          if (this.safeItems().length > 0) {
            Button('清除筛选', { type: ButtonType.Normal })
              .id('catalog-clear-filters')
              .height(Studio.control)
              .fontColor(Studio.brandInk)
              .backgroundColor(Studio.tint)
              .borderRadius(Studio.corner)
              .enabled(!this.disabled)
              .onClick(() => {
                this.query = '';
                this.activeCategory = ALL_CATEGORIES;
              })
          }
        }
        .id(this.safeItems().length === 0 ? 'catalog-empty' : 'catalog-filter-empty')
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 8 }) {
          ForEach(this.visibleItems(), (item: CatalogItem) => {
            ListItem() {
              this.itemCard(item)
            }
          }, (item: CatalogItem): string => item.id)
        }
        .id('catalog-item-list')
        .width('100%')
        .layoutWeight(1)
        .lanes(this.columns, 8)
        .scrollBar(BarState.Auto)
        .onAreaChange((_old: Area, area: Area) => {
          this.columns = catalogColumns(lengthToVp(area.width));
        })
      }
    }
    .id('object-catalog-picker')
    .width('100%')
    .layoutWeight(1)
    .padding({ left: Studio.pageInset, right: Studio.pageInset, top: 8, bottom: 12 })
    .backgroundColor(Studio.page)
    .borderRadius(Studio.corner)
  }

  @Builder
  private itemCard(item: CatalogItem) {
    Column({ space: 6 }) {
      ObjectCatalogVisual({ item: item })
      Row({ space: 4 }) {
        Column({ space: 3 }) {
          Text(catalogName(item))
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(Studio.brandInk)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.dimensionText(item))
            .fontSize(12)
            .fontColor(Studio.muted)
          Text(catalogCategory(item))
            .fontSize(11)
            .fontColor(Studio.muted)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('＋')
          .fontSize(19)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.disabled ? Studio.muted : Studio.surface)
          .width(28)
          .height(28)
          .textAlign(TextAlign.Center)
          .backgroundColor(this.disabled ? Studio.tint : Studio.primary)
          .borderRadius(14)
          .accessibilityLevel('no')
      }
      .width('100%')
    }
    .id('catalog-item-' + item.id)
    .width('100%')
    .padding(8)
    .backgroundColor(this.selectedCatalogId === item.id ? Studio.tint : Studio.surface)
    .borderRadius(Studio.corner)
    .border({ width: 1, color: this.selectedCatalogId === item.id ? Studio.primary : Studio.line })
    .enabled(!this.disabled)
    .opacity(this.disabled ? Studio.disabled : 1)
    .focusable(true)
    .accessibilityText(catalogName(item) + '，' + catalogCategory(item) + '，尺寸 ' +
      this.dimensionText(item) + (this.disabled ? '，当前不可添加' : '，点按添加一个'))
    .onClick(() => {
      dispatchCatalogSelection(item, this.disabled, (id: string) => {
        this.selectedCatalogId = id;
        this.onSelect(id);
      });
    })
  }

  private safeItems(): CatalogItem[] {
    return uniqueCatalogItems(this.items);
  }

  private categoryOptions(): string[] {
    return catalogCategories(this.safeItems());
  }

  private activeFilter(): string {
    return this.categoryOptions().includes(this.activeCategory) ? this.activeCategory : ALL_CATEGORIES;
  }

  private visibleItems(): CatalogItem[] {
    return filterCatalog(this.safeItems(), this.activeFilter(), this.query);
  }

  private dimensionText(item: CatalogItem): string {
    if (!isPositiveNumber(item.widthCm) || !isPositiveNumber(item.heightCm)) {
      return '尺寸未知';
    }
    return formatDimension(item.widthCm) + ' × ' + formatDimension(item.heightCm) + ' cm';
  }
}
