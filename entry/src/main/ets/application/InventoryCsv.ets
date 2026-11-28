import { Inventory } from './MaterialInventory';

export function csvTextField(value: string): string {
  const safe = /^[\s\uFEFF]*[=+\-@＝＋－＠]|^[\t\r\n]/.test(value) ? "'" + value : value;
  return '"' + safe.replace(/"/g, '""') + '"';
}

export function inventoryCsv(inventory: Inventory): string {
  const lines: string[] = ['物件名称,分类,宽度(cm),高度(cm),数量,单件占地(m²),累计占地(m²)'];
  for (const row of inventory.rows) {
    lines.push([csvTextField(row.item.name), csvTextField(row.item.category), row.item.widthCm.toString(),
      row.item.heightCm.toString(), row.quantity.toString(), row.unitArea.toFixed(2), row.totalArea.toFixed(2)].join(','));
  }
  lines.push('合计,,,,' + inventory.quantity + ',,' + inventory.area.toFixed(2));
  return '\uFEFF' + lines.join('\r\n') + '\r\n';
}

