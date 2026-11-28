export enum EditorOrientation {
  PORTRAIT,
  ENTERING_LANDSCAPE,
  LANDSCAPE,
  EXITING_LANDSCAPE
}

export interface EditorWindowSize {
  width: number;
  height: number;
}

export interface EditorOrientationWindow {
  readPolicy(): number;
  setPolicy(policy: number): Promise<void>;
  readSize(): EditorWindowSize;
}

export interface EditorOrientationState {
  phase: EditorOrientation;
  landscape: boolean;
  pending: boolean;
  width: number;
  message: string;
}

export enum EditorBackAction {
  DISMISS,
  CANCEL_GESTURE,
  WAIT,
  EXIT_LANDSCAPE,
  LEAVE_EDITOR
}

export function editorBackAction(overlay: boolean, gesture: boolean, pending: boolean,
  landscape: boolean, saveBusy: boolean): EditorBackAction {
  if (overlay) { return EditorBackAction.DISMISS; }
  if (gesture) { return EditorBackAction.CANCEL_GESTURE; }
  if (pending || (landscape && saveBusy)) { return EditorBackAction.WAIT; }
  return landscape ? EditorBackAction.EXIT_LANDSCAPE : EditorBackAction.LEAVE_EDITOR;
}

export function hasLandscapeRoom(size: EditorWindowSize): boolean {
  // Whole-window vp budget for the toolbar, tool panel and usable canvas.
  return size.width > size.height && size.width >= 520 && size.height >= 300;
}

/** Window requests and viewport layout are session state only. */
export class EditorOrientationCoordinator {
  private phase: EditorOrientation = EditorOrientation.PORTRAIT;
  private sequence: number = 0;
  private timer: number = -1;
  private acknowledged: boolean = false;
  private previousPolicy: number;
  private disposed: boolean = false;

  private readonly port: EditorOrientationWindow;
  private readonly portraitPolicy: number;
  private readonly landscapePolicy: number;
  private readonly publish: (state: EditorOrientationState) => void;
  private readonly timeoutMs: number;
  private recoveryPolicy: number | null = null;

  constructor(port: EditorOrientationWindow, portraitPolicy: number, landscapePolicy: number,
    publish: (state: EditorOrientationState) => void, timeoutMs: number = 1800) {
    this.port = port;
    this.portraitPolicy = portraitPolicy;
    this.landscapePolicy = landscapePolicy;
    this.publish = publish;
    this.timeoutMs = timeoutMs;
    this.previousPolicy = portraitPolicy;
  }

  isPending(): boolean {
    return this.phase === EditorOrientation.ENTERING_LANDSCAPE ||
      this.phase === EditorOrientation.EXITING_LANDSCAPE;
  }

  request(landscape: boolean, saveBusy: boolean, closing: boolean): boolean {
    if (this.disposed || this.isPending() || saveBusy || closing ||
      landscape === (this.phase === EditorOrientation.LANDSCAPE)) {
      return false;
    }
    if (landscape) {
      try {
        this.previousPolicy = this.port.readPolicy();
      } catch (error) {
        this.report('无法读取窗口方向，已保留编辑状态');
        return false;
      }
    }
    this.phase = landscape ? EditorOrientation.ENTERING_LANDSCAPE : EditorOrientation.EXITING_LANDSCAPE;
    this.acknowledged = false;
    this.recoveryPolicy = null;
    const token: number = ++this.sequence;
    this.report('');
    this.timer = setTimeout(() => this.fallback(token), this.timeoutMs);
    this.applyRequest(landscape ? this.landscapePolicy : this.previousPolicy, token);
    return true;
  }

  sizeChanged(): void {
    if (this.disposed) { return; }
    const size: EditorWindowSize = this.readSize();
    if (this.isPending() && this.acknowledged) {
      if (this.phase === EditorOrientation.ENTERING_LANDSCAPE && hasLandscapeRoom(size)) {
        this.finish(EditorOrientation.LANDSCAPE, '');
      } else if (this.phase === EditorOrientation.EXITING_LANDSCAPE &&
        size.width > 0 && size.height >= size.width) {
        this.finish(EditorOrientation.PORTRAIT, '');
      }
    } else if (this.phase === EditorOrientation.LANDSCAPE) {
      if (!hasLandscapeRoom(size)) {
        this.fallback(this.sequence);
      } else {
        this.report('');
      }
    }
  }

  dispose(): void {
    if (this.disposed) { return; }
    this.disposed = true;
    this.sequence++;
    clearTimeout(this.timer);
  }

  private applyRequest(policy: number, token: number): void {
    try {
      this.port.setPolicy(policy).then((): void => {
        if (!this.disposed && token === this.sequence && this.isPending()) {
          this.acknowledged = true;
          this.sizeChanged();
        } else if (!this.disposed && token + 1 === this.sequence && this.recoveryPolicy !== null) {
          // An overdue setter can finish after the timeout's restoration.
          if (this.port.readPolicy() !== this.recoveryPolicy) {
            this.restorePolicy(this.recoveryPolicy, token + 1);
          }
        }
      }).catch((): void => this.fallback(token));
    } catch (error) {
      this.fallback(token);
    }
  }

  private fallback(token: number): void {
    if (this.disposed || token !== this.sequence) { return; }
    const entering: boolean = this.phase === EditorOrientation.ENTERING_LANDSCAPE;
    const policy: number = entering ? this.previousPolicy : this.portraitPolicy;
    this.recoveryPolicy = policy;
    this.finish(EditorOrientation.PORTRAIT, entering ?
      '横屏切换未完成，已保留编辑状态' : '窗口空间不足或方向恢复失败，已恢复竖屏工具');
    this.restorePolicy(policy, this.sequence);
  }

  private restorePolicy(policy: number, token: number): void {
    try {
      this.port.setPolicy(policy).catch((): void => {
        if (!this.disposed && token === this.sequence && policy !== this.portraitPolicy) {
          this.recoveryPolicy = this.portraitPolicy;
          this.restorePolicy(this.portraitPolicy, token);
        }
      });
    } catch (error) {
      // The window may have been destroyed while restoring its policy.
    }
  }

  private finish(phase: EditorOrientation, message: string): void {
    clearTimeout(this.timer);
    this.timer = -1;
    this.sequence++;
    this.phase = phase;
    this.report(message);
  }

  private readSize(): EditorWindowSize {
    try {
      return this.port.readSize();
    } catch (error) {
      return { width: 0, height: 0 };
    }
  }

  private report(message: string): void {
    this.publish({
      phase: this.phase,
      landscape: this.phase === EditorOrientation.LANDSCAPE || this.phase === EditorOrientation.EXITING_LANDSCAPE,
      pending: this.isPending(),
      width: this.readSize().width,
      message: message
    });
  }
}
