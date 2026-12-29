// Starts the app: the copy that came with it, or a newer one fetched since. A newer one that fails to open is dropped,
// so the television can always go back to the copy it was installed with.
(function () {
  var SITE = 'https://xieiyjhwaojchxbamhgd.supabase.co/storage/v1/object/public/app-updates/';
  var newer = function (a, b) { a = a.split('.').map(Number); b = b.split('.').map(Number); for (var i = 0; i < 3; i++) if (a[i] !== b[i]) return a[i] > b[i]; return false; };
  var read = function (k) { try { return localStorage.getItem(k); } catch (_) { return null; } };
  var write = function (k, v) { try { v == null ? localStorage.removeItem(k) : localStorage.setItem(k, v); } catch (_) {} };
  var run = function (code) { var s = document.createElement('script'); s.textContent = code; document.head.appendChild(s); };
  var load = function (done) { var s = document.createElement('script'); s.src = 'app.js'; s.onload = done || null; document.head.appendChild(s); };
  var db = function (done) {
    try {
      var r = indexedDB.open('cinema-code', 1);
      r.onupgradeneeded = function () { r.result.createObjectStore('code'); };
      r.onsuccess = function () { done(r.result); };
      r.onerror = function () { done(null); };
    } catch (_) { done(null); }
  };
  window.AC_READY = function () { write('opening', null); };
  var fetchNew = function (now) {
    var get = function (name, done) { var x = new XMLHttpRequest(); x.open('GET', SITE + name, true); x.timeout = 60000; x.onload = function () { if (x.status === 200) done(x.responseText); }; x.send(); };
    get('latest-tv.json?' + Date.now(), function (t) {
      var n; try { n = JSON.parse(t); } catch (_) { return; }
      if (!/^\d+\.\d+\.\d+$/.test(n.version) || !newer(n.version, now) || read('bad-code') === n.version) return;
      get(n.file, function (code) {
        // Whole and unchanged, or not at all.
        if (window.AC_SHA(code) !== n.sha256) return;
        db(function (d) { if (d) d.transaction('code', 'readwrite').objectStore('code').put({ version: n.version, code: code }, 'app'); });
      });
    });
  };
  window.addEventListener('load', function () {
    var go = function (kept) {
      var use = kept && newer(kept.version, window.AC_SHIPPED) ? kept : null;
      if (use && read('opening') === use.version) { write('bad-code', use.version); use = null; }
      var after = function () { setTimeout(function () { fetchNew(use ? use.version : window.AC_SHIPPED); }, 15000); };
      if (!use) { write('opening', null); return load(after); }
      write('opening', use.version);
      // Signing in for the first time also counts as open.
      setTimeout(function () { write('opening', null); }, 20000);
      run(use.code);
      after();
    };
    db(function (d) {
      if (!d) return go(null);
      var r = d.transaction('code').objectStore('code').get('app');
      r.onsuccess = function () { go(r.result); };
      r.onerror = function () { go(null); };
    });
  });
})();
