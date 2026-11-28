import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { EDITOR_WINDOW_SESSION, EditorWindowSession } from '../application/EditorWindowSession';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  private editorWindow: EditorWindowSession | null = null;
  private stageGeneration: number = 0;
  private initialOrientationTimer: number = -1;
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    this.releaseWindow();
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    this.releaseWindow();
    const generation = this.stageGeneration;
    const pageStorage = new LocalStorage();
    let loaded = false;
    const loadPage = (): void => {
      if (loaded || generation !== this.stageGeneration) { return; }
      loaded = true;
      clearTimeout(this.initialOrientationTimer);
      this.initialOrientationTimer = -1;
      windowStage.loadContent('pages/Index', pageStorage, (err) => {
        if (err.code) {
          hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
          return;
        }
        hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
      });
    };
    try {
      const mainWindow = windowStage.getMainWindowSync();
      this.editorWindow = new EditorWindowSession(mainWindow);
      pageStorage.setOrCreate(EDITOR_WINDOW_SESSION, this.editorWindow);
      // A force-stopped landscape window can leave the next launch physically wide.
      // Start a fresh stage in portrait, with a bounded wait even on a broken window.
      this.initialOrientationTimer = setTimeout(loadPage, 1200);
      mainWindow.setPreferredOrientation(window.Orientation.PORTRAIT).then(loadPage).catch(loadPage);
    } catch (error) {
      hilog.warn(DOMAIN, 'BoothLab', 'Main window unavailable for landscape editing');
      loadPage();
    }
  }

  onWindowStageDestroy(): void {
    this.releaseWindow();
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  private releaseWindow(): void {
    this.stageGeneration++;
    clearTimeout(this.initialOrientationTimer);
    this.initialOrientationTimer = -1;
    this.editorWindow?.detach();
    this.editorWindow = null;
  }

  onForeground(): void {
    // Ability has brought to foreground
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    this.editorWindow?.background();
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }
}