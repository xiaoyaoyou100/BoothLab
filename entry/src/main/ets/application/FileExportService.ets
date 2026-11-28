import { common } from '@kit.AbilityKit';
import { picker, fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';

export type FileExportResult = 'SAVED' | 'CANCELLED';

export function exportFilename(name: string, suffix: string): string {
  let safe = name.replace(/[<>:"/\\|?*\u0000-\u001f]/g, '_').replace(/[ .]+$/g, '').trim();
  safe = Array.from(safe).slice(0, 36).join('');
  return 'BoothLab_' + (safe.length > 0 ? safe : '展位') + '_' + suffix;
}

export async function saveExport(host: common.UIAbilityContext, filename: string, bytes: ArrayBuffer,
  isCurrent: () => boolean): Promise<FileExportResult> {
  if (!isCurrent()) {
    return 'CANCELLED';
  }
  const options = new picker.DocumentSaveOptions();
  options.newFileNames = [filename];
  let uris: string[];
  try {
    uris = await new picker.DocumentViewPicker(host).save(options);
  } catch (error) {
    const failure = error as BusinessError;
    throw new Error('无法选择保存位置（' + failure.code + '）。');
  }
  if (uris.length === 0 || !isCurrent()) {
    return 'CANCELLED';
  }
  try {
    const file = await fileIo.open(uris[0], fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    try {
      let offset = 0;
      while (offset < bytes.byteLength) {
        const written = await fileIo.write(file.fd, offset === 0 ? bytes : bytes.slice(offset));
        if (written <= 0) {
          throw new Error('写入未完成。');
        }
        offset += written;
      }
      await fileIo.fsync(file.fd);
    } finally {
      await fileIo.close(file);
    }
    return 'SAVED';
  } catch (error) {
    const failure = error as BusinessError;
    throw new Error('文件写入失败' + (failure.code ? '（' + failure.code + '）' : '') + '，请重试。');
  }
}

