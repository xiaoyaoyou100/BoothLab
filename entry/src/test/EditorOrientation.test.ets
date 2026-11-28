import { describe, it, expect } from '@ohos/hypium';
import {
  EditorBackAction, EditorOrientation, EditorOrientationCoordinator, EditorOrientationState,
  EditorOrientationWindow, EditorWindowSize, editorBackAction, hasLandscapeRoom
} from '../main/ets/application/EditorOrientationCoordinator';
import {
  bookmarkEditorView, createEditorView, EditorViewState
} from '../main/ets/components/editor/EditorViewTransform';

import { EditorController } from '../main/ets/engine/EditorController';

const PORTRAIT_POLICY: number = 1;
const LANDSCAPE_POLICY: number = 2;
const ORIGINAL_POLICY: number = 8;

class FakeWindow implements EditorOrientationWindow {
  width: number = 388;
  height: number = 837;
  policy: number = ORIGINAL_POLICY;
  requests: number[] = [];
  rejectLandscape: boolean = false;
  holdLandscape: boolean = false;
  settleLandscape: () => void = () => {};

  readPolicy(): number {
    return this.policy;
  }

  readSize(): EditorWindowSize {
    return { width: this.width, height: this.height };
  }

  setPolicy(policy: number): Promise<void> {
    this.requests.push(policy);
    if (policy === LANDSCAPE_POLICY && this.rejectLandscape) {
      return Promise.reject(new Error('Window denied the request'));
    }
    if (policy === LANDSCAPE_POLICY && this.holdLandscape) {
      return new Promise<void>((resolve) => {
        this.settleLandscape = () => {
          this.policy = policy;
          resolve();
        };
      });
    }
    this.policy = policy;
    return Promise.resolve();
  }

  orient(wide: boolean): void {
    this.width = wide ? 837 : 388;
    this.height = wide ? 388 : 837;
  }
}

class Fixture {
  window: FakeWindow = new FakeWindow();
  phase: EditorOrientation = EditorOrientation.PORTRAIT;
  pending: boolean = false;
  landscape: boolean = false;
  errors: number = 0;
  notices: number = 0;
  coordinator: EditorOrientationCoordinator;

  constructor(timeoutMs: number = 500) {
    this.coordinator = new EditorOrientationCoordinator(this.window, PORTRAIT_POLICY, LANDSCAPE_POLICY,
      (s: EditorOrientationState) => {
        this.phase = s.phase;
        this.pending = s.pending;
        this.landscape = s.landscape;
        if (s.message.length > 0) { this.errors++; }
        this.notices++;
      }, timeoutMs);
  }
}

function pause(ms: number): Promise<void> {
  return new Promise<void>((resolve) => { setTimeout(resolve, ms); });
}

function view(state: EditorViewState | null): EditorViewState {
  if (state === null) { throw new Error('Expected usable Canvas'); }
  return state;
}

export default function editorOrientationTest(): void {
  describe('V13LandscapeWorkspace', () => {
    it('requires actual usable width and height before accepting landscape', 0, () => {
      expect(hasLandscapeRoom({ width: 388, height: 837 })).assertFalse();
      expect(hasLandscapeRoom({ width: 519, height: 388 })).assertFalse();
      expect(hasLandscapeRoom({ width: 837, height: 299 })).assertFalse();
      expect(hasLandscapeRoom({ width: 837, height: 388 })).assertTrue();
    });

    it('keeps pending independent of saving and blocks repeated direction requests', 0, async (done: Function) => {
      const f = new Fixture();
      expect(f.coordinator.request(true, true, false)).assertFalse();
      expect(f.coordinator.request(true, false, true)).assertFalse();
      expect(f.window.requests.length).assertEqual(0);
      expect(f.coordinator.request(true, false, false)).assertTrue();
      expect(f.phase).assertEqual(EditorOrientation.ENTERING_LANDSCAPE);
      expect(f.coordinator.request(true, false, false)).assertFalse();
      expect(f.coordinator.request(false, false, false)).assertFalse();
      await pause(0);
      expect(f.pending).assertTrue();
      expect(f.landscape).assertFalse();
      f.window.orient(true);
      f.coordinator.sizeChanged();
      expect(f.phase).assertEqual(EditorOrientation.LANDSCAPE);
      expect(f.pending).assertFalse();
      expect(f.coordinator.request(false, true, false)).assertFalse();
      expect(f.coordinator.request(false, false, false)).assertTrue();
      expect(f.phase).assertEqual(EditorOrientation.EXITING_LANDSCAPE);
      expect(f.landscape).assertTrue();
      await pause(0);
      f.window.orient(false);
      f.coordinator.sizeChanged();
      expect(f.phase).assertEqual(EditorOrientation.PORTRAIT);
      expect(f.window.requests.length).assertEqual(2);
      expect(f.window.policy).assertEqual(ORIGINAL_POLICY);
      f.coordinator.dispose();
      done();
    });

    it('restores the original policy and reports a rejected enter only once', 0, async (done: Function) => {
      const f = new Fixture();
      f.window.rejectLandscape = true;
      f.coordinator.request(true, false, false);
      await pause(0);
      expect(f.phase).assertEqual(EditorOrientation.PORTRAIT);
      expect(f.pending).assertFalse();
      expect(f.errors).assertEqual(1);
      expect(f.window.policy).assertEqual(ORIGINAL_POLICY);
      f.coordinator.sizeChanged();
      expect(f.errors).assertEqual(1);
      f.coordinator.dispose();
      done();
    });

    it('times out on an acknowledged request when the window stays narrow', 0, async (done: Function) => {
      const f = new Fixture(15);
      f.coordinator.request(true, false, false);
      await pause(35);
      expect(f.phase).assertEqual(EditorOrientation.PORTRAIT);
      expect(f.errors).assertEqual(1);
      expect(f.window.policy).assertEqual(ORIGINAL_POLICY);
      expect(f.pending).assertFalse();
      f.coordinator.dispose();
      done();
    });

    it('invalidates overdue replies and recovers their late native policy write', 0, async (done: Function) => {
      const f = new Fixture(15);
      f.window.holdLandscape = true;
      f.coordinator.request(true, false, false);
      f.window.orient(true);
      f.coordinator.sizeChanged();
      expect(f.landscape).assertFalse();
      await pause(35);
      f.window.settleLandscape();
      await pause(0);
      expect(f.phase).assertEqual(EditorOrientation.PORTRAIT);
      expect(f.errors).assertEqual(1);
      expect(f.window.policy).assertEqual(ORIGINAL_POLICY);
      expect(f.window.requests.length).assertEqual(3);
      f.coordinator.dispose();
      done();
    });

    it('disposes size and promise callbacks when the window stage is destroyed', 0, async (done: Function) => {
      const f = new Fixture(15);
      f.window.holdLandscape = true;
      f.coordinator.request(true, false, false);
      f.coordinator.dispose();
      f.coordinator.dispose();
      f.window.orient(true);
      f.window.settleLandscape();
      f.coordinator.sizeChanged();
      await pause(35);
      expect(f.notices).assertEqual(1);
      expect(f.window.requests.length).assertEqual(1);
      expect(f.coordinator.request(false, false, false)).assertFalse();
      done();
    });

    it('processes Back as overlay, gesture, pending or landscape exit before leaving editor', 0, () => {
      expect(editorBackAction(true, true, true, true, true)).assertEqual(EditorBackAction.DISMISS);
      expect(editorBackAction(false, true, true, true, true)).assertEqual(EditorBackAction.CANCEL_GESTURE);
      expect(editorBackAction(false, false, true, false, false)).assertEqual(EditorBackAction.WAIT);
      expect(editorBackAction(false, false, false, true, true)).assertEqual(EditorBackAction.WAIT);
      expect(editorBackAction(false, false, false, true, false)).assertEqual(EditorBackAction.EXIT_LANDSCAPE);
      expect(editorBackAction(false, false, false, false, false)).assertEqual(EditorBackAction.LEAVE_EDITOR);
    });

    it('cancels only the live drag and preserves the same draft, selection and redo history', 0, async (done: Function) => {
      const editor = new EditorController('standard');
      const added = editor.addObject('rollup', { x: 500, y: 150 });
      if (added.data === undefined) { throw new Error('Expected a placed rollup'); }
      const id = added.data.id;
      expect(editor.selectObject(id).code).assertEqual('OK');
      expect(editor.rotateObject(id).code).assertEqual('OK');
      expect(editor.moveObject(id, { x: 500, y: 170 }).code).assertEqual('OK');
      expect(editor.undo().code).assertEqual('OK');
      expect(editor.selectObject(id).code).assertEqual('OK');
      const priorDraft = JSON.stringify(editor.exportPlan().data);
      const priorIssues = JSON.stringify(editor.getLayoutIssues());
      const revision = editor.getChangeRevision();
      expect(editor.beginDrag(id, { x: 500, y: 150 }).code).assertEqual('OK');
      expect(editor.updateDrag({ x: 490, y: 140 }).code).assertEqual('OK');
      const f = new Fixture();
      expect(f.coordinator.request(true, false, false)).assertTrue();
      editor.cancelDrag();
      f.window.orient(true);
      await pause(0);
      expect(f.landscape).assertTrue();
      expect(editor.isDragging()).assertFalse();
      expect(JSON.stringify(editor.exportPlan().data)).assertEqual(priorDraft);
      expect(JSON.stringify(editor.getLayoutIssues())).assertEqual(priorIssues);
      expect(editor.getChangeRevision()).assertEqual(revision);
      expect(editor.canUndo()).assertTrue();
      expect(editor.canRedo()).assertTrue();
      expect(editor.getSelectedObject()?.id).assertEqual(id);
      expect(editor.getSelectedObject()?.rotation).assertEqual(90);
      expect(editor.getSelectedObject()?.zIndex).assertEqual(added.data.zIndex);
      expect(editor.redo().code).assertEqual('OK');
      expect(editor.getObjects().find(o => o.id === id)?.centerY).assertEqual(170);
      f.coordinator.dispose();
      done();
    });

    it('fits the landscape canvas and restores the portrait view with safe clamping', 0, () => {
      const portrait = view(createEditorView(388, 490, 600, 400, 28, 2.5, { x: 175, y: 145 }));
      const bookmark = bookmarkEditorView(portrait, true);
      const landscape = view(createEditorView(630, 308, 600, 400, 28, 1, bookmark.focus));
      expect(landscape.zoom).assertEqual(1);
      const restored = view(createEditorView(388, 490, 600, 400, 28, bookmark.zoom, bookmark.focus));
      expect(restored.zoom).assertEqual(2.5);
      expect(Math.abs(restored.worldFocus.x - portrait.worldFocus.x) < 1e-8).assertTrue();
      expect(Math.abs(restored.worldFocus.y - portrait.worldFocus.y) < 1e-8).assertTrue();
      expect(bookmark.pan).assertTrue();
      const smaller = view(createEditorView(330, 420, 600, 400, 28, bookmark.zoom, bookmark.focus));
      expect(smaller.viewport.offsetX <= 0).assertTrue();
      expect(smaller.viewport.offsetX + smaller.viewport.scale * 600 >= smaller.width).assertTrue();
    });
  });
}
