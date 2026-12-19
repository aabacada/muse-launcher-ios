(function(){
  'use strict';
  if (window.MusePluginHost && window.MusePluginHost.__version === '1.1-host') return;
  var ctx = __safeCtx__;
  var pending = Object.create(null);
  var listeners = Object.create(null);
  var seq = 1;
  var ttsCallbacks = Object.create(null);
  var sttCallback = null;

  function nativeBridge() { return window.__MuseHostNative || null; }
  function emitEvent(name, detail) {
    var list = listeners[name];
    if (list) {
      for (var i = 0; i < list.length; i++) {
        try { list[i](detail); } catch (e) {}
      }
    }
  }

  window.__MuseHostReceive = function(rawJson) {
    var msg;
    try { msg = typeof rawJson === 'string' ? JSON.parse(rawJson) : rawJson; } catch (e) { return; }
    if (!msg || !msg.event) return;
    var ev = msg.event;
    if (ev === 'contextChanged' && msg.context) {
      ctx = msg.context;
      emitEvent('contextChanged', ctx);
      return;
    }
    if (ev === 'fuelDelta') {
      var p = pending[msg.requestId];
      if (p && typeof p.onChunk === 'function') { try { p.onChunk(msg.text || ''); } catch (e) {} }
      emitEvent('fuelDelta', msg);
      return;
    }
    if (ev === 'fuelDone') {
      var p2 = pending[msg.requestId];
      if (p2) {
        delete pending[msg.requestId];
        p2.resolve({ text: msg.text || '', fuelMode: msg.fuelMode || 'live', durationMs: msg.durationMs || 0, truncated: !!msg.truncated });
      }
      emitEvent('fuelDone', msg);
      return;
    }
    if (ev === 'fuelError') {
      var p3 = pending[msg.requestId];
      if (p3) {
        delete pending[msg.requestId];
        var err = new Error(msg.message || msg.code || 'Muse fuel error');
        err.code = msg.code || 'FUEL_ERROR';
        p3.reject(err);
      }
      emitEvent('fuelError', msg);
      return;
    }
    if (ev === 'ttsStart' || ev === 'ttsEnd' || ev === 'ttsError') {
      var tc = ttsCallbacks[msg.utteranceId];
      if (tc) {
        if (ev === 'ttsStart' && tc.onStart) try { tc.onStart(msg); } catch (e) {}
        if (ev === 'ttsEnd') { delete ttsCallbacks[msg.utteranceId]; if (tc.onEnd) try { tc.onEnd(msg); } catch (e) {} }
        if (ev === 'ttsError') { delete ttsCallbacks[msg.utteranceId]; if (tc.onError) try { tc.onError(msg); } catch (e) {} }
      }
      emitEvent(ev, msg);
      return;
    }
    if (ev === 'sttPartial' || ev === 'sttResult' || ev === 'sttError' || ev === 'sttEnd') {
      if (sttCallback) {
        if (ev === 'sttPartial' && sttCallback.onPartial) try { sttCallback.onPartial(msg.text || ''); } catch (e) {}
        if (ev === 'sttResult' && sttCallback.onResult) try { sttCallback.onResult(msg.text || ''); } catch (e) {}
        if (ev === 'sttError' && sttCallback.onError) try { sttCallback.onError(msg.code || 'STT_ERROR', msg.message || ''); } catch (e) {}
        if (ev === 'sttEnd') { var sc = sttCallback; sttCallback = null; if (sc.onEnd) try { sc.onEnd(); } catch (e) {} }
      }
      emitEvent(ev, msg);
      return;
    }
    emitEvent(ev, msg);
  };

  var host = {
    __version: '1.1-host',
    bridgeVersion: 1,
    platform: 'android',
    getContext: function() {
      var nb = nativeBridge();
      if (nb && typeof nb.getContextJson === 'function') {
        try { ctx = JSON.parse(nb.getContextJson()); } catch (e) {}
      }
      return ctx;
    },
    startSession: function(opts) {
      opts = opts || {};
      var nb = nativeBridge();
      if (nb && typeof nb.startSession === 'function') {
        try {
          var res = JSON.parse(nb.startSession(JSON.stringify(opts)));
          return Promise.resolve(res);
        } catch (e) { return Promise.reject(e); }
      }
      return Promise.resolve({ ok: true, fuelMode: 'demo' });
    },
    sendTurn: function(prompt, opts) {
      opts = opts || {};
      var nb = nativeBridge();
      if (!nb || typeof nb.sendTurn !== 'function') {
        return Promise.reject(new Error('Native host bridge unavailable'));
      }
      var reqId = 'req_' + (seq++) + '_' + Date.now();
      return new Promise(function(resolve, reject) {
        pending[reqId] = { resolve: resolve, reject: reject, onChunk: opts.onChunk || null };
        try {
          if (typeof nb.sendTurnWithMarker === 'function') {
            nb.sendTurnWithMarker(reqId, String(prompt || ''), !!opts.newChat, String(opts.stopMarker || ''));
          } else {
            nb.sendTurn(reqId, String(prompt || ''), !!opts.newChat);
          }
        } catch (e) {
          delete pending[reqId];
          reject(e);
        }
      });
    },
    cancelTurn: function() {
      var nb = nativeBridge();
      if (nb && typeof nb.cancelTurn === 'function') nb.cancelTurn();
      Object.keys(pending).forEach(function(k){
        var p = pending[k]; delete pending[k];
        var err = new Error('Cancelled'); err.code = 'CANCELLED'; p.reject(err);
      });
    },
    peekMuseChat: function() { var nb = nativeBridge(); if (nb && nb.peekMuseChat) nb.peekMuseChat(); },
    openFuelPicker: function() { var nb = nativeBridge(); if (nb && nb.openFuelPicker) nb.openFuelPicker(); },
    close: function() { var nb = nativeBridge(); if (nb && nb.closePlugin) nb.closePlugin(); },
    storage: {
      get: function(key) { var nb = nativeBridge(); return nb && nb.storageGet ? nb.storageGet(String(key)) : null; },
      set: function(key, val) { var nb = nativeBridge(); return !!(nb && nb.storageSet && nb.storageSet(String(key), val == null ? null : String(val))); },
      remove: function(key) { var nb = nativeBridge(); return !!(nb && nb.storageRemove && nb.storageRemove(String(key))); },
      clear: function() { var nb = nativeBridge(); return !!(nb && nb.storageClear && nb.storageClear()); }
    },
    tts: {
      isAvailable: function() { var nb = nativeBridge(); return !!(nb && nb.ttsIsAvailable && nb.ttsIsAvailable()); },
      listVoices: function() {
        var nb = nativeBridge();
        if (!nb || !nb.ttsListVoicesJson) return [];
        try { return JSON.parse(nb.ttsListVoicesJson()) || []; } catch (e) { return []; }
      },
      speak: function(text, opts) {
        opts = opts || {};
        var nb = nativeBridge();
        if (!nb || !nb.ttsSpeak) return false;
        var uid = 'utt_' + (seq++) + '_' + Date.now();
        ttsCallbacks[uid] = { onStart: opts.onStart, onEnd: opts.onEnd, onError: opts.onError };
        var ok = nb.ttsSpeak(uid, String(text || ''), JSON.stringify({
          voiceName: opts.voiceName || '',
          pitch: typeof opts.pitch === 'number' ? opts.pitch : 1.0,
          rate: typeof opts.rate === 'number' ? opts.rate : 1.0,
          mimicGlitch: !!opts.mimicGlitch,
          gender: opts.gender || ''
        }));
        if (!ok) delete ttsCallbacks[uid];
        return !!ok;
      },
      stop: function() {
        ttsCallbacks = Object.create(null);
        var nb = nativeBridge();
        if (nb && nb.ttsStop) nb.ttsStop();
      }
    },
    stt: {
      isAvailable: function() { var nb = nativeBridge(); return !!(nb && nb.sttIsAvailable && nb.sttIsAvailable()); },
      start: function(opts) {
        opts = opts || {};
        var nb = nativeBridge();
        if (!nb || !nb.sttStart) return false;
        sttCallback = { onPartial: opts.onPartial, onResult: opts.onResult, onError: opts.onError, onEnd: opts.onEnd };
        return !!nb.sttStart(String(opts.lang || 'zh-CN'));
      },
      stop: function() {
        var nb = nativeBridge();
        if (nb && nb.sttStop) nb.sttStop();
      }
    },
    on: function(ev, fn) {
      if (!ev || typeof fn !== 'function') return;
      if (!listeners[ev]) listeners[ev] = [];
      listeners[ev].push(fn);
    },
    off: function(ev, fn) {
      var list = listeners[ev]; if (!list) return;
      listeners[ev] = list.filter(function(x){ return x !== fn; });
    }
  };
  window.MusePluginHost = host;
  try { window.dispatchEvent(new CustomEvent('muse-plugin-host-ready', { detail: ctx })); } catch (e) {}
})();
