'use strict';

const path = require('path');
const fs = require('fs');
const http = require('http');
const { app, BrowserWindow, globalShortcut, shell, dialog } = require('electron');

const GAME_SERVER_HOST = '127.0.0.1';
const GAME_SERVER_PORT = 43173;
const GAME_ROOT = path.join(__dirname, 'www');

let mainWindow = null;
let gameServer = null;

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.htm': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.xml': 'application/xml; charset=utf-8',
  '.plist': 'application/xml; charset=utf-8',
  '.txt': 'text/plain; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.webp': 'image/webp',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.mp3': 'audio/mpeg',
  '.m4a': 'audio/mp4',
  '.ogg': 'audio/ogg',
  '.wav': 'audio/wav',
  '.mp4': 'video/mp4',
  '.webm': 'video/webm',
  '.wasm': 'application/wasm',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.fnt': 'text/plain; charset=utf-8',
  '.atlas': 'text/plain; charset=utf-8',
  '.bin': 'application/octet-stream',
  '.dat': 'application/octet-stream'
};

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

function startGameServer() {
  return new Promise((resolve, reject) => {
    if (!fs.existsSync(path.join(GAME_ROOT, 'index.html'))) {
      reject(new Error('Game files were not found. The build must include the www folder from the 0.16.31 game package.'));
      return;
    }

    gameServer = http.createServer((request, response) => {
      if (request.method !== 'GET' && request.method !== 'HEAD') {
        response.writeHead(405, { 'Allow': 'GET, HEAD' });
        response.end('Method Not Allowed');
        return;
      }

      let pathname;
      try {
        pathname = decodeURIComponent(new URL(request.url, 'http://' + GAME_SERVER_HOST).pathname);
      } catch (_) {
        response.writeHead(400);
        response.end('Bad Request');
        return;
      }

      if (pathname === '/') pathname = '/index.html';

      const filePath = path.resolve(GAME_ROOT, '.' + pathname);
      const rootPrefix = path.resolve(GAME_ROOT) + path.sep;
      if (!filePath.toLowerCase().startsWith(rootPrefix.toLowerCase())) {
        response.writeHead(403);
        response.end('Forbidden');
        return;
      }

      fs.stat(filePath, (statError, stats) => {
        if (statError || !stats.isFile()) {
          response.writeHead(404);
          response.end('Not Found');
          return;
        }

        const headers = {
          'Content-Type': MIME_TYPES[path.extname(filePath).toLowerCase()] || 'application/octet-stream',
          'Content-Length': stats.size,
          'Accept-Ranges': 'bytes',
          'X-Content-Type-Options': 'nosniff',
          'Cache-Control': 'no-cache'
        };

        let start = 0;
        let end = stats.size - 1;
        let statusCode = 200;

        const rangeHeader = request.headers.range;
        if (rangeHeader && stats.size > 0) {
          const match = /^bytes=(\d*)-(\d*)$/.exec(rangeHeader);
          if (!match) {
            response.writeHead(416, { 'Content-Range': 'bytes */' + stats.size });
            response.end();
            return;
          }

          if (match[1] === '') {
            const suffixLength = Number(match[2]);
            start = Math.max(0, stats.size - suffixLength);
          } else {
            start = Number(match[1]);
            if (match[2] !== '') end = Math.min(end, Number(match[2]));
          }

          if (!Number.isSafeInteger(start) || !Number.isSafeInteger(end) || start > end || start >= stats.size) {
            response.writeHead(416, { 'Content-Range': 'bytes */' + stats.size });
            response.end();
            return;
          }

          statusCode = 206;
          headers['Content-Length'] = end - start + 1;
          headers['Content-Range'] = 'bytes ' + start + '-' + end + '/' + stats.size;
        }

        response.writeHead(statusCode, headers);
        if (request.method === 'HEAD') {
          response.end();
          return;
        }

        const stream = fs.createReadStream(filePath, { start, end });
        stream.on('error', (error) => {
          console.error('Could not read game asset:', filePath, error);
          if (!response.headersSent) response.writeHead(500);
          response.end();
        });
        stream.pipe(response);
      });
    });

    gameServer.once('error', reject);
    gameServer.listen(GAME_SERVER_PORT, GAME_SERVER_HOST, () => {
      gameServer.removeListener('error', reject);
      resolve('http://' + GAME_SERVER_HOST + ':' + GAME_SERVER_PORT + '/');
    });
  });
}

function createWindow(gameUrl) {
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

  const trustedOrigin = 'http://' + GAME_SERVER_HOST + ':' + GAME_SERVER_PORT;
  mainWindow.webContents.on('will-navigate', (event, url) => {
    try {
      if (new URL(url).origin !== trustedOrigin) {
        event.preventDefault();
        openExternalUrl(url);
      }
    } catch (_) {
      event.preventDefault();
    }
  });

  mainWindow.once('ready-to-show', () => {
    if (mainWindow) mainWindow.show();
  });

  mainWindow.on('closed', () => {
    mainWindow = null;
  });

  mainWindow.loadURL(gameUrl).catch((error) => {
    console.error('Could not load the game page:', error);
    dialog.showErrorBox('PvZ2 Gardendless', 'Could not load the game page:\n' + error.message);
  });
}

const hasSingleInstanceLock = app.requestSingleInstanceLock();
if (!hasSingleInstanceLock) {
  app.quit();
} else {
  app.on('second-instance', () => {
    if (mainWindow) {
      if (mainWindow.isMinimized()) mainWindow.restore();
      mainWindow.focus();
    }
  });

  app.whenReady().then(async () => {
    try {
      const gameUrl = await startGameServer();
      createWindow(gameUrl);

      globalShortcut.register('F11', () => {
        if (mainWindow) mainWindow.setFullScreen(!mainWindow.isFullScreen());
      });

      globalShortcut.register('F4', () => {
        if (mainWindow) mainWindow.setFullScreen(!mainWindow.isFullScreen());
      });
    } catch (error) {
      console.error('Could not start Gardendless:', error);
      dialog.showErrorBox('PvZ2 Gardendless', error.message);
      app.quit();
    }
  });

  app.on('will-quit', () => {
    globalShortcut.unregisterAll();
    if (gameServer) {
      gameServer.close();
      gameServer = null;
    }
  });

  app.on('window-all-closed', () => {
    if (process.platform !== 'darwin') app.quit();
  });
}
