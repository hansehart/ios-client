// Logs what the page is told about a touch, and reports the state the tests wait for.
(function () {
  var term = window.probeTerm;
  function post(body) { window.webkit.messageHandlers.probe.postMessage(body); }
  var touches = 0;
  ['touchstart', 'touchmove', 'touchend', 'touchcancel', 'mousedown', 'mouseup', 'click', 'dblclick', 'contextmenu', 'copy', 'focusin', 'focusout'].forEach(function (type) {
    document.addEventListener(type, function (e) {
      var touch = e.changedTouches && e.changedTouches[0];
      post({ log: type + (touch ? ' ' + Math.round(touch.clientX) + ',' + Math.round(touch.clientY) : '') + ' on ' + (e.target.className || e.target.nodeName) });
      if (type === 'touchend' || type === 'touchcancel') post({ touches: String(++touches) });
    }, { capture: true, passive: true });
  });
  function selected() {
    var native = String(document.getSelection());
    return native ? 'native:' + native : (term.getSelection() ? 'xterm:' + term.getSelection() : '');
  }
  function report() {
    var selection = document.getSelection();
    var rects = selection.rangeCount && !selection.isCollapsed ? selection.getRangeAt(0).getClientRects() : [];
    var last = rects[rects.length - 1];
    geometry(last ? [last.right, last.bottom].join(',') : '');
    post({ selection: selected(), log: 'selection ' + JSON.stringify(selected()) });
  }
  document.addEventListener('selectionchange', report);
  term.onSelectionChange(report);
  term.onScroll(viewport);
  term.onRender(viewport);
  function viewport() { post({ viewport: String(term.buffer.active.viewportY) }); }
  function geometry(end) {
    var rect = document.querySelector('.xterm-screen').getBoundingClientRect();
    post({ geometry: [rect.left, rect.top, rect.width / term.cols, rect.height / term.rows, term.rows].join(',') + ';' + end });
  }
  term.onResize(function () { requestAnimationFrame(function () { geometry(''); }); });
  window.probeReady = function () {
    term.write('', function () {
      requestAnimationFrame(function () { geometry(''); viewport(); post({ ready: 'yes', log: 'ready ' + term.cols + 'x' + term.rows + ' ' + navigator.userAgent + ' active ' + document.activeElement.className }); });
    });
  };
})();
