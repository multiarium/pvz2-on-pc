'use strict';

const path = require('path');
const fs = require('fs');
const { app, BrowserWindow, globalShortcut, shell, dialog } = require('electron');

let mainWindow = null;

function openExternalUrl(rawUrl) {
  try {
    const parsed = new URL(rawUrl);
    if (parsed.protocol === 'https:' || parsed.protocol === 'http:') {
      shell.openExternal(parsed.toString()).catch((error) => {
        console.error('Could not open external URL:', error);
      });
    }
  } catch (error) {
    console.warn('Blocked invalid external URL:', rawUrl, error);
  }
}

function createWindow() {
  const gamePage = path.join(__dirname, 'www', 'index.html');
  if (!fs.existsSync(gamePage)) {
    dialog.showErrorBox(
      'PvZ2 Gardendless',
      'Game files were not found. The build must include the www folder from the 0.16.31 game package.'
    );
    app.quit();
    return;
  }

  mainWindow = new BrowserWindow({
    width: 1280,
    height: 720,
    minWidth: 1024,
    minHeight: 640,
    show: false,
    autoHideMenuBar: true,
    backgroundColor: '#101820',
    title: 'PvZ2 Gardendless 0.16.31',
    webPreferences: {
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      backgroundThrottling: false
    }
  });

  mainWindow.removeMenu();
  mainWindow.webContents.setWindowOpenHandler(({ url }) => {
    openExternalUrl(url);
    return { action: 'deny' };
  });

  mainWindow.webContents.on('will-navigate', (event, url) => {
    if (!url.startsWith('file://')) {
      event.preventDefault();
      openExternalUrl(url);
    }
  });

  mainWindow.once('ready-to-show', () => {
    if (mainWindow) mainWindow.show();
  });

  mainWindow.on('closed', () => {
    mainWindow = null;
  });

  mainWindow.loadFile(gamePage).catch((error) => {
    console.error('Could not load the game page:', error);
    dialog.showErrorBox(
      'PvZ2 Gardendless',
      'Could not load the game files:\n' + error.message
    );
  });
}

app.whenReady().then(() => {
  createWindow();

  globalShortcut.register('F11', () => {
    if (mainWindow) mainWindow.setFullScreen(!mainWindow.isFullScreen());
  });

  globalShortcut.register('F4', () => {
    if (mainWindow) mainWindow.setFullScreen(!mainWindow.isFullScreen());
  });

  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });
});

app.on('will-quit', () => {
  globalShortcut.unregisterAll();
});

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit();
});
