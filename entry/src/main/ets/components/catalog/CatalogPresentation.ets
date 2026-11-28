
import { CatalogItem } from '../../model/BoothModels';

export const ALL_CATEGORIES: string = '全部';

export function catalogCategory(item: CatalogItem): string {
  return typeof item.category === 'string' && item.category.length > 0 ? item.category : '未分类';
}

export function catalogName(item: CatalogItem): string {
  return typeof item.name === 'string' && item.name.length > 0 ? item.name : '未命名物件';
}

function selectableCatalogItem(item: CatalogItem, disabled: boolean): boolean {
  return !disabled && item !== null && item !== undefined && typeof item.id === 'string' && item.id.length > 0;
}

export function dispatchCatalogSelection(item: CatalogItem, disabled: boolean,
  onSelect: (id: string) => void): void {
  if (selectableCatalogItem(item, disabled)) {
    onSelect(item.id);
  }
}

export function uniqueCatalogItems(items: CatalogItem[]): CatalogItem[] {
  if (!Array.isArray(items)) {
    return [];
  }
  const seen: Set<string> = new Set<string>();
  return items.filter((item: CatalogItem): boolean => {
    if (!selectableCatalogItem(item, false) || seen.has(item.id)) {
      return false;
    }
    seen.add(item.id);
    return true;
  });
}

export function catalogCategories(items: CatalogItem[]): string[] {
  const categories = new Set<string>([ALL_CATEGORIES]);
  items.forEach((item: CatalogItem) => { categories.add(catalogCategory(item)); });
  return Array.from(categories);
}

export function filterCatalog(items: CatalogItem[], category: string, query: string): CatalogItem[] {
  const normalized: string = query.trim().toLowerCase();
  return items.filter((item: CatalogItem): boolean =>
    (category === ALL_CATEGORIES || catalogCategory(item) === category) &&
    catalogName(item).toLowerCase().includes(normalized));
}

export function catalogColumns(width: number): number {
  return Math.max(1, Math.min(4, Math.floor((width + 8) / 144)));
}
