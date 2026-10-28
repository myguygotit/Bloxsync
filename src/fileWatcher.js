const fs = require('fs');
const path = require('path');
const syncEngine = require('./syncEngine');
const { WATCH_DEBOUNCE_MS } = require('./config');

class FileWatcher {
  constructor() {
    this.currentWatcher = null;
    this.watchedSrcDir = null;
    this.eventQueue = [];
    this.debounceTimers = new Map();
    this.longPollListeners = [];
  }

  setWatchTarget(srcDir) {
    if (this.watchedSrcDir === srcDir && this.currentWatcher) {
      return;
    }

    if (this.currentWatcher) {
      try {
        this.currentWatcher.close();
      } catch (e) {
        // Ignore
      }
      this.currentWatcher = null;
    }

    this.watchedSrcDir = srcDir;
    this.eventQueue = [];

    if (!fs.existsSync(srcDir)) return;

    try {
      this.currentWatcher = fs.watch(srcDir, { recursive: true }, (eventType, filename) => {
        if (!filename) return;
        if (filename.includes('.git') || filename.includes('.structure_meta.json') || filename.includes('_duplicates_catalog.json')) return;

        const isLuau = filename.endsWith('.luau') || filename.endsWith('.lua');
        const isJson = filename.endsWith('.json');

        if (!isLuau && !isJson) return;

        const fullPath = path.join(srcDir, filename);

        if (this.debounceTimers.has(fullPath)) {
          clearTimeout(this.debounceTimers.get(fullPath));
        }

        const timer = setTimeout(() => {
          this.debounceTimers.delete(fullPath);
          this.handleFileChange(srcDir, fullPath);
        }, WATCH_DEBOUNCE_MS);

        this.debounceTimers.set(fullPath, timer);
      });

      console.log(`[FileWatcher] Watching directory: ${srcDir}`);
    } catch (err) {
      console.warn(`[FileWatcher] Could not watch directory ${srcDir}:`, err.message);
    }
  }

  handleFileChange(srcDir, fullPath) {
    const resolved = syncEngine.resolveInstancePathFromFile(srcDir, fullPath);
    if (!resolved) return;

    let exists = fs.existsSync(fullPath);
    let content = '';
    try {
      if (exists) {
        content = fs.readFileSync(fullPath, 'utf8');
      }
    } catch {
      return;
    }

    let event;
    const baseId = Date.now() + Math.random().toString(36).substring(2, 7);

    if (resolved.isGui) {
      let guiTree = null;
      try {
        if (exists && content) guiTree = JSON.parse(content);
      } catch {
        console.warn(`[FileWatcher] Invalid JSON in ${fullPath}`);
        return;
      }
      event = {
        id: baseId,
        type: exists ? 'gui_update' : 'delete',
        path: resolved.path,
        guiTree: guiTree,
        timestamp: Date.now()
      };
      console.log(`[FileWatcher] GUI update: ${resolved.path.join('.')} (${event.type})`);
    } else if (resolved.isLighting) {
      let lightingData = null;
      try {
        if (exists && content) lightingData = JSON.parse(content);
      } catch {
        return;
      }
      event = {
        id: baseId,
        type: 'lighting_update',
        lightingData: lightingData,
        timestamp: Date.now()
      };
      console.log(`[FileWatcher] Lighting settings update`);
    } else if (resolved.isGameSettings) {
      let settingsData = null;
      try {
        if (exists && content) settingsData = JSON.parse(content);
      } catch {
        return;
      }
      event = {
        id: baseId,
        type: 'game_settings_update',
        settingsData: settingsData,
        timestamp: Date.now()
      };
      console.log(`[FileWatcher] Game settings update`);
    } else if (resolved.isModel) {
      let modelData = null;
      try {
        if (exists && content) modelData = JSON.parse(content);
      } catch {
        return;
      }
      event = {
        id: baseId,
        type: exists ? 'model_update' : 'delete',
        path: resolved.path,
        modelData: modelData,
        timestamp: Date.now()
      };
      console.log(`[FileWatcher] Model update: ${resolved.path.join('.')} (${event.type})`);
    } else {
      event = {
        id: baseId,
        type: exists ? 'update' : 'delete',
        path: resolved.path,
        className: resolved.className,
        runContext: resolved.runContext,
        source: content,
        timestamp: Date.now()
      };
      console.log(`[FileWatcher] Script update: ${resolved.path.join('.')} (${event.type})`);
    }

    this.enqueueEvent(event);
  }

  enqueueEvent(event) {
    this.eventQueue.push(event);
    if (this.eventQueue.length > 500) {
      this.eventQueue.shift();
    }

    while (this.longPollListeners.length > 0) {
      const listener = this.longPollListeners.shift();
      listener([event]);
    }
  }

  getPendingEvents() {
    const events = [...this.eventQueue];
    this.eventQueue = [];
    return events;
  }

  waitForEvents(timeoutMs = 15000) {
    if (this.eventQueue.length > 0) {
      return Promise.resolve(this.getPendingEvents());
    }

    return new Promise((resolve) => {
      let timer = null;

      const callback = (events) => {
        if (timer) clearTimeout(timer);
        resolve(events);
      };

      this.longPollListeners.push(callback);

      timer = setTimeout(() => {
        const idx = this.longPollListeners.indexOf(callback);
        if (idx !== -1) {
          this.longPollListeners.splice(idx, 1);
        }
        resolve([]);
      }, timeoutMs);
    });
  }
}

module.exports = new FileWatcher();
