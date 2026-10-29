const path = require('path');
const fs = require('fs');

/**
 * Sanitizes a string to make it safe for filesystem paths across Windows, macOS, and Linux.
 */
function sanitizeName(name) {
  if (!name || typeof name !== 'string') return 'Unnamed';
  // Remove or replace illegal characters: \ / : * ? " < > | and control chars
  let clean = name.replace(/[\\/:*?"<>|\r\n\t]/g, '_').trim();
  // Strip trailing periods or spaces which cause issues on Windows
  clean = clean.replace(/[. ]+$/, '');
  return clean || 'Unnamed';
}

/**
 * Returns the appropriate file extension for a Roblox script instance.
 */
function getScriptExtension(className, runContext) {
  if (className === 'ModuleScript') {
    return '.luau';
  } else if (className === 'LocalScript') {
    return '.client.luau';
  } else if (className === 'Script') {
    if (runContext === 'Client' || runContext === 'client') {
      return '.client.luau';
    } else if (runContext === 'Plugin' || runContext === 'plugin') {
      return '.plugin.luau';
    }
    return '.server.luau';
  }
  return '.luau';
}

/**
 * Parses a filename to determine script type and instance name.
 */
function parseScriptFilename(filename) {
  if (filename.endsWith('.server.luau') || filename.endsWith('.server.lua')) {
    const name = filename.replace(/\.server\.luau?$/, '');
    return { name, className: 'Script', runContext: 'Server' };
  } else if (filename.endsWith('.client.luau') || filename.endsWith('.client.lua')) {
    const name = filename.replace(/\.client\.luau?$/, '');
    return { name, className: 'LocalScript', runContext: 'Client' };
  } else if (filename.endsWith('.plugin.luau') || filename.endsWith('.plugin.lua')) {
    const name = filename.replace(/\.plugin\.luau?$/, '');
    return { name, className: 'Script', runContext: 'Plugin' };
  } else if (filename.endsWith('.luau') || filename.endsWith('.lua')) {
    const name = filename.replace(/\.luau?$/, '');
    return { name, className: 'ModuleScript', runContext: 'Legacy' };
  }
  return null;
}

/**
 * Ensure directory exists synchronously.
 */
function ensureDirSync(dirPath) {
  if (!fs.existsSync(dirPath)) {
    fs.mkdirSync(dirPath, { recursive: true });
  }
}

/**
 * Safely read JSON file with default fallback.
 */
function readJsonSync(filePath, fallback = null) {
  try {
    if (fs.existsSync(filePath)) {
      let data = fs.readFileSync(filePath, 'utf8');
      if (data.charCodeAt(0) === 0xFEFF) {
        data = data.slice(1);
      }
      return JSON.parse(data);
    }
  } catch (err) {
    console.error(`[Utils] Error reading JSON from ${filePath}:`, err.message);
  }
  return fallback;
}

/**
 * Safely write JSON file with pretty formatting.
 */
function writeJsonSync(filePath, data) {
  ensureDirSync(path.dirname(filePath));
  fs.writeFileSync(filePath, JSON.stringify(data, null, 2), 'utf8');
}

module.exports = {
  sanitizeName,
  getScriptExtension,
  parseScriptFilename,
  ensureDirSync,
  readJsonSync,
  writeJsonSync
};
