const path = require('path');
const fs = require('fs');
const { getScriptExtension, parseScriptFilename, ensureDirSync, sanitizeName, writeJsonSync, readJsonSync } = require('./utils');
const { getSettings } = require('./config');

class SyncEngine {
  /**
   * Imports scripts, models, GUIs, Lighting, and Game Settings from Studio into the map's src directory.
   */
  importDataFromStudio(srcDir, payload) {
    ensureDirSync(srcDir);
    const settings = getSettings();
    const scriptList = payload.scripts || [];
    const modelList = payload.models || [];
    const guiList = payload.guis || [];
    const lightingData = payload.lighting || null;
    const worldSettings = payload.worldSettings || null;

    let importedCount = 0;
    let modifiedCount = 0;
    const writtenFiles = new Set();
    const modelMetaMap = {};

    // 1. Duplicate Model Detection
    const modelFrequencies = {};
    for (const m of modelList) {
      const name = m.name || (m.path && m.path[m.path.length - 1]);
      if (name) {
        modelFrequencies[name] = (modelFrequencies[name] || 0) + 1;
      }
    }

    const duplicateWarnings = [];
    const ignoredSet = new Set((settings.ignoredModelNames || []).map(s => s.toLowerCase()));

    for (const [name, count] of Object.entries(modelFrequencies)) {
      if (count >= settings.duplicateThreshold) {
        const isIgnored = ignoredSet.has(name.toLowerCase());
        duplicateWarnings.push({
          name,
          count,
          isIgnored
        });
      }
    }

    // 2. Import Scripts
    for (const item of scriptList) {
      if (!item.path || !Array.isArray(item.path) || item.path.length === 0) continue;

      const pathSegments = item.path.map(seg => sanitizeName(seg));
      const scriptName = pathSegments[pathSegments.length - 1];
      const parentSegments = pathSegments.slice(0, pathSegments.length - 1);

      const parentDir = path.join(srcDir, ...parentSegments);
      ensureDirSync(parentDir);

      const ext = getScriptExtension(item.className, item.runContext);
      let targetFilePath;

      if (item.hasChildren) {
        const scriptFolder = path.join(parentDir, scriptName);
        ensureDirSync(scriptFolder);
        let initName = 'init.server.luau';
        if (item.className === 'ModuleScript') {
          initName = 'init.luau';
        } else if (item.className === 'LocalScript' || item.runContext === 'Client') {
          initName = 'init.client.luau';
        } else if (item.runContext === 'Plugin') {
          initName = 'init.plugin.luau';
        }
        targetFilePath = path.join(scriptFolder, initName);
      } else {
        targetFilePath = path.join(parentDir, `${scriptName}${ext}`);
      }

      const source = item.source || '';
      let shouldWrite = true;
      if (fs.existsSync(targetFilePath)) {
        try {
          const existing = fs.readFileSync(targetFilePath, 'utf8');
          if (existing === source) {
            shouldWrite = false;
          } else {
            modifiedCount++;
          }
        } catch {
          // write
        }
      } else {
        importedCount++;
      }

      if (shouldWrite) {
        fs.writeFileSync(targetFilePath, source, 'utf8');
      }
      writtenFiles.add(path.resolve(targetFilePath));

      if (item.containerTypes && Array.isArray(item.containerTypes)) {
        for (const c of item.containerTypes) {
          modelMetaMap[c.path] = c.className;
        }
      }
    }

    // 3. Import Models
    let importedModelsCount = 0;
    const groupedDuplicates = {};

    if (settings.importModels && modelList.length > 0) {
      for (const m of modelList) {
        if (!m.path || !Array.isArray(m.path) || m.path.length === 0) continue;

        const pathSegments = m.path.map(seg => sanitizeName(seg));
        const modelName = pathSegments[pathSegments.length - 1];
        const isDuplicateHeavy = (modelFrequencies[modelName] || 0) >= settings.duplicateThreshold;
        const isIgnored = ignoredSet.has(modelName.toLowerCase());

        if (isDuplicateHeavy && isIgnored) {
          if (settings.groupDuplicates) {
            if (!groupedDuplicates[modelName]) {
              groupedDuplicates[modelName] = [];
            }
            groupedDuplicates[modelName].push({
              path: m.path.join('/'),
              position: m.position,
              orientation: m.orientation,
              primaryPart: m.primaryPart
            });
          }
          continue;
        }

        const modelFolder = path.join(srcDir, ...pathSegments);
        ensureDirSync(modelFolder);

        if (settings.importModelLocations && (m.position || m.orientation || m.primaryPart)) {
          const modelMetaPath = path.join(modelFolder, 'model.json');
          writeJsonSync(modelMetaPath, {
            className: m.className || 'Model',
            name: modelName,
            position: m.position || [0, 0, 0],
            orientation: m.orientation || [0, 0, 0],
            primaryPart: m.primaryPart || null
          });
          importedModelsCount++;
        }
      }

      if (Object.keys(groupedDuplicates).length > 0) {
        const catalogPath = path.join(srcDir, 'Workspace', '_duplicates_catalog.json');
        writeJsonSync(catalogPath, {
          description: 'Catalog of duplicate models grouped to prevent IDE folder flooding',
          duplicates: groupedDuplicates
        });
      }
    }

    // 4. Import GUI Declarative Trees
    let importedGuisCount = 0;
    if (guiList.length > 0) {
      for (const g of guiList) {
        if (!g.name || !g.tree) continue;
        const guiFolder = path.join(srcDir, 'StarterGui', sanitizeName(g.name));
        ensureDirSync(guiFolder);

        const guiFilePath = path.join(guiFolder, 'gui.json');
        writeJsonSync(guiFilePath, g.tree);
        importedGuisCount++;
        writtenFiles.add(path.resolve(guiFilePath));
      }
    }

    // 5. Import Lighting Settings & Effects
    if (lightingData) {
      const lightingDir = path.join(srcDir, 'Lighting');
      ensureDirSync(lightingDir);
      const lightingPath = path.join(lightingDir, 'lighting.json');
      writeJsonSync(lightingPath, lightingData);
      writtenFiles.add(path.resolve(lightingPath));
    }

    // 6. Import World Settings
    if (worldSettings) {
      const worldPath = path.join(srcDir, 'game_settings.json');
      writeJsonSync(worldPath, worldSettings);
      writtenFiles.add(path.resolve(worldPath));
    }

    // Save structure metadata
    if (Object.keys(modelMetaMap).length > 0) {
      const metaPath = path.join(srcDir, '.structure_meta.json');
      const existingMeta = readJsonSync(metaPath, {});
      const mergedMeta = { ...existingMeta, ...modelMetaMap };
      writeJsonSync(metaPath, mergedMeta);
    }

    return {
      totalProcessed: scriptList.length,
      importedCount,
      modifiedCount,
      importedModelsCount,
      importedGuisCount,
      writtenFilesCount: writtenFiles.size,
      duplicateWarnings
    };
  }

  importScriptsFromStudio(srcDir, scriptList) {
    return this.importDataFromStudio(srcDir, { scripts: scriptList });
  }

  /**
   * Resolves an absolute file path into an instance path or configuration target.
   */
  resolveInstancePathFromFile(srcDir, filePath) {
    const rel = path.relative(srcDir, filePath);
    if (rel.startsWith('..')) return null;

    const parts = rel.split(/[\\/]/);
    const fileName = parts[parts.length - 1];

    if (fileName === 'gui.json') {
      return {
        isGui: true,
        path: parts.slice(0, parts.length - 1)
      };
    }

    if (fileName === 'lighting.json') {
      return {
        isLighting: true,
        path: ['Lighting']
      };
    }

    if (fileName === 'game_settings.json') {
      return {
        isGameSettings: true,
        path: ['Workspace']
      };
    }

    if (fileName === 'model.json') {
      return {
        isModel: true,
        path: parts.slice(0, parts.length - 1)
      };
    }

    if (fileName.startsWith('init.')) {
      const parsed = parseScriptFilename(fileName);
      return {
        path: parts.slice(0, parts.length - 1),
        className: parsed ? parsed.className : 'Script',
        runContext: parsed ? parsed.runContext : 'Server'
      };
    }

    const parsed = parseScriptFilename(fileName);
    if (!parsed) return null;

    const instancePath = [...parts.slice(0, parts.length - 1), parsed.name];
    return {
      path: instancePath,
      className: parsed.className,
      runContext: parsed.runContext
    };
  }
}

module.exports = new SyncEngine();
