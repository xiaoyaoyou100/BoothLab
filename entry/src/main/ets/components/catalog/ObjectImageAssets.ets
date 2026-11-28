import { image } from '@kit.ImageKit';

export interface ObjectImageAsset {
  pixels: image.PixelMap;
  width: number;
  height: number;
}

const IMAGE_PATHS: ReadonlyMap<string, string> = new Map<string, string>([
  ['reception', 'objects/reception.png'],
  ['display_table', 'objects/display_table.png'],
  ['shelf', 'objects/shelf.png'],
  ['interactive_screen', 'objects/interactive_screen.png'],
  ['chair', 'objects/chair.png'],
  ['storage', 'objects/storage.png'],
  ['sign', 'objects/sign.png'],
  ['plant', 'objects/plant.png'],
  ['plinth', 'objects/plinth.png'],
  ['rollup', 'objects/rollup.png']
]);

export function getObjectImagePath(key: string): string | undefined {
  return IMAGE_PATHS.get(key);
}

type ImageLoader = (path: string) => Promise<ObjectImageAsset>;
type ImageListener = () => void;

/** One bounded cache for the packaged images, shared for the UI process lifetime. */
export class ObjectImageCache {
  private images = new Map<string, ObjectImageAsset>();
  private listeners = new Set<ImageListener>();
  private request: Promise<void> | undefined;
  private settled: boolean = false;

  get(key: string): ObjectImageAsset | undefined {
    return this.settled ? this.images.get(key) : undefined;
  }

  preload(load: ImageLoader): Promise<void> {
    if (this.request === undefined) {
      // Defer reading until request is recorded, even when a loader resolves synchronously.
      this.request = Promise.resolve().then(async () => {
        const jobs: Promise<void>[] = [];
        IMAGE_PATHS.forEach((path: string, key: string) => {
          jobs.push(this.loadOne(load, key, path));
        });
        await Promise.all(jobs);
        this.settled = true;
        const listeners = Array.from(this.listeners);
        listeners.forEach((listener: ImageListener) => {
          if (this.listeners.delete(listener)) {
            try {
              listener();
            } catch (error) {
              // One inaccessible Canvas must not suppress the other visual refreshes.
            }
          }
        });
      });
    }
    return this.request;
  }

  subscribe(listener: ImageListener): ImageListener {
    if (!this.settled) {
      this.listeners.add(listener);
    }
    return () => {
      this.listeners.delete(listener);
    };
  }

  private async loadOne(load: ImageLoader, key: string, path: string): Promise<void> {
    try {
      this.images.set(key, await load(path));
    } catch (error) {
      // Immutable rawfiles are loaded at most once. Missing entries use the vector renderer.
    }
  }
}

export const objectImageAssets = new ObjectImageCache();
