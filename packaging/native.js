(() => {
  let postcardPort;
  window.addEventListener('message', (event) => {
    if (event.data === 'mochitree-postcard-port' && event.ports[0]) postcardPort = event.ports[0];
  });

  window.saveMochiPostcard = (png) => {
    if (window.chrome?.webview) {
      window.chrome.webview.postMessage(png);
      return true;
    }
    if (!postcardPort) return false;
    postcardPort.postMessage(png);
    return true;
  };
})();
