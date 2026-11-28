import { window } from '@kit.ArkUI';
import {
  EditorOrientationCoordinator, EditorOrientationState, EditorOrientationWindow, EditorWindowSize
} from './EditorOrientationCoordinator';

export const EDITOR_WINDOW_SESSION: string = 'editorWindowSession';

class MainWindowOrientation implements EditorOrientationWindow {
  private readonly mainWindow: window.Window;

  constructor(mainWindow: window.Window) {
    this.mainWindow = mainWindow;
  }

  readPolicy(): number {
    return this.mainWindow.getPreferredOrientation();
  }

  setPolicy(policy: number): Promise<void> {
    return this.mainWindow.setPreferredOrientation(policy as window.Orientation);
  }

  readSize(): EditorWindowSize {
    const rect = this.mainWindow.getWindowProperties().windowRect;
    const ui = this.mainWindow.getUIContext();
    return { width: ui.px2vp(rect.width), height: ui.px2vp(rect.height) };
  }
}

/** Owned by one UIAbility window stage and shared only with its own page. */
export class EditorWindowSession {
  private coordinator: EditorOrientationCoordinator | null = null;
  private onBackground: (() => void) | null = null;
  private listening: boolean = false;
  private readonly onSize = (_size: window.Size): void => {
    this.coordinator?.sizeChanged();
  };

  private readonly mainWindow: window.Window;

  constructor(mainWindow: window.Window) {
    this.mainWindow = mainWindow;
  }

  attach(publish: (state: EditorOrientationState) => void, background: () => void): void {
    this.detach();
    this.onBackground = background;
    this.coordinator = new EditorOrientationCoordinator(new MainWindowOrientation(this.mainWindow),
      window.Orientation.PORTRAIT, window.Orientation.LANDSCAPE, publish);
    try {
      this.mainWindow.on('windowSizeChange', this.onSize);
      this.listening = true;
    } catch (error) {
      this.coordinator.dispose();
      this.coordinator = null;
    }
  }

  request(landscape: boolean, saveBusy: boolean, closing: boolean): boolean {
    return this.coordinator?.request(landscape, saveBusy, closing) ?? false;
  }

  background(): void {
    this.onBackground?.();
  }

  detach(): void {
    this.coordinator?.dispose();
    this.coordinator = null;
    this.onBackground = null;
    if (this.listening) {
      this.listening = false;
      try {
        this.mainWindow.off('windowSizeChange', this.onSize);
      } catch (error) {
        // Destruction can invalidate the native window before page cleanup.
      }
    }
  }
}
