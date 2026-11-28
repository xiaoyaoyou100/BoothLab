import { image } from '@kit.ImageKit';
import { ObjectImageAsset, objectImageAssets } from './ObjectImageAssets';

export function observeObjectImages(uiContext: UIContext, onReady: () => void): () => void {
  const unsubscribe = objectImageAssets.subscribe(onReady);
  preloadObjectImages(uiContext);
  return unsubscribe;
}

export function preloadObjectImages(uiContext: UIContext): Promise<void> {
  const resources = uiContext.getHostContext()?.resourceManager;
  if (resources === undefined) {
    return Promise.resolve();
  }
  return objectImageAssets.preload(async (path: string): Promise<ObjectImageAsset> => {
    const content = await resources.getRawFileContent(path);
    const source = image.createImageSource(
      content.buffer.slice(content.byteOffset, content.byteOffset + content.byteLength));
    try {
      const info = await source.getImageInfo();
      const pixels = await source.createPixelMap();
      return { pixels: pixels, width: info.size.width, height: info.size.height };
    } finally {
      await source.release();
    }
  });
}
