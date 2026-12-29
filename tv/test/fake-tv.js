// Stands for the television's player, as strict as Samsung's notes say it is: a call in the wrong state throws.
window.AVCALLS = []; window.AVWRONG = [];
window.webapis = { appcommon: { AppCommonScreenSaverState: { SCREEN_SAVER_OFF: 0 }, setScreenSaver() {} }, avplay: (() => {
  let state = 'NONE', L = {}, pos = 0, len = 600000, timer = 0, seeking = false, live = false, run = 0, bad = false;
  const need = (name, ...ok) => { window.AVCALLS.push(name); if (seeking && !['stop', 'close'].includes(name)) { window.AVWRONG.push(name + ' while seeking'); throw { name: 'InvalidStateError' }; } if (!ok.includes(state)) { window.AVWRONG.push(name + ' in ' + state); throw { name: 'InvalidStateError' }; } };
  const tick = () => { clearInterval(timer); timer = setInterval(() => { if (state === 'PLAYING' && !seeking) { pos += 500; if (!live && pos >= len) { pos = len; state = 'IDLE_END'; clearInterval(timer); L.onstreamcompleted && L.onstreamcompleted(); } else L.oncurrentplaytime && L.oncurrentplaytime(pos); } }, 500); };
  return {
    open(u) { need('open', 'NONE', 'IDLE'); run++; state = 'IDLE'; pos = 0; seeking = false; live = u.includes('/live/'); bad = window.AVBAD && window.AVBAD(u); window.AVURL = u.split('/').pop(); },
    setListener(l) { need('setListener', 'NONE', 'IDLE', 'READY', 'PLAYING', 'PAUSED'); L = l; },
    setStreamingProperty() { need('setStreamingProperty', 'IDLE'); }, setTimeoutForBuffering() { need('setTimeoutForBuffering', 'IDLE', 'READY', 'PLAYING', 'PAUSED'); }, setBufferingParam() { need('setBufferingParam', 'IDLE'); },
    setDisplayRect(...r) { need('setDisplayRect', 'IDLE', 'READY', 'PLAYING', 'PAUSED'); window.AVRECT = r.join(); }, setDisplayMethod(m) { need('setDisplayMethod', 'IDLE', 'READY', 'PLAYING', 'PAUSED'); window.AVFIT = m; },
    prepareAsync(y, n) { need('prepareAsync', 'IDLE'); const r = run; setTimeout(() => { if (r !== run || state !== 'IDLE') return; if (bad) { n({ name: 'PLAYER_ERROR_NOT_SUPPORTED_FILE' }); } else { state = 'READY'; y(); } }, 300); },
    play() { need('play', 'READY', 'PLAYING', 'PAUSED'); state = 'PLAYING'; tick(); }, pause() { need('pause', 'PLAYING', 'PAUSED'); state = 'PAUSED'; },
    stop() { window.AVCALLS.push('stop'); if (state !== 'NONE') state = 'IDLE'; clearInterval(timer); seeking = false; }, close() { window.AVCALLS.push('close'); state = 'NONE'; run++; clearInterval(timer); },
    seekTo(ms, y) { need('seekTo', 'IDLE', 'READY', 'PLAYING', 'PAUSED'); if (ms < 0 || ms !== Math.round(ms)) window.AVWRONG.push('seekTo ' + ms); seeking = true; const r = run; setTimeout(() => { if (r !== run) return; seeking = false; pos = ms; y && y(); }, 700); },
    getDuration() { need('getDuration', 'READY', 'PLAYING', 'PAUSED'); return live ? 0 : len; }, getCurrentTime: () => pos,
    getTotalTrackInfo() { need('getTotalTrackInfo', 'READY', 'PLAYING', 'PAUSED'); return [{ index: 0, type: 'VIDEO', extra_info: '{"Width":"1920"}' }, { index: 1, type: 'AUDIO', extra_info: '{"language":"eng","fourCC":"DTS"}' }, { index: 2, type: 'AUDIO', extra_info: '{"language":"eng","fourCC":"AC-3"}' }, { index: 3, type: 'TEXT', extra_info: '{"track_lang":"ara","fourCC":"TX3G"}' }]; },
    getCurrentStreamInfo() { need('getCurrentStreamInfo', 'READY', 'PLAYING', 'PAUSED'); return [{ index: 1, type: 'AUDIO' }]; },
    setSelectTrack(t, i) { need('setSelectTrack', 'PLAYING', ...(t === 'TEXT' ? ['PAUSED'] : [])); (window.AVPICK = window.AVPICK || []).push(t + i); }, setSilentSubtitle(v) { need('setSilentSubtitle', 'IDLE', 'READY', 'PLAYING', 'PAUSED'); window.AVSILENT = v; },
    suspend() { need('suspend', 'READY', 'PLAYING', 'PAUSED'); state = 'NONE2'; clearInterval(timer); }, restore() { need('restore', 'NONE2', 'PLAYING', 'PAUSED'); state = 'PLAYING'; tick(); },
    get state() { return state; }, get pos() { return pos; },
  };
})() };
window.tizen = { tvinputdevice: { registerKey(k) { (window.KEYS = window.KEYS || []).push(k); } }, application: { getCurrentApplication: () => ({ exit() { window.LEFT = true; } }) } };
