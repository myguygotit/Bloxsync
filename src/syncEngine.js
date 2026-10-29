const path = require('path');
const fs = require('fs');
const { getScriptExtension, parseScriptFilename, ensureDirSync, sanitizeName, writeJsonSync, readJsonSync } = require('./utils');
const { getSettings } = require('./config');

class SyncEngine {
  /**
   * Imports scripts, models, GUIs, Lighting, and Game Settings from Studio directly into the map directory.
   */
  importDataFromStudio(mapDir, payload) {
    ensureDirSync(mapDir);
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

    // 2. Import Scripts directly into mapDir/<Service>/...
    for (const item of scriptList) {
      if (!item.path || !Array.isArray(item.path) || item.path.length === 0) continue;

      const pathSegments = item.path.map(seg => sanitizeName(seg));
      const scriptName = pathSegments[pathSegments.length - 1];
      const parentSegments = pathSegments.slice(0, pathSegments.length - 1);

      const parentDir = path.join(mapDir, ...parentSegments);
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

    // 3. Import Models directly into mapDir/Workspace/...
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

        const modelFolder = path.join(mapDir, ...pathSegments);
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
        const catalogPath = path.join(mapDir, 'Workspace', '_duplicates_catalog.json');
        writeJsonSync(catalogPath, {
          description: 'Catalog of duplicate models grouped to prevent IDE folder flooding',
          duplicates: groupedDuplicates
        });
      }
    }

    // 4. Import GUI Declarative Trees directly into mapDir/StarterGui/<GuiName>/gui.json
    let importedGuisCount = 0;
    if (guiList.length > 0) {
      for (const g of guiList) {
        if (!g.name || !g.tree) continue;
        const guiFolder = path.join(mapDir, 'StarterGui', sanitizeName(g.name));
        ensureDirSync(guiFolder);

        const guiFilePath = path.join(guiFolder, 'gui.json');
        writeJsonSync(guiFilePath, g.tree);
        importedGuisCount++;
        writtenFiles.add(path.resolve(guiFilePath));
      }
    }

    // 5. Import Lighting Settings directly into mapDir/Lighting/lighting.json
    if (lightingData) {
      const lightingDir = path.join(mapDir, 'Lighting');
      ensureDirSync(lightingDir);
      const lightingPath = path.join(lightingDir, 'lighting.json');
      writeJsonSync(lightingPath, lightingData);
      writtenFiles.add(path.resolve(lightingPath));
    }

    // 6. Import World Settings directly into mapDir/game_settings.json
    if (worldSettings) {
      const worldPath = path.join(mapDir, 'game_settings.json');
      writeJsonSync(worldPath, worldSettings);
      writtenFiles.add(path.resolve(worldPath));
    }

    // Save structure metadata
    if (Object.keys(modelMetaMap).length > 0) {
      const metaPath = path.join(mapDir, '.structure_meta.json');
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

  importScriptsFromStudio(mapDir, scriptList) {
    return this.importDataFromStudio(mapDir, { scripts: scriptList });
  }

  /**
   * Reads all script and model files from the map directory.
   */
  exportScriptsToStudio(mapDir) {
    if (!fs.existsSync(mapDir)) return { scripts: [], models: [], structureMeta: {} };

    const scriptResults = [];
    const modelResults = [];
    const metaPath = path.join(mapDir, '.structure_meta.json');
    const structureMeta = readJsonSync(metaPath, {});

    function scan(dir, relativePath = []) {
      const entries = fs.readdirSync(dir, { withFileTypes: true });

      for (const entry of entries) {
        if (entry.name.startsWith('.')) continue;
        if (entry.name === 'map_info.json' || entry.name === '_duplicates_catalog.json') continue;

        const fullPath = path.join(dir, entry.name);

        if (entry.isDirectory()) {
          const modelFile = path.join(fullPath, 'model.json');
          if (fs.existsSync(modelFile)) {
            const modelData = readJsonSync(modelFile, null);
            if (modelData) {
              modelResults.push({
                path: [...relativePath, entry.name],
                className: modelData.className || 'Model',
                position: modelData.position,
                orientation: modelData.orientation,
                primaryPart: modelData.primaryPart
              });
            }
          }

          const initEntries = fs.readdirSync(fullPath);
          const initFile = initEntries.find(name => /^init\.(server\.|client\.|plugin\.)?luau?$/.test(name));

          if (initFile) {
            const parsed = parseScriptFilename(initFile);
            if (parsed) {
              const source = fs.readFileSync(path.join(fullPath, initFile), 'utf8');
              scriptResults.push({
                path: [...relativePath, entry.name],
                className: parsed.className,
                runContext: parsed.runContext,
                hasChildren: true,
                source
              });
            }
          }

          scan(fullPath, [...relativePath, entry.name]);
        } else if (entry.isFile()) {
          if (entry.name.startsWith('init.') || entry.name === 'model.json' || entry.name === 'gui.json' || entry.name === 'lighting.json' || entry.name === 'game_settings.json') {
            continue;
          }

          const parsed = parseScriptFilename(entry.name);
          if (parsed) {
            const source = fs.readFileSync(fullPath, 'utf8');
            scriptResults.push({
              path: [...relativePath, parsed.name],
              className: parsed.className,
              runContext: parsed.runContext,
              hasChildren: false,
              source
            });
          }
        }
      }
    }

    scan(mapDir, []);
    return {
      scripts: scriptResults,
      models: modelResults,
      structureMeta
    };
  }

  /**
   * Resolves an absolute file path into an instance path or configuration target.
   */
  resolveInstancePathFromFile(mapDir, filePath) {
    const rel = path.relative(mapDir, filePath);
    if (rel.startsWith('..')) return null;

    const parts = rel.split(/[\\/]/);
    const fileName = parts[parts.length - 1];

    if (fileName === 'map_info.json' || fileName === '_duplicates_catalog.json' || fileName === '.structure_meta.json') {
      return null;
    }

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

  /**
   * Renames or moves a script, model, GUI, or folder in the IDE when renamed in Studio.
   */
  renameInstanceInIDE(mapDir, oldPathArray, newPathArray) {
    if (!mapDir || !oldPathArray || !newPathArray || !Array.isArray(oldPathArray) || !Array.isArray(newPathArray)) {
      return { success: false, reason: 'Invalid path arguments' };
    }

    const oldSegments = oldPathArray.map(seg => sanitizeName(seg));
    const newSegments = newPathArray.map(seg => sanitizeName(seg));

    const oldName = oldSegments[oldSegments.length - 1];
    const newName = newSegments[newSegments.length - 1];

    const oldParentSegments = oldSegments.slice(0, oldSegments.length - 1);
    const newParentSegments = newSegments.slice(0, newSegments.length - 1);

    const oldParentDir = path.join(mapDir, ...oldParentSegments);
    const newParentDir = path.join(mapDir, ...newParentSegments);
    ensureDirSync(newParentDir);

    let renamed = false;
    const renamedPaths = [];

    const scriptExtensions = [
      '.server.luau',
      '.client.luau',
      '.luau',
      '.plugin.luau',
      '.server.lua',
      '.client.lua',
      '.lua'
    ];

    // 1. Rename any matching script files
    for (const ext of scriptExtensions) {
      const oldFile = path.join(oldParentDir, `${oldName}${ext}`);
      const newFile = path.join(newParentDir, `${newName}${ext}`);

      if (fs.existsSync(oldFile)) {
        try {
          fs.renameSync(oldFile, newFile);
          renamed = true;
          renamedPaths.push({ from: oldFile, to: newFile });
          console.log(`[SyncEngine] Renamed script file in IDE: ${oldFile} -> ${newFile}`);
        } catch (e) {
          console.warn(`[SyncEngine] Could not rename ${oldFile} to ${newFile}:`, e.message);
        }
      }
    }

    // 2. Rename directory if one exists (folder, init script folder, GUI, or model)
    const oldFolder = path.join(oldParentDir, oldName);
    const newFolder = path.join(newParentDir, newName);

    if (fs.existsSync(oldFolder)) {
      try {
        const stat = fs.statSync(oldFolder);
        if (stat.isDirectory()) {
          fs.renameSync(oldFolder, newFolder);
          renamed = true;
          renamedPaths.push({ from: oldFolder, to: newFolder });
          console.log(`[SyncEngine] Renamed directory in IDE: ${oldFolder} -> ${newFolder}`);
        }
      } catch (e) {
        console.warn(`[SyncEngine] Could not rename folder ${oldFolder} to ${newFolder}:`, e.message);
      }
    }

    return { success: renamed, renamedPaths };
  }

  /**
   * Deletes a script, folder, model, or GUI file in the IDE when deleted in Studio.
   */
  deleteInstanceFromIDE(mapDir, pathArray) {
    if (!mapDir || !pathArray || !Array.isArray(pathArray) || pathArray.length === 0) {
      return { success: false, reason: 'Invalid arguments' };
    }

    const pathSegments = pathArray.map(seg => sanitizeName(seg));
    const instanceName = pathSegments[pathSegments.length - 1];
    const parentSegments = pathSegments.slice(0, pathSegments.length - 1);
    const parentDir = path.join(mapDir, ...parentSegments);

    let deleted = false;
    const deletedPaths = [];

    // 1. Check possible script extensions
    const scriptExtensions = [
      '.server.luau',
      '.client.luau',
      '.luau',
      '.plugin.luau',
      '.server.lua',
      '.client.lua',
      '.lua'
    ];

    for (const ext of scriptExtensions) {
      const candidate = path.join(parentDir, `${instanceName}${ext}`);
      if (fs.existsSync(candidate)) {
        try {
          fs.unlinkSync(candidate);
          deleted = true;
          deletedPaths.push(candidate);
          console.log(`[SyncEngine] Deleted script file: ${candidate}`);
        } catch (e) {
          console.warn(`[SyncEngine] Could not delete ${candidate}:`, e.message);
        }
      }
    }

    // 2. Check folder candidate (e.g. init script folder, GUI folder, or Model folder)
    const folderCandidate = path.join(parentDir, instanceName);
    if (fs.existsSync(folderCandidate)) {
      try {
        const stat = fs.statSync(folderCandidate);
        if (stat.isDirectory()) {
          fs.rmSync(folderCandidate, { recursive: true, force: true });
          deleted = true;
          deletedPaths.push(folderCandidate);
          console.log(`[SyncEngine] Deleted folder: ${folderCandidate}`);
        }
      } catch (e) {
        console.warn(`[SyncEngine] Could not delete folder ${folderCandidate}:`, e.message);
      }
    }

    return { success: deleted, deletedPaths };
  }

  /**
   * Updates or creates a single script file in the IDE when edited in Studio.
   */
  updateScriptFromStudio(mapDir, item) {
    if (!item.path || !Array.isArray(item.path) || item.path.length === 0) {
      return { success: false, reason: 'Invalid script path' };
    }

    const pathSegments = item.path.map(seg => sanitizeName(seg));
    const scriptName = pathSegments[pathSegments.length - 1];
    const parentSegments = pathSegments.slice(0, pathSegments.length - 1);
    const parentDir = path.join(mapDir, ...parentSegments);
    ensureDirSync(parentDir);

    const ext = getScriptExtension(item.className, item.runContext);
    let targetFilePath;

    // Check if it already exists as an init folder
    const scriptFolder = path.join(parentDir, scriptName);
    if (fs.existsSync(scriptFolder) && fs.statSync(scriptFolder).isDirectory()) {
      let initName = 'init.server.luau';
      if (item.className === 'ModuleScript') initName = 'init.luau';
      else if (item.className === 'LocalScript' || item.runContext === 'Client') initName = 'init.client.luau';
      else if (item.runContext === 'Plugin') initName = 'init.plugin.luau';
      targetFilePath = path.join(scriptFolder, initName);
    } else {
      targetFilePath = path.join(parentDir, `${scriptName}${ext}`);
    }

    fs.writeFileSync(targetFilePath, item.source || '', 'utf8');
    console.log(`[SyncEngine] Updated script in IDE from Studio: ${targetFilePath}`);
    return { success: true, filePath: targetFilePath };
  }
}

module.exports = new SyncEngine();
