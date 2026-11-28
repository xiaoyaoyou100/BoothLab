import { describe, it, expect } from '@ohos/hypium';
import { image } from '@kit.ImageKit';
import { Rotation } from '../main/ets/model/BoothModels';
import { EditorController } from '../main/ets/engine/EditorController';
import { getObjectImagePath, ObjectImageAsset, ObjectImageCache } from
  '../main/ets/components/catalog/ObjectImageAssets';
import {
  drawObjectVisual,
  getObjectVisualStyle,
  ObjectVisualStyle
} from '../main/ets/components/catalog/ObjectVisuals';

/**
 * M3-B01 ObjectVisuals tests.
 *
 * These are pure drawing-contract tests. The recording context captures the
 * Canvas method calls produced by drawObjectVisual so the tests prove the
 * actual translation/rotation/restore order and the unswapped footprint, not
 * just a copy of the style table. ArkUI rendering and touch behaviour are not
 * claimed by these tests.
 */

const STABLE_KEYS: string[] = [
  'reception',
  'display_table',
  'shelf',
  'interactive_screen',
  'chair',
  'storage',
  'sign',
  'plant',
  'plinth',
  'rollup'
];

class RecordedRect {
  x: number;
  y: number;
  width: number;
  height: number;

  constructor(x: number, y: number, width: number, height: number) {
    this.x = x;
    this.y = y;
    this.width = width;
    this.height = height;
  }
}

class RecordingCanvasContext {
  fillStyle: string = '';
  strokeStyle: string = '';
  lineWidth: number = 1;
  calls: string[] = [];
  saveCount: number = 0;
  restoreCount: number = 0;
  translatedX: number = 0;
  translatedY: number = 0;
  rotatedRadians: number = 0;
  rotationCount: number = 0;
  fillRects: RecordedRect[] = [];
  strokeRects: RecordedRect[] = [];
  imageRects: RecordedRect[] = [];
  lineDashCalls: string[] = [];

  save(): void {
    this.calls.push('save');
    this.saveCount++;
  }

  restore(): void {
    this.calls.push('restore');
    this.restoreCount++;
  }

  translate(x: number, y: number): void {
    this.calls.push('translate');
    this.translatedX = x;
    this.translatedY = y;
  }

  rotate(angle: number): void {
    this.calls.push('rotate');
    this.rotatedRadians = angle;
    this.rotationCount++;
  }

  closePath(): void {
    this.calls.push('closePath');
  }

  quadraticCurveTo(cpX: number, cpY: number, endX: number, endY: number): void {
    this.calls.push('quadraticCurveTo:' + [cpX, cpY, endX, endY].join(','));
  }

  beginPath(): void {
    this.calls.push('beginPath');
  }

  moveTo(x: number, y: number): void {
    this.calls.push('moveTo');
  }

  lineTo(x: number, y: number): void {
    this.calls.push('lineTo');
  }

  stroke(): void {
    this.calls.push('stroke');
  }

  fill(): void {
    this.calls.push('fill');
  }

  arc(centerX: number, centerY: number, radius: number,
    startAngle: number, endAngle: number): void {
    this.calls.push('arc');
  }

  fillRect(x: number, y: number, width: number, height: number): void {
    this.calls.push('fillRect');
    this.fillRects.push(new RecordedRect(x, y, width, height));
  }

  drawImage(_pixels: image.PixelMap, x: number, y: number, width: number, height: number): void {
    this.calls.push('drawImage');
    this.imageRects.push(new RecordedRect(x, y, width, height));
  }

  strokeRect(x: number, y: number, width: number, height: number): void {
    this.calls.push('strokeRect');
    this.strokeRects.push(new RecordedRect(x, y, width, height));
  }

  setLineDash(segments: number[]): void {
    this.calls.push('setLineDash');
    this.lineDashCalls.push(segments.join(','));
  }

  clearRect(x: number, y: number, width: number, height: number): void {
    this.calls.push('clearRect');
  }
}

class ThrowingCanvasContext extends RecordingCanvasContext {
  strokeRect(x: number, y: number, width: number, height: number): void {
    throw new Error('draw failure probe');
  }
}

class UnavailableBitmapContext extends RecordingCanvasContext {
  drawImage(_pixels: image.PixelMap, _x: number, _y: number, _width: number, _height: number): void {
    throw new Error('bitmap rejected');
  }
}

function asCanvasContext(context: RecordingCanvasContext): CanvasRenderingContext2D {
  return context as Object as CanvasRenderingContext2D;
}

function drawOn(context: RecordingCanvasContext, imageKey: string,
  centerX: number, centerY: number, width: number, height: number,
  rotation: Rotation, images?: ObjectImageCache): void {
  drawObjectVisual(asCanvasContext(context), imageKey, centerX, centerY,
    width, height, rotation, images);
}

function fakeImage(): ObjectImageAsset {
  // The recorder only consumes draw bounds. The device suite exercises real PixelMaps.
  return { pixels: new Object() as image.PixelMap, width: 68, height: 88 };
}

function expectClose(actual: number, expected: number): void {
  expect(Math.abs(actual - expected) < 0.000001).assertTrue();
}

function isHexColor(value: string): boolean {
  return typeof value === 'string' && /^#[0-9A-Fa-f]{6}$/.test(value);
}

/**
 * A stable fingerprint of the operations after the initial save/translate/
 * rotate. Style writes are intentionally excluded so the fingerprint proves
 * the geometric detail differs, not just the colours.
 */
function detailSignature(context: RecordingCanvasContext, imageKey: string): string {
  drawOn(context, imageKey, 100, 100, 120, 60, 0);
  const parts: string[] = [];
  let seenRotate: boolean = false;
  for (let i = 0; i < context.calls.length; i++) {
    const call: string = context.calls[i];
    if (!seenRotate) {
      if (call === 'rotate') {
        seenRotate = true;
      }
      continue;
    }
    if (call === 'restore') {
      break;
    }
    parts.push(call);
  }
  return parts.join('|') + ':' +
    context.fillRects.length.toString() + ':' + context.strokeRects.length.toString();
}

export default function m3ObjectVisualsTest() {
  describe('M3ObjectVisuals', () => {
    it('mapsAllPackagedImageKeysAndKeepsUnknownKeysUnmapped', 0, () => {
      STABLE_KEYS.forEach((key: string) => {
        expect(getObjectImagePath(key)).assertEqual('objects/' + key + '.png');
      });
      expect(getObjectImagePath('unknown')).assertUndefined();
      expect(getObjectImagePath('../chair')).assertUndefined();
    });

    it('sharesOneDecodeBatchAndNotifiesOnlyLiveViewsOnce', 0, async (done: Function) => {
      const images = new ObjectImageCache();
      const asset = fakeImage();
      let decodes = 0;
      let refreshes = 0;
      let inactiveRefreshes = 0;
      let readyDuringRefresh = false;
      images.subscribe(() => {
        refreshes++;
        readyDuringRefresh = images.get('reception') === asset;
      });
      const unsubscribe = images.subscribe(() => {
        inactiveRefreshes++;
      });
      const loader = async (_path: string): Promise<ObjectImageAsset> => {
        decodes++;
        return asset;
      };
      const first = images.preload(loader);
      const second = images.preload(loader);
      expect(first === second).assertTrue();
      expect(images.get('reception')).assertUndefined();
      unsubscribe();
      await first;
      for (let i = 0; i < 15; i++) {
        drawOn(new RecordingCanvasContext(), 'chair', 20, 20, 24, 24, 0, images);
      }
      await images.preload(loader);
      expect(decodes).assertEqual(10);
      expect(refreshes).assertEqual(1);
      expect(inactiveRefreshes).assertEqual(0);
      expect(readyDuringRefresh).assertTrue();
      done();
    });

    it('keepsOtherImagesReadyAndUsesVectorForFailedAndUnknownKeys', 0, async (done: Function) => {
      const images = new ObjectImageCache();
      await images.preload(async (path: string): Promise<ObjectImageAsset> => {
        if (path === 'objects/chair.png') {
          throw new Error('test asset unavailable');
        }
        return fakeImage();
      });
      ['chair', 'unknown'].forEach((key: string) => {
        const canvas = new RecordingCanvasContext();
        const vector = new RecordingCanvasContext();
        drawOn(vector, key, 10, 25, 30, 20, 0);
        drawOn(canvas, key, 10, 25, 30, 20, 0, images);
        expect(canvas.imageRects.length).assertEqual(0);
        expect(canvas.calls.join('|')).assertEqual(vector.calls.join('|'));
        expect(canvas.restoreCount).assertEqual(1);
      });
      expect(images.get('plant') !== undefined).assertTrue();
      done();
    });

    it('containsImageWithOneCenterRotationAtEveryQuarterTurn', 0, async (done: Function) => {
      const images = new ObjectImageCache();
      await images.preload(async (): Promise<ObjectImageAsset> => fakeImage());
      const rotations: Rotation[] = [0, 90, 180, 270];
      rotations.forEach((rotation: Rotation) => {
        const canvas = new RecordingCanvasContext();
        drawOn(canvas, 'rollup', 66, 111, 48, 18, rotation, images);
        expect(canvas.imageRects.length).assertEqual(1);
        expect(canvas.rotationCount).assertEqual(1);
        expectClose(canvas.translatedX, 66);
        expectClose(canvas.translatedY, 111);
        expectClose(canvas.rotatedRadians, rotation * Math.PI / 180);
        const rect = canvas.imageRects[0];
        expectClose(rect.width, 18 * 68 / 88);
        expectClose(rect.height, 18);
        expectClose(rect.x, -rect.width / 2);
        expectClose(rect.y, -9);
        expect(canvas.calls.includes('fill')).assertFalse();
        expect(canvas.saveCount).assertEqual(1);
        expect(canvas.restoreCount).assertEqual(1);
        expect(canvas.calls[canvas.calls.length - 1]).assertEqual('restore');
      });
      done();
    });

    it('fits the HD sign and retained rollup within unchanged real dimensions at every quarter turn',
      0, async (done: Function) => {
        const images = new ObjectImageCache();
        const base = fakeImage();
        await images.preload(async (path: string): Promise<ObjectImageAsset> => {
          if (path === 'objects/sign.png') {
            return { pixels: base.pixels, width: 768, height: 612 };
          }
          if (path === 'objects/rollup.png') {
            return { pixels: base.pixels, width: 72, height: 93 };
          }
          throw new Error('Not part of this visual check');
        });
        const turns: Rotation[] = [0, 90, 180, 270];
        turns.forEach((turn: Rotation) => {
          const sign = new RecordingCanvasContext();
          const poster = new RecordingCanvasContext();
          drawOn(sign, 'sign', 15, 26, 60, 40, turn, images);
          drawOn(poster, 'rollup', 32, 46, 80, 30, turn, images);
          expectClose(sign.imageRects[0].width, 40 * 768 / 612);
          expectClose(sign.imageRects[0].height, 40);
          expectClose(poster.imageRects[0].width, 30 * 72 / 93);
          expectClose(poster.imageRects[0].height, 30);
          expect(sign.rotationCount).assertEqual(1);
          expect(poster.rotationCount).assertEqual(1);
        });
        const tiny = new RecordingCanvasContext();
        drawOn(tiny, 'rollup', 6, 8, 12, 4.5, 0, images);
        expect(tiny.imageRects.length).assertEqual(0);
        expect(tiny.restoreCount).assertEqual(1);
        done();
      });

    it('skipsInvalidInputsAndFallsBackBelowMinimumRasterSize', 0, async (done: Function) => {
      const images = new ObjectImageCache();
      await images.preload(async (): Promise<ObjectImageAsset> => fakeImage());
      const canvas = new RecordingCanvasContext();
      drawOn(canvas, 'chair', NaN, 25, 30, 20, 0, images);
      drawOn(canvas, 'chair', 20, Infinity, 30, 20, 0, images);
      drawOn(canvas, 'chair', 20, 25, 0, 20, 0, images);
      drawOn(canvas, 'chair', 20, 25, 30, -1, 0, images);
      expect(canvas.calls.length).assertEqual(0);
      drawOn(canvas, 'chair', 20, 25, 6, 4, 0, images);
      expect(canvas.imageRects.length).assertEqual(0);
      const vector = new RecordingCanvasContext();
      drawOn(vector, 'chair', 20, 25, 6, 4, 0);
      expect(canvas.calls.join('|')).assertEqual(vector.calls.join('|'));
      done();
    });

    it('recoversFromCanvasBitmapFailureWithoutTouchingTheController', 0, async (done: Function) => {
      const images = new ObjectImageCache();
      await images.preload(async (): Promise<ObjectImageAsset> => fakeImage());
      const controller = new EditorController('standard');
      const added = controller.addObject('chair', { x: 300, y: 200 });
      expect(added.code).assertEqual('OK');
      const before = JSON.stringify(added.data);
      const revision = controller.getChangeRevision();
      const canvas = new UnavailableBitmapContext();
      drawOn(canvas, 'chair', 100, 75, 30, 30, 90, images);
      const vector = new RecordingCanvasContext();
      drawOn(vector, 'chair', 100, 75, 30, 30, 90);
      expect(canvas.calls.join('|')).assertEqual(vector.calls.join('|'));
      expect(canvas.restoreCount).assertEqual(1);
      expect(controller.getChangeRevision()).assertEqual(revision);
      expect(JSON.stringify(added.data)).assertEqual(before);
      done();
    });

    it('mapsEveryStableKeyToItsOwnStyleAndShape', 0, () => {
      expect(STABLE_KEYS.length).assertEqual(10);
      const shapes: string[] = [];
      for (let i = 0; i < STABLE_KEYS.length; i++) {
        const key: string = STABLE_KEYS[i];
        const style: ObjectVisualStyle = getObjectVisualStyle(key);
        expect(style.imageKey).assertEqual(key);
        expect(style.shape).assertEqual(key);
        expect(isHexColor(style.fillColor)).assertTrue();
        expect(isHexColor(style.strokeColor)).assertTrue();
        expect(isHexColor(style.detailColor)).assertTrue();
        let duplicate: boolean = false;
        for (let j = 0; j < shapes.length; j++) {
          if (shapes[j] === style.shape) {
            duplicate = true;
          }
        }
        expect(duplicate).assertFalse();
        shapes.push(style.shape);
      }
      expect(shapes.length).assertEqual(10);
    });

    it('unknownAndInvalidKeysUseSafeGenericFallback', 0, () => {
      const keys: string[] = ['unknown', '', 'RECEPTION', 'reception ', 'display-table'];
      for (let i = 0; i < keys.length; i++) {
        const style: ObjectVisualStyle = getObjectVisualStyle(keys[i]);
        expect(style.imageKey).assertEqual('generic');
        expect(style.shape).assertEqual('generic');
        expect(isHexColor(style.fillColor)).assertTrue();
      }
    });

    it('styleLookupsAreIndependentAndDoNotShareMutableState', 0, () => {
      const first: ObjectVisualStyle = getObjectVisualStyle('reception');
      const second: ObjectVisualStyle = getObjectVisualStyle('reception');
      expect(first !== second).assertTrue();

      first.fillColor = '#000000';
      first.strokeColor = '#000000';
      first.detailColor = '#000000';
      first.shape = 'mutated';

      const fresh: ObjectVisualStyle = getObjectVisualStyle('reception');
      expect(fresh.fillColor).assertEqual('#E5CFAD');
      expect(fresh.shape).assertEqual('reception');
      expect(fresh.imageKey).assertEqual('reception');
    });

    it('translatesToCentreAndRotatesClockwiseAtEveryLegalAngle', 0, () => {
      const rotations: Rotation[] = [0, 90, 180, 270];
      const expectedRadians: number[] = [
        0,
        Math.PI * 0.5,
        Math.PI,
        Math.PI * 1.5
      ];
      for (let i = 0; i < rotations.length; i++) {
        const context: RecordingCanvasContext = new RecordingCanvasContext();
        drawOn(context, 'reception', 140, 90, 120, 40, rotations[i]);

        expect(context.calls[0]).assertEqual('save');
        expect(context.calls[1]).assertEqual('translate');
        expectClose(context.translatedX, 140);
        expectClose(context.translatedY, 90);
        expect(context.calls[2]).assertEqual('rotate');
        expectClose(context.rotatedRadians, expectedRadians[i]);
        expect(context.calls[context.calls.length - 1]).assertEqual('restore');
        expect(context.saveCount).assertEqual(1);
        expect(context.restoreCount).assertEqual(1);
      }
    });

    it('draws the original orientation again after four real controller rotations', 0, () => {
      const controller = new EditorController('standard');
      const added = controller.addObject('reception', { x: 300, y: 200 });
      expect(added.code).assertEqual('OK');
      if (added.data === undefined) {
        return;
      }
      controller.selectObject(added.data.id);
      const before = new RecordingCanvasContext();
      drawOn(before, 'reception', 30, 20, 70, 30, added.data.rotation);
      for (let step = 0; step < 4; step++) {
        expect(controller.rotateObject(added.data.id).code).assertEqual('OK');
      }
      const afterObject = controller.getSelectedObject();
      expect(afterObject !== null).assertTrue();
      if (afterObject !== null) {
        expect(afterObject.rotation).assertEqual(0);
        expect(afterObject.centerX).assertEqual(300);
        expect(afterObject.centerY).assertEqual(200);
        const after = new RecordingCanvasContext();
        drawOn(after, 'reception', 30, 20, 70, 30, afterObject.rotation);
        expect(after.rotationCount).assertEqual(1);
        expectClose(after.rotatedRadians, before.rotatedRadians);
        expect(after.calls.join('|')).assertEqual(before.calls.join('|'));
      }
    });

    it('drawsUnrotatedFootprintExtentsAfterRotationWithoutSwapping', 0, () => {
      const rotations: Rotation[] = [0, 90, 180, 270];
      for (let i = 0; i < rotations.length; i++) {
        const context: RecordingCanvasContext = new RecordingCanvasContext();
        drawOn(context, 'display_table', 50, 60, 120, 60, rotations[i]);
        expect(context.fillRects.length > 0).assertTrue();
        const base: RecordedRect = context.fillRects[0];
        expectClose(base.x, -60);
        expectClose(base.y, -30);
        expectClose(base.width, 120);
        expectClose(base.height, 60);

        // The 100:40 catalog footprint has an inset rear rail and open front.
        const shelf: RecordingCanvasContext = new RecordingCanvasContext();
        drawOn(shelf, 'shelf', 73, 41, 100, 40, rotations[i]);
        expect(shelf.calls.slice(0, 3).join(',')).assertEqual('save,translate,rotate');
        expect(shelf.calls[shelf.calls.length - 1]).assertEqual('restore');
        expect(shelf.saveCount).assertEqual(1);
        expect(shelf.restoreCount).assertEqual(1);
        expect(shelf.rotationCount).assertEqual(1);
        expectClose(shelf.translatedX, 73);
        expectClose(shelf.translatedY, 41);
        expectClose(shelf.rotatedRadians, i * Math.PI / 2);

        const rail: RecordedRect = shelf.fillRects[0];
        expectClose(rail.x, -45.5);
        expectClose(rail.y, -17);
        expectClose(rail.width, 91);
        expectClose(rail.height, 4.8);
        const localCalls: string[] = shelf.calls.slice(3, -1);
        expect(localCalls.filter((call: string): boolean => call === 'fillRect').length)
          .assertEqual(shelf.fillRects.length);
        for (let j = 0; j < shelf.fillRects.length; j++) {
          const rect: RecordedRect = shelf.fillRects[j];
          expect(rect.width > 0 && rect.height > 0 &&
            rect.x >= -50 && rect.y >= -20 &&
            rect.x + rect.width <= 50 && rect.y + rect.height <= 20).assertTrue();
        }
      }
    });

    it('drawsDistinctGeometricDetailsForAllStableKeys', 0, () => {
      const signatures: string[] = [];
      for (let i = 0; i < STABLE_KEYS.length; i++) {
        const context: RecordingCanvasContext = new RecordingCanvasContext();
        const signature: string = detailSignature(context, STABLE_KEYS[i]);
        let duplicate: boolean = false;
        for (let j = 0; j < signatures.length; j++) {
          if (signatures[j] === signature) {
            duplicate = true;
          }
        }
        expect(duplicate).assertFalse();
        const key: string = STABLE_KEYS[i];
        if (key === 'interactive_screen' || key === 'plant' || key === 'plinth') {
          expect(signature.indexOf('closePath|fill') >= 0).assertTrue();
        }
        if (key === 'plant') {
          expect(signature.indexOf('quadraticCurveTo:') >= 0).assertTrue();
        }
        expect(context.fillRects.length > 0 || signature.indexOf('quadraticCurveTo:') >= 0).assertTrue();
        signatures.push(signature);
      }
      expect(signatures.length).assertEqual(10);
    });


    it('draws the real square plinth through both LOD boundaries', 0, () => {
      const sizes: number[] = [9, 17.9, 18, 40, 40.1];
      const signatures: string[] = [];
      for (const side of sizes) {
        const context = new RecordingCanvasContext();
        drawOn(context, 'plinth', 31, 27, side, side, 0);
        expect(context.fillRects.length >= 2).assertTrue();
        const base: RecordedRect = context.fillRects[0];
        expectClose(base.x, -side / 2);
        expectClose(base.y, -side / 2);
        expectClose(base.width, side);
        expectClose(base.height, side);
        const trace = context.calls.join('|');
        expect(trace.indexOf('closePath|fill') >= 0).assertTrue();
        expect(context.saveCount).assertEqual(1);
        expect(context.restoreCount).assertEqual(1);
        signatures.push(trace);
      }
      expect(signatures[0]).assertEqual(signatures[1]);
      expect(signatures[2]).assertEqual(signatures[3]);
      expect(signatures[1] !== signatures[2]).assertTrue();
      expect(signatures[3] !== signatures[4]).assertTrue();
    });

    it('keeps all ten real-ratio fill rectangles within their local footprint', 0, () => {
      const widths: number[] = [140, 120, 100, 100, 50, 90, 60, 60, 80, 80];
      const heights: number[] = [60, 60, 40, 40, 50, 50, 40, 60, 80, 30];
      for (let i: number = 0; i < STABLE_KEYS.length; i++) {
        for (const scale of [0.15, 0.55, 1.05]) {
          const width: number = widths[i] * scale;
          const height: number = heights[i] * scale;
          const context = new RecordingCanvasContext();
          drawOn(context, STABLE_KEYS[i], 12, 20, width, height, 90);
          for (const rect of context.fillRects) {
            expect(rect.x >= -width / 2 - 0.000001 && rect.y >= -height / 2 - 0.000001 &&
              rect.x + rect.width <= width / 2 + 0.000001 &&
              rect.y + rect.height <= height / 2 + 0.000001).assertTrue();
          }
          expect(context.rotationCount).assertEqual(1);
          expect(context.restoreCount).assertEqual(1);
        }
      }
    });

    it('preserves separate rollup edges and deterministic plant paths at small projection', 0, () => {
      const rollup = new RecordingCanvasContext();
      drawOn(rollup, 'rollup', 0, 0, 16.6 * 80 / 30, 16.6, 270);
      const footprint: RecordedRect[] = rollup.fillRects;
      expect(footprint.some((r: RecordedRect): boolean => r.y < 0 && r.width > 26)).assertTrue();
      expect(footprint.some((r: RecordedRect): boolean => r.y > 0 && r.width > 26)).assertTrue();
      const first = new RecordingCanvasContext();
      const second = new RecordingCanvasContext();
      drawOn(first, 'plant', 4, 6, 14, 14, 90);
      drawOn(second, 'plant', 4, 6, 14, 14, 90);
      expect(first.calls.join('|')).assertEqual(second.calls.join('|'));
    });

    it('drawsUnknownKeysWithGenericDashedGeometry', 0, () => {
      const context: RecordingCanvasContext = new RecordingCanvasContext();
      drawOn(context, 'mystery_object', 30, 40, 80, 60, 0);
      expect(context.fillRects.length > 0).assertTrue();
      expect(context.lineDashCalls.length >= 2).assertTrue();
      expect(context.lineDashCalls.indexOf('4,3') >= 0).assertTrue();
      expect(context.lineDashCalls[context.lineDashCalls.length - 1]).assertEqual('');
      expect(context.saveCount).assertEqual(1);
      expect(context.restoreCount).assertEqual(1);
    });

    it('ignoresInvalidDimensionsCentresAndContextSafely', 0, () => {
      const cases: number[][] = [
        [0, 40],
        [-10, 40],
        [40, 0],
        [40, -10],
        [NaN, 40],
        [40, NaN],
        [Infinity, 40],
        [40, Infinity]
      ];
      for (let i = 0; i < cases.length; i++) {
        const context: RecordingCanvasContext = new RecordingCanvasContext();
        drawOn(context, 'reception', 10, 10, cases[i][0], cases[i][1], 0);
        expect(context.calls.length).assertEqual(0);
        expect(context.saveCount).assertEqual(0);
      }

      const badCentre: RecordingCanvasContext = new RecordingCanvasContext();
      drawOn(badCentre, 'reception', NaN, 10, 80, 40, 0);
      expect(badCentre.calls.length).assertEqual(0);

      const badCentreY: RecordingCanvasContext = new RecordingCanvasContext();
      drawOn(badCentreY, 'reception', 10, Infinity, 80, 40, 0);
      expect(badCentreY.calls.length).assertEqual(0);

      const nullContext: CanvasRenderingContext2D =
        JSON.parse('null') as CanvasRenderingContext2D;
      drawObjectVisual(nullContext, 'reception', 10, 10, 80, 40, 0);
    });

    it('treatsInvalidRuntimeRotationAsZeroDegrees', 0, () => {
      const context: RecordingCanvasContext = new RecordingCanvasContext();
      drawOn(context, 'chair', 20, 30, 50, 50, 45 as Rotation);
      expect(context.rotationCount).assertEqual(1);
      expectClose(context.rotatedRadians, 0);
      expect(context.fillRects.length > 0).assertTrue();
    });

    it('restoresCanvasStateEvenWhenDrawingThrows', 0, () => {
      const context: ThrowingCanvasContext = new ThrowingCanvasContext();
      let threw: boolean = false;
      try {
        drawOn(context, 'storage', 20, 30, 90, 50, 0);
      } catch (error) {
        threw = true;
      }
      expect(threw).assertTrue();
      expect(context.saveCount).assertEqual(1);
      expect(context.restoreCount).assertEqual(1);
      expect(context.calls[context.calls.length - 1]).assertEqual('restore');
    });
  });
}
