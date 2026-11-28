/** Registers Back handling for the current editor component instance. */
export class EditorBackHandler {
  private listener: (() => boolean) | null = null;

  attach(listener: () => boolean): void {
    this.listener = listener;
  }

  detach(): void {
    this.listener = null;
  }

  handle(): boolean {
    return this.listener?.() ?? false;
  }
}
