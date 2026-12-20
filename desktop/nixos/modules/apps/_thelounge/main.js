// The Lounge in its own window with a tray icon. Closing the window hides it to the
// tray; "Quit" in the tray menu (or Ctrl+Q) exits. `--hidden` starts in the tray.
const { app, BrowserWindow, Tray, Menu, shell, nativeImage, session } = require("electron");
const path = require("path");

const URL = process.env.THELOUNGE_URL;
const icon = nativeImage.createFromPath(path.join(__dirname, "icon.png"));
const iconAlerted = nativeImage.createFromPath(path.join(__dirname, "icon-alerted.png"));

app.setName("thelounge");
app.setPath("userData", path.join(app.getPath("appData"), "thelounge-app"));
app.setDesktopName("thelounge.desktop");

if (!app.requestSingleInstanceLock()) {
  app.quit();
} else {
  let win, tray;
  let quitting = false;

  const show = () => {
    if (win.isMinimized()) win.restore();
    win.show();
    win.focus();
  };
  const toggle = () => (win.isVisible() && win.isFocused() ? win.hide() : show());
  const quit = () => {
    quitting = true;
    app.quit();
  };

  app.on("second-instance", (_e, argv) => win && !argv.includes("--hidden") && show());
  app.on("before-quit", () => (quitting = true));

  app.whenReady().then(() => {
    // Desktop notifications from the web client.
    session.defaultSession.setPermissionRequestHandler((_wc, perm, cb) =>
      cb(["notifications", "clipboard-sanitized-write", "media"].includes(perm)),
    );

    win = new BrowserWindow({
      width: 1200,
      height: 800,
      title: "The Lounge",
      icon,
      show: !process.argv.includes("--hidden"),
      autoHideMenuBar: true,
      webPreferences: { spellcheck: true },
    });
    win.setMenuBarVisibility(false);
    win.loadURL(URL);

    win.on("close", (e) => {
      if (!quitting) {
        e.preventDefault();
        win.hide();
      }
    });
    // Links to other sites open in the default browser.
    win.webContents.setWindowOpenHandler(({ url }) => {
      shell.openExternal(url);
      return { action: "deny" };
    });
    win.webContents.on("will-navigate", (e, url) => {
      if (!url.startsWith(URL)) {
        e.preventDefault();
        shell.openExternal(url);
      }
    });
    win.webContents.on("before-input-event", (e, input) => {
      if (input.type === "keyDown" && input.control && input.key.toLowerCase() === "q") {
        e.preventDefault();
        quit();
      }
    });
    // The Lounge swaps its favicon on a highlight or private message; mirror it in the tray.
    win.webContents.on("page-favicon-updated", (_e, favicons) => {
      tray.setImage(favicons.some((f) => f.includes("alerted")) ? iconAlerted : icon);
    });

    tray = new Tray(icon);
    tray.setToolTip("The Lounge");
    tray.setContextMenu(
      Menu.buildFromTemplate([
        { label: "Show The Lounge", click: show },
        { type: "separator" },
        { label: "Quit", click: quit },
      ]),
    );
    tray.on("click", toggle);
  });
}
