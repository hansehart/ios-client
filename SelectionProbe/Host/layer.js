// A bare selectable text layer over the terminal, like the one PDF.js puts over
// its canvas. The page's own long press is kept out by stopping its touches.
(function () {
  var term = window.probeTerm;
  var screen = document.querySelector('.xterm-screen');
  var style = document.createElement('style');
  style.textContent = '.text-layer { position: absolute; inset: 0; z-index: 10; overflow: hidden; color: transparent;' +
    ' white-space: pre; -webkit-user-select: text; user-select: text; -webkit-text-size-adjust: none; }' +
    '.text-layer ::selection { color: transparent; }';
  document.head.appendChild(style);
  var layer = document.createElement('div');
  layer.className = 'text-layer';
  layer.style.fontFamily = term.options.fontFamily;
  layer.style.fontSize = term.options.fontSize + 'px';
  screen.appendChild(layer);

  function selecting() {
    var selection = document.getSelection();
    return selection.rangeCount > 0 && !selection.isCollapsed && layer.contains(selection.anchorNode);
  }

  // The layer keeps the mouse events of a tap: xterm would focus its textarea.
  ['mousedown', 'mouseup', 'click', 'dblclick'].forEach(function (type) {
    layer.addEventListener(type, function (e) { e.stopPropagation(); });
  });
  // A native view owns the keyboard, so nothing on the page may take the focus.
  if (window.probeNativeInput) {
    term.textarea.disabled = true;
    var taps = 0;
    layer.addEventListener('click', function (e) {
      if (window.probeTapOpensKeyboard && !selecting()) window.webkit.messageHandlers.probe.postMessage({ tap: true });
      if (window.probeTripleTapSelectsLine && ++taps === 3) document.getSelection().selectAllChildren(e.target);
    });
  }

  // The system closes the keyboard to select. The grid keeps its size while a
  // finger is down or text is selected, so the rows stay under the selection.
  var touching = false;
  var unfitted = false;
  var fit = FitAddon.FitAddon.prototype.fit;
  FitAddon.FitAddon.prototype.fit = function () {
    if (touching || selecting()) { unfitted = true; return; }
    unfitted = false;
    fit.call(this);
  };
  function refit() {
    if (unfitted && !touching && !selecting()) window.dispatchEvent(new Event('resize'));
  }

  var stale = false;
  function refresh() {
    if (selecting()) { stale = true; return; }
    stale = false;
    var cellHeight = screen.getBoundingClientRect().height / term.rows;
    var cellWidth = screen.getBoundingClientRect().width / term.cols;
    var context = document.createElement('canvas').getContext('2d');
    context.font = getComputedStyle(layer).fontSize + ' ' + getComputedStyle(layer).fontFamily;
    layer.style.letterSpacing = (cellWidth - context.measureText('W').width) + 'px';
    layer.style.lineHeight = cellHeight + 'px';
    while (layer.children.length < term.rows) layer.appendChild(document.createElement('div'));
    while (layer.children.length > term.rows) layer.lastChild.remove();
    for (var i = 0; i < term.rows; i++) {
      var line = term.buffer.active.getLine(term.buffer.active.viewportY + i);
      var text = (line && line.translateToString(true)) || ' ';
      if (layer.children[i].textContent !== text) layer.children[i].textContent = text;
    }
  }
  term.onRender(refresh);

  // Output waits while text is selected.
  var write = window.writeFromHost;
  var held = [];
  window.writeFromHost = function (data) { if (selecting()) held.push(data); else write(data); };
  document.addEventListener('selectionchange', function () {
    if (selecting()) return;
    held.splice(0).forEach(write);
    if (stale) refresh();
    // Where the keyboard was open it comes back, and the grid fits as before.
    if (unfitted && window.probeTapOpensKeyboard) window.webkit.messageHandlers.probe.postMessage({ tap: true });
    else refit();
  });

  // One finger scrolls until the system starts to select. Replaces the page's handler.
  var gesture = null;
  var startX = 0, startY = 0, lastY = 0, carry = 0;
  screen.addEventListener('touchstart', function (e) {
    e.stopPropagation();
    touching = true;
    gesture = e.touches.length === 1 && !selecting() ? 'pending' : null;
    startX = e.touches[0].clientX;
    startY = lastY = e.touches[0].clientY;
    carry = 0;
  }, { passive: true });
  screen.addEventListener('touchmove', function (e) {
    e.stopPropagation();
    if (selecting()) gesture = null;
    if (!gesture) return;
    var touch = e.touches[0];
    if (gesture === 'pending') {
      if (Math.max(Math.abs(touch.clientX - startX), Math.abs(touch.clientY - startY)) < 12) return;
      gesture = 'scrolling';
      lastY = touch.clientY;
    }
    carry += lastY - touch.clientY;
    lastY = touch.clientY;
    var cell = screen.getBoundingClientRect().height / term.rows;
    var lines = Math.trunc(carry / cell);
    carry -= lines * cell;
    if (term.buffer.active.type === 'normal' && term.modes.mouseTrackingMode === 'none') term.scrollLines(lines);
    else for (var i = 0; i < Math.abs(lines); i++) {
      screen.dispatchEvent(new WheelEvent('wheel', { deltaY: Math.sign(lines), deltaMode: 1, clientX: touch.clientX, clientY: touch.clientY, bubbles: true, cancelable: true }));
    }
    e.preventDefault();
  }, { passive: false });
  ['touchend', 'touchcancel'].forEach(function (type) {
    screen.addEventListener(type, function (e) {
      e.stopPropagation();
      gesture = null;
      touching = e.touches.length > 0;
      refit();
    });
  });
  refresh();
})();
