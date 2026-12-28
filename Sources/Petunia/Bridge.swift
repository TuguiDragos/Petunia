/// The code that runs inside the page of YouTube Music. Playback uses features that every browser has. The catalog, Up Next and the likes depend on how
/// the page is built, and can break when YouTube changes it. Ads are left alone.
enum Bridge {
    static let script = #"""
    (() => {
      if (location.hostname !== 'music.youtube.com' || window.__petunia) return;
      const $ = (s, r = document) => r.querySelector(s);
      const ms = navigator.mediaSession, handlers = {};
      const original = ms.setActionHandler.bind(ms);
      // Media keys and headphones go through Petunia, so they follow the same rule as its buttons.
      const skips = { nexttrack: 1, previoustrack: -1 };
      let rested = 0;   // when you last paused
      ms.setActionHandler = (action, fn) => {
        handlers[action] = fn && action === 'pause' ? (...a) => { rested = performance.now(); return fn(...a); } : fn;
        return original(action, fn && skips[action] ? () => post({ kind: 'skip', way: skips[action] }) : handlers[action]);
      };

      const video = () => $('ytmusic-player video') || $('video');
      const api = () => $('#movie_player');
      // Between two ads, YouTube says for a moment that there is none. After “2 of 2” there is nothing to wait for.
      let lastAd = -1e9, asking = 0, more = true;
      const isAd = () => {
        const n = performance.now(), gap = more || videoMode ? 180 : 30;   // over a clip, the words fade before the card moves
        if (api()?.classList.contains('ad-showing')) { lastAd = n; return true; }
        if (n - lastAd > gap) return false;
        asking ||= setTimeout(() => { asking = 0; send(); }, gap + 10);
        return true;
      };
      const post = m => window.webkit.messageHandlers.petunia.postMessage(m);

      // Many clips have black bars. The app finds them, and the page places the clip so that they fall outside the frame.
      const EDGE = 0.008;
      const cuts = {};
      const inner = v => {
        const [down, across] = isAd() ? [0, 0] : cuts[api()?.getVideoData?.()?.video_id] ?? [0, 0], x = (across + EDGE) * v.videoWidth, y = (down + EDGE) * v.videoHeight;
        return [x, y, v.videoWidth - 2 * x, v.videoHeight - 2 * y];
      };
      const shape = v => { const [, , w, h] = inner(v); return w / h; };
      const paint = (canvas, v, width) => {
        canvas.width = width; canvas.height = Math.round(width / shape(v));
        canvas.getContext('2d').drawImage(v, ...inner(v), 0, 0, canvas.width, canvas.height);
      };
      const fit = () => {
        const v = video(); if (!v?.videoWidth) return;
        const [x, y, w, h] = inner(v), scale = Math.max(innerWidth / w, innerHeight / h), root = document.documentElement.style, px = n => n.toFixed(2) + 'px';
        root.setProperty('--clip-w', px(v.videoWidth * scale)); root.setProperty('--clip-h', px(v.videoHeight * scale));
        root.setProperty('--clip-x', px((innerWidth - w * scale) / 2 - x * scale)); root.setProperty('--clip-y', px((innerHeight - h * scale) / 2 - y * scale));
      };
      addEventListener('resize', fit); document.addEventListener('resize', fit, true); document.addEventListener('loadedmetadata', fit, true);

      // For the light around the clip: the picture made very small, ten times a second. The graphics card does most of the work.
      const shot = document.createElement('canvas'), middle = document.createElement('canvas'), eye = document.createElement('canvas');
      middle.width = 384; middle.height = 216; eye.width = 32; eye.height = 18;
      const tiny = eye.getContext('2d', { willReadFrequently: true });
      tiny.imageSmoothingQuality = 'high';
      let lit = false, ticking = 0, seen = 0;
      const glance = () => {
        const v = video(), n = performance.now();
        if (n - seen < 95 || !v?.videoWidth || v.readyState < 2 || isAd()) return;
        seen = n;
        paint(shot, v, 960);
        middle.getContext('2d').drawImage(shot, 0, 0, 384, 216);
        tiny.drawImage(middle, 0, 0, 32, 18);
        post({ kind: 'light', points: btoa(String.fromCharCode(...tiny.getImageData(0, 0, 32, 18).data)) });
      };
      // Uses a clock. Following every frame would use much more memory in 4K.
      const follow = () => {
        if (!lit || ticking) return;
        glance();
        ticking = setInterval(() => { if (lit && video()?.paused === false) return glance(); clearInterval(ticking); ticking = 0; }, 100);
      };

      // YouTube Music has two versions of its page, with different players.
      const BAR = '[slot="player-bar"]';
      const likeBox = () => $(BAR + ' ytmusic-like-button-renderer') ?? $('ytmusic-player-page ytmusic-like-button-renderer');
      const control = (old, name) => $(`ytmusic-player-bar .${old} button`) ?? $(`ytmusic-player-bar .${old}`) ?? $(`[class*="${name}Button"] button`);
      // NONE, ALL or ONE.
      const repeating = () => queue()?.repeatMode ?? $('ytmusic-player-bar')?.getAttribute('repeat-mode') ?? 'NONE';

      // Clips show only in Video. Ads always show, in their own card.
      let videoMode = false, card = false, leaving = 0;
      const look = ad => {
        const c = document.documentElement.classList;
        if (card && !ad) {
          if (!leaving) { freeze(); c.add('petunia-over'); leaving = setTimeout(cleared, 1200); hand(kept && videoMode ? still : null); }
          return;
        }
        const comes = ad && (!card || leaving);
        if (leaving) { clearTimeout(leaving); leaving = 0; c.remove('petunia-over'); }
        card = ad; c.toggle('petunia-ad', ad); c.toggle('petunia-video', videoMode || ad);
        if (comes) { if (staying) fade(); hand(videoMode && (staying || performance.now() - seen < 3000) ? shot : null); if (!behind.width) canvases(true); place(); cancelAnimationFrame(guarding); guard(); }
      };
      // Sends the last picture to the app, which moves it while the page changes its size.
      const hand = c => post({ kind: 'still', jpeg: c ? c.toDataURL('image/jpeg', 0.85).split(',')[1] : '' });
      // The app says when the card is gone. Without a window, the time above decides.
      const cleared = () => {
        if (!leaving) return;
        clearTimeout(leaving); leaving = 0; card = kept = frozen = false; more = true; words = null;
        veil.remove(); behind.remove(); canvases(false); document.documentElement.classList.remove('petunia-over'); look(isAd());
      };
      // YouTube takes away the picture and the words of an ad before anything else is there. A copy of both, as they were last, fades into what comes.
      const PICTURE = 'position:absolute;left:0;top:0;width:100%;height:calc(100% - 74px)';
      const behind = document.createElement('canvas'), still = document.createElement('canvas'), strip = document.createElement('div'), veil = document.createElement('div');
      const canvases = on => { for (const c of [behind, still]) { c.width = on ? 1280 : 0; c.height = on ? 720 : 0; } };   // without a size they take no memory
      canvases(false);
      behind.style.cssText = still.style.cssText = PICTURE;   // the first one lies behind the video, which can vanish at any time
      strip.style.cssText = 'position:absolute;left:0;bottom:0;width:100%;height:74px;overflow:hidden;background:#000';
      veil.style.cssText = 'position:fixed;inset:0;z-index:2147483647'; veil.inert = true; veil.append(still, strip);
      let kept = false, frozen = false, words = null, guarding = 0, drawn = { at: -1, when: 0 };
      const dim = (e, time) => { if (e) Object.assign(e.style, { transition: `opacity ${time}s ease`, opacity: '0' }); };
      const freeze = () => {
        if (!kept || frozen) return;
        frozen = true;
        still.getContext('2d').drawImage(behind, 0, 0);
        strip.replaceChildren(...words ? [words] : []);
        Object.assign(veil.style, { transition: 'none', opacity: '1' });
        document.body.append(veil); veil.getBoundingClientRect();
        dim($('[class*="skip-or-preview"]', strip), 0.2);   // it cannot be pressed any more
        const row = words; setTimeout(() => { if (frozen && !api()?.classList.contains('ad-showing')) dim(row, 0.2); }, 10);
      };
      const thaw = () => {
        frozen = false; words = null;
        dim(veil, 0.3); setTimeout(() => { if (!frozen) veil.remove(); }, 320);
      };
      const talk = () => api()?.querySelector('.video-ads'), silent = new MutationObserver(() => { if (card && !leaving && !talk()?.firstElementChild) freeze(); });
      let heard = null;
      const guard = () => {
        if (!card || leaving) return;
        guarding = requestAnimationFrame(guard);
        const v = video(), r = v?.getBoundingClientRect(), t = talk(), n = performance.now();
        if (t !== heard) { heard = t; silent.disconnect(); if (t) silent.observe(t, { childList: true }); }
        const there = v?.videoWidth && v.readyState > 1 && !v.ended && Math.abs(r.x) < 3 && Math.abs(r.y) < 3 && Math.abs(r.width - innerWidth) < 5;
        if (!there) return freeze();
        if (frozen) { if (v.currentTime > (t?.firstElementChild ? 0.05 : 0.6)) thaw(); return; }
        if (v.currentTime === drawn.at || n - drawn.when < 90) return;
        drawn = { at: v.currentTime, when: n };
        const c = behind.getContext('2d'), scale = Math.min(1280 / v.videoWidth, 720 / v.videoHeight), w = v.videoWidth * scale, h = v.videoHeight * scale;
        c.fillRect(0, 0, 1280, 720); c.drawImage(v, (1280 - w) / 2, (720 - h) / 2, w, h); kept = true;
        if (behind.nextElementSibling !== v) v.before(behind);
        if (!t?.firstElementChild) return;
        // The player without its content, because the style of the words depends on it.
        words = api().cloneNode(false); words.removeAttribute('id'); words.append(t.cloneNode(true));
        words.style.cssText = 'position:absolute;left:0;bottom:0;width:100vw;height:100vh;background:none';
        const [now, all] = ($('[class*="ad-badge"], [class*="pod-index"]', t)?.textContent.match(/\d+/g) ?? []).map(Number); more = !(now >= all);
      };
      // Between two clips, the last picture moves aside and fades into the new one. Never over an ad.
      const farewell = document.createElement('div'), parting = document.createElement('canvas');
      farewell.style.cssText = 'position:fixed;left:0;top:0;width:100vw;height:100vh;background:#000;overflow:hidden;z-index:2147483646;pointer-events:none';
      parting.style.cssText = 'display:block;width:100%;height:100%;object-fit:cover';
      farewell.append(parting);
      let staying = 0;
      // For the app, exactly as it is on screen now, halfway aside.
      const fade = () => {
        const now = getComputedStyle(parting), m = new DOMMatrix(now.transform), w = shot.width = parting.width, h = shot.height = parting.height, x = shot.getContext('2d');
        x.fillRect(0, 0, w, h); x.globalAlpha = Number(now.opacity);
        x.setTransform(m.a, 0, 0, m.a, w / 2 * (1 - m.a) + m.e * w / innerWidth, h / 2 * (1 - m.a)); x.drawImage(parting, 0, 0);
        x.resetTransform(); x.globalAlpha = 1;
      };
      const song = () => api()?.getVideoData?.()?.video_id;
      const visible = v => videoMode && !isAd() && v?.videoWidth && v.readyState > 1;
      const cover = (transition, opacity, transform = 'none') => {
        Object.assign(parting.style, { transition: 'none', opacity: '1', transform: 'none' });
        Object.assign(farewell.style, { transition: 'none', opacity: '1' });
        document.body.append(farewell); parting.getBoundingClientRect();
        Object.assign(parting.style, { transition, opacity, transform });
      };
      const stay = way => {
        const v = video(), from = song(), at = v?.currentTime;
        if (!visible(v)) return;
        if (!staying) {   // after a second press, the first picture is still the right one
          paint(parting, v, Math.min(v.videoWidth, 1920));
          cover('transform .7s cubic-bezier(.2,.8,.2,1), opacity .5s ease', '0.3', `translateX(${-3 * way}%) scale(1.07)`);
        }
        leave(t => song() !== from || t < at - 1);
      };
      // The same clip loads again, for another quality. Its last picture stays, and gets darker only if this takes long.
      const linger = () => {
        const v = video();
        if (staying || !visible(v)) return;
        paint(parting, v, Math.min(v.videoWidth, 1920));
        const empty = () => { if (!staying) { cover('opacity .5s ease .4s', '0.45'); leave(() => true); } };
        document.addEventListener('emptied', empty, { once: true, capture: true });
        setTimeout(() => document.removeEventListener('emptied', empty, true), 1500);
      };
      // In its first seconds, YouTube starts a clip again for another quality. It goes on from where it was.
      const keep = (id, at) => {
        const back = () => { if (song() === id && video()?.currentTime < at - 1) api().seekTo(at, true); };
        document.addEventListener('loadedmetadata', back, { once: true, capture: true });
        setTimeout(() => document.removeEventListener('loadedmetadata', back, true), 4000);   // later, the song may start again for another reason
      };
      // The picture leaves when the new one moves.
      const leave = comes => {
        const since = performance.now(), wait = () => {
          const w = video(), t = w?.currentTime ?? 0, moves = w?.readyState > 2 && t > 0.05 && comes(t) && (w.videoWidth || known() && !paired() && !hasClip()), ends = isAd() || !videoMode;
          if (!ends && !moves && performance.now() - since < 8000) { staying = requestAnimationFrame(wait); return; }
          staying = 0; send(); post({ kind: 'moves' });
          const gone = () => { farewell.remove(); parting.width = parting.height = 0; };
          if (ends) return gone();
          farewell.style.transition = 'opacity .45s ease'; farewell.style.opacity = '0';
          setTimeout(() => { if (!staying) gone(); }, 500);
        };
        cancelAnimationFrame(staying); staying = requestAnimationFrame(wait);
      };
      let placing = 0;
      const place = () => {
        clearInterval(placing);
        placing = setInterval(() => {
          const v = video(), r = v?.getBoundingClientRect(), shape = Math.abs(innerHeight - innerWidth * 9 / 16 - 74) < 3;
          if (!isAd()) return clearInterval(placing);
          if (!shape || !v.videoWidth || v.readyState < 2 || Math.abs(r.y) > 1 || Math.abs(r.width - innerWidth) > 2) return;
          clearInterval(placing); post({ kind: 'placed' });
        }, 40);
      };
      let settling = 0, trying = false, steady = false;   // steady: the clip is at the right second
      const settle = () => {
        clearInterval(settling);
        let tries = 0;
        settling = setInterval(() => {
          if (trying && !steady) return;
          const v = video(), r = v?.getBoundingClientRect(), right = v?.videoWidth && v.readyState > 2 && !v.seeking && Math.abs(innerWidth / innerHeight - shape(v)) < 0.03;
          if (!(right && r.width >= innerWidth && r.height >= innerHeight - 2) && ++tries < (v?.videoWidth ? 30 : 200)) return;   // a clip that replaces its song takes longer
          clearInterval(settling);
          if (!v?.videoWidth) return;
          let told = false;
          const tell = () => { if (!told) { told = true; requestAnimationFrame(() => requestAnimationFrame(() => post({ kind: 'settled' }))); } };
          v.requestVideoFrameCallback?.(tell); setTimeout(tell, 400);   // wait for a real picture. A paused clip may never report one
        }, 30);
      };
      let watched = null;
      const watcher = new MutationObserver(() => { if (isAd() !== (card && !leaving)) send(); });
      // Auto plays clips at 720p, which is clear and light on memory. YouTube goes lower by itself on a slow connection. A change of quality stops the music
      // for a moment, so we ask for it while a song starts. With Video off, the clip plays at the lowest quality. The sound is always the same.
      const LINES = { hd2880: 2880, hd2160: 2160, hd1440: 1440, hd1080: 1080, hd720: 720, large: 480, medium: 360, small: 240, tiny: 144 };
      const AUTO = 0, LEAST = 1, CLEAR = 720;
      const KEPT = 5 * 3600e3;   // a quality picked by hand lasts this long, then Auto returns
      let wanted = AUTO, since = 0, asked = '', askedAt = 0;
      const levelsOf = () => (api()?.getAvailableQualityLevels?.() ?? []).filter(l => LINES[l]).sort((x, y) => LINES[y] - LINES[x]);
      // For two seconds after a song from another list, the switch of YouTube still talks about the last one.
      const known = () => !!current();
      const hasClip = () => $('ytmusic-av-toggle') && known() ? $('ytmusic-av-toggle').hasAttribute('selected-item-has-video') : video()?.videoWidth > 0;
      // With Premium, a song and its clip are two recordings.
      const paired = () => !!$('ytmusic-av-toggle')?.hasAttribute('selected-queue-item-has-counterpart');
      // With Video on, the clip plays from the start, because changing to it later would stop the music. With Video off, only the song loads. Sometimes YouTube
      // plays the song anyway. Then we choose the song, choose the clip again, and go to the same place.
      let lacking = 0;
      const isSong = d => d.navigationEndpoint?.watchEndpoint?.watchEndpointMusicSupportedConfigs?.watchEndpointMusicConfig?.musicVideoType === 'MUSIC_VIDEO_TYPE_ATV';
      // The list, from the memory of the page. With Premium a song can have two versions, and `data` is the one that the page would play.
      const memory = () => $('ytmusic-app')?.networkManager?.store, queue = () => memory()?.getState?.().queue;
      const rows = () => {
        const q = queue(), clips = wanted !== LEAST, more = q?.autoplay !== false && q?.repeatMode !== 'ALL';   // with Repeat All, a list starts again and never gets to these
        return [...(q?.items ?? []), ...(more ? q?.automixItems ?? [] : [])].map(item => {
          const w = item.playlistPanelVideoWrapperRenderer, both = [w?.primaryRenderer?.playlistPanelVideoRenderer ?? item.playlistPanelVideoRenderer, w?.counterpart?.[0]?.counterpartRenderer?.playlistPanelVideoRenderer].filter(Boolean);
          return { item, both, data: both.find(d => isSong(d) !== clips) ?? both[0] };
        }).filter(r => r.data);
      };
      // The row of the song that plays. With Premium the page leaves old rows marked, so the mark only decides between two copies of the same song.
      const here = all => {
        const id = song(), on = all.flatMap((r, n) => id && r.both.some(d => d.videoId === id) ? [n] : []);
        return on.find(n => all[n].both.some(d => d.videoId === id && d.selected)) ?? on[0] ?? -1;
      };
      const current = () => { const all = rows(); return all[here(all)]; };
      const playing = () => current()?.data;
      // YouTube repeats and mixes a list without the songs that it adds after it. A song from Search is alone in its list, so it would start again and again.
      // Then those songs join the list.
      const gather = () => {
        const q = queue(), r = q?.autoplay !== false && q?.automixItems?.length ? current() : null, list = r?.both[0].navigationEndpoint?.watchEndpoint?.playlistId ?? '';
        if (r && (!list || list.startsWith('RDAM'))) join();
      };
      const join = () => memory().dispatch({ type: 'SHIFT_AUTOPLAY_ITEMS', payload: queue().automixItems });
      // The two versions of the song that plays, and which parts of one match the other.
      const versions = () => {
        const r = current(), id = song(), second = r?.item.playlistPanelVideoWrapperRenderer?.counterpart?.[0];
        if (r?.both.length !== 2) return null;
        const [primary, counterpart] = r.both, plays = primary.videoId === id ? 'primary' : 'counterpart', other = plays === 'primary' ? 'counterpart' : 'primary';
        return { plays: { primary, counterpart }[plays], other: { primary, counterpart }[other],
          parts: (second.segmentMap?.segment ?? []).map(s => [s[plays + 'VideoStartTimeMilliseconds'], s[other + 'VideoStartTimeMilliseconds'], s.durationMilliseconds].map(x => (Number(x) || 0) / 1000)) };
      };
      // The song and the list to open after a reload.
      const origin = () => {
        const to = current()?.both[0].navigationEndpoint?.watchEndpoint;
        return [to?.videoId ?? song() ?? '', to?.playlistId ?? api()?.getPlaylistId?.() ?? ''];
      };
      const missing = () => { const v = versions(); return v && isSong(v.plays) && !isSong(v.other) ? v.other.videoId : undefined; };
      const under = () => { const v = versions(); return v && !isSong(v.plays) && isSong(v.other) && v.parts.length ? { length: seconds(v.other.lengthText), parts: v.parts } : null; };
      let jump = null;   // the last jump: where to, and in which version
      const swap = async (store, clip, from, rests) => {
        const parts = versions().parts, song = api().getVideoData().video_id, plays = () => api()?.getVideoData?.()?.video_id || song;   // while it loads, it has no ID
        const inClip = t => { const p = parts.findLast(p => p[0] <= t) ?? parts[0] ?? [0, 0]; return Math.max(t - p[0] + p[1], 0); };
        jump = null; steady = false;
        for (const pause of [80, 0, 500]) {   // it does not always work the first time
          store.dispatch({ type: 'SET_PLAYBACK_CONTENT_MODE', payload: 'ATV_PREFERRED' });
          if (pause) await sleep(pause);
          store.dispatch({ type: 'SET_PLAYBACK_CONTENT_MODE', payload: 'OMV_PREFERRED' });
          for (const asked = performance.now(); performance.now() - asked < 1600 && [song, clip].includes(plays());) {   // counted in time, because macOS slows down a hidden page
            if (plays() !== clip || !(video()?.readyState > 0)) { await sleep(20); continue; }
            const to = inClip(jump?.id === song ? jump.to : from), since = performance.now();
            if (Math.abs(video().currentTime - to) > 0.5) video().currentTime = to;   // right away, so you do not see its first seconds
            while (performance.now() - since < 1500 && plays() === clip && (video().seeking || video().readyState < 3)) await sleep(20);
            steady = true; if (videoMode) settle();
            while (performance.now() - since < 2000 && plays() === clip && jump?.id !== clip) {   // YouTube may change the place a little later
              const now = to + (rests ? 0 : (performance.now() - since) / 1000);
              if (rests && !video().paused) api()?.pauseVideo?.();
              if (Math.abs(video().currentTime - now) > (rests ? 0.3 : 2.5)) video().currentTime = now;
              await sleep(50);
            }
            return true;
          }
          if (![song, clip].includes(plays())) return true;   // another song has started
        }
        if (!jump && video().currentTime < from) video().currentTime = from;
        return false;
      };
      // If the clip does not come, the app loads the page again.
      const rescue = async (store, clip, v) => {
        const rests = v.paused;
        trying = true;
        const came = await swap(store, clip, v.currentTime, rests).catch(() => false);
        if (rests) api()?.pauseVideo?.();
        trying = false; lacking = performance.now() + 15000;
        if (came) send(); else post({ kind: 'stuck' });
      };
      // The clip plays, but there is no picture.
      let dark = 0;
      const watch = () => {
        const v = video(), blank = videoMode && !isAd() && !trying && !missing() && hasClip() && v && !v.paused && v.currentTime > 1 && !v.videoWidth, now = performance.now();
        dark = blank ? dark || now : 0;
        if (dark && now - dark > 4000) { dark = now + 15000; post({ kind: 'stuck' }); }
      };
      const prefer = () => {
        const store = memory(), want = wanted === LEAST ? 'ATV_PREFERRED' : 'OMV_PREFERRED', v = video();
        if (!store || !window.ytcfg?.get?.('IS_SUBSCRIBER') || isAd() || trying) return;
        const queue = store.getState().queue, clip = wanted === LEAST ? undefined : missing(), now = performance.now();
        lacking = clip ? lacking || now : 0;
        if (v?.currentSrc && !v.paused && v.currentTime >= 1 && !videoMode && wanted !== LEAST) return;   // not in the middle of a song
        if (queue?.playbackContentMode !== want) { lacking = clip && now; store.dispatch({ type: 'SET_PLAYBACK_CONTENT_MODE', payload: want }); return; }
        if (!clip || !videoMode || !v?.currentSrc || now - lacking < 1500) return;   // not on screen, or YouTube may already be changing it
        rescue(store, clip, v);
      };
      const sharpen = () => {
        const a = api(), levels = levelsOf();
        // macOS does not start a clip again in a window that is not visible.
        const starting = hasClip() && video().currentTime < 1;
        if (!levels.length || isAd() || !(videoMode || starting || wanted === LEAST) || document.visibilityState === 'hidden') return;
        if (starting && wanted > LEAST && Date.now() - since > KEPT) { wanted = AUTO; post({ kind: 'auto' }); }
        const now = a.getPlaybackQuality?.();
        const best = wanted === AUTO ? levels.filter(l => LINES[l] >= CLEAR).at(-1) ?? levels[0] : levels.find(l => LINES[l] <= wanted) ?? levels.at(-1);
        // YouTube does not always do what it says, so we remember what was asked for.
        const least = wanted === AUTO && LINES[now] <= LINES[best] ? levels.at(-1) : best;
        if (asked === least + best && (least !== best || now === best || performance.now() - askedAt < 4000)) return;   // sometimes it ignores one
        asked = least + best; askedAt = performance.now();
        const at = moment(video()); if (at > 1) { keep(song(), at); linger(); }
        api().setPlaybackQualityRange?.(least, best);
      };
      // A sheet with a hundred small frames of the clip.
      const board = id => {
        const r = api()?.getPlayerResponse?.(), [base, first] = (r?.videoDetails?.videoId === id && r.storyboards?.playerStoryboardSpecRenderer?.spec || '').split('|'), f = first?.split('#');
        return f?.[7] && f[3] === '10' && f[4] === '10' ? base.replace('$L', '0').replace('$N', f[6]) + '&sigh=' + encodeURIComponent(f[7]) : '';
      };
      // A few larger sheets, used to find the black bars. The last one is often not full.
      const sheets = id => {
        const r = api()?.getPlayerResponse?.(), [base, , , level] = (r?.videoDetails?.videoId === id && r.storyboards?.playerStoryboardSpecRenderer?.spec || '').split('|'), f = level?.split('#');
        if (!f?.[7]) return [];
        const all = Math.ceil(f[2] / (f[3] * f[4])), picked = [...new Set([0.15, 0.5, 0.8].map(p => Math.max(0, Math.min(Math.floor(p * all), all - 2))))];
        return [f[0], f[1], ...picked.map(n => base.replace('$L', '2').replace('$N', f[6].replace('$M', n)) + '&sigh=' + encodeURIComponent(f[7]))];
      };
      // The length is known before the song loads, so the lyrics can be looked for early.
      const seconds = r => text(r).split(':').reduce((all, n) => all * 60 + (Number(n) || 0), 0);
      const length = title => text(playing()?.title) !== title ? 0 : seconds(playing().lengthText);
      const named = d => d ? { title: text(d.title), artist: text(d.shortBylineText ?? d.longBylineText), art: biggest(d.thumbnail?.thumbnails) } : null;
      const upNext = () => named(playing());
      // Tells the app about the next song right away. YouTube names it only when it starts.
      const tell = r => { const song = named(r?.data); if (song && !isAd()) post({ kind: 'coming', ...song, clip: r.both.some(d => !isSong(d)), video: r.data.videoId ?? '' }); };
      const announce = step => {
        const all = rows(), i = here(all);
        if (i >= 0 && !(step > 0 && repeating() === 'ONE' && video()?.ended)) tell(all[i + step] ?? (step > 0 && repeating() === 'ALL' ? all[0] : null));
      };
      // When YouTube loads the same clip again, for another quality, it says 0 for a moment. The last place is kept.
      let reached = { id: '', at: 0, from: '' };
      const forget = () => { reached.at = 0; };
      const moment = v => {
        const id = song(), at = v.currentTime || 0, from = v.currentSrc, ad = isAd();
        const next = !ad && !trying && id && id !== reached.id && !current()?.both.some(d => d.videoId === reached.id);   // not the other version of the same song
        if (next && from === reached.from && at > 1.5) return 0;   // it has a name already, but this is still the sound of the last one
        const again = !ad && reached.at > 1.5 && (trying ? !steady : id === reached.id && v.readyState < 3 && at < 1);
        if (!again) reached = { id: ad ? '' : id, at, from };
        return reached.at;
      };
      // At its end a song is paused, until the next one is there. Nobody has pressed pause.
      let over = 0, asks = 0;
      const stopped = v => {
        const n = performance.now();
        over = v.ended ? over || n : 0;
        if (!over || n - over > 1500) return v.paused;
        clearTimeout(asks); asks = setTimeout(send, 1600);
        return false;
      };
      // After a jump, the page says that it plays a moment before its sound starts.
      let stands = null;
      const starts = () => {
        const v = video(), at = v?.currentTime, mine = stands = {}, since = performance.now();
        const step = () => {
          if (mine !== stands) return;
          if (v && !v.paused && Math.abs(v.currentTime - at) < 0.01) return setTimeout(step, performance.now() - since < 1000 ? 20 : 200);
          stands = null; send();
        };
        step();
      };
      for (const e of ['playing', 'seeked']) document.addEventListener(e, starts, true);
      const volume = () => (api()?.getVolume?.() ?? 100) / 100;
      let loudness = null;   // asked for before there was a player
      const send = () => {
        const v = video(), m = ms.metadata, ad = isAd(), sounds = v?.readyState > 2 && !v.seeking && !stands;   // without data, the sound stands still
        if (api() && api() !== watched) { watched = api(); watcher.disconnect(); watcher.observe(watched, { attributeFilter: ['class'] }); if (loudness !== null) commands.volume(loudness); }
        if (ad) look(true);
        follow(); heed();
        if (repeating() === 'ALL') gather();
        if (song() !== sung) { sung = song(); sendSoon(); }
        if (!ad && refused()) return look(false);
        if (!v || !m || !v.currentSrc || !m.title && !ad) return;   // while the page opens, its song has no name for a moment
        look(ad);
        prefer(); watch(); sharpen();
        const art = m.artwork?.[m.artwork.length - 1]?.src ?? '';
        post({
          kind: 'state', title: m.title, artist: m.artist, art,
          time: moment(v), duration: isFinite(v.duration) ? v.duration : ad ? 0 : length(m.title), rate: sounds ? v.playbackRate : 0,
          next: ad ? upNext() : null, paused: stopped(v), ad, volume: volume(),
          liked: likeBox()?.getAttribute('like-status') === 'LIKE',
          repeat: repeating(),
          hasVideo: trying || hasClip(), unsure: !v.videoWidth && !known(), paired: trying || paired(), board: board(api()?.getVideoData?.()?.video_id),
          video: api()?.getVideoData?.()?.video_id ?? '', origin: ad ? [] : origin(), aspect: v.videoHeight && !staying ? shape(v) : 0,   // the frame takes the new shape together with the new picture
          sheets: ad ? [] : sheets(api()?.getVideoData?.()?.video_id),
          under: ad ? null : under(),
          lines: ad ? [] : levelsOf().map(l => LINES[l]), shown: LINES[api()?.getPlaybackQuality?.()] ?? 0,
        });
      };
      for (const e of ['play', 'playing', 'pause', 'seeked', 'durationchange', 'volumechange', 'ratechange', 'waiting', 'ended'])
        document.addEventListener(e, send, true);
      document.addEventListener('ended', () => { forget(); announce(1); stay(1); }, true);
      let last = 0;
      for (const e of ['loadedmetadata', 'canplay', 'playing']) document.addEventListener(e, sharpen, true);
      document.addEventListener('timeupdate', () => { const n = performance.now(), v = video(); if (v) moment(v); if (n - last > 900) { last = n; send(); } }, true);

      const sleep = ms => new Promise(r => setTimeout(r, ms));
      const text = r => (r?.simpleText ?? (r?.runs ?? []).map(x => x.text).join('')).trim();
      const biggest = t => t?.length ? t[t.length - 1].url : '';
      const picture = r => biggest((r?.musicThumbnailRenderer ?? r?.croppedSquareThumbnailRenderer)?.thumbnail?.thumbnails);
      const link = e => e ? JSON.stringify(e) : '';
      const find = (o, key) => {
        if (!o || typeof o !== 'object') return [];
        return Object.entries(o).flatMap(([k, v]) => k === key ? [v] : find(v, key));
      };
      // Some play buttons only have a key. What they start is in the updates of the page.
      let updates = [];
      const started = b => b?.playNavigationEndpoint ?? (b?.onTapCommandEntityKey ? updates.find(u => u.entityKey === b.onTapCommandEntityKey)?.payload?.commandEntity?.command : undefined);
      const playOf = o => started(o?.musicItemThumbnailOverlayRenderer?.content?.musicPlayButtonRenderer);
      const isWatch = e => !!(e?.watchEndpoint || e?.watchPlaylistEndpoint);
      const ownOf = o => find(o, 'deletePlaylistEndpoint')[0]?.playlistId ?? '';   // YouTube gives this only for playlists made by the account
      const pageOf = e => e?.browseEndpoint ? link(e) : '';   // some items open dialogs of YouTube, which cannot open here
      // The names that open the page of an artist, with what is between them. The other words can be the kind, the album or the plays.
      const artistOf = (...lines) => {
        const runs = lines.flatMap(l => l?.runs ?? []), is = r => !!r.navigationEndpoint?.browseEndpoint?.browseId?.startsWith('UC'), first = runs.findIndex(is);
        return first < 0 ? '' : runs.slice(first, runs.findLastIndex(is) + 1).map(r => r.text).join('');
      };

      const readItem = ([kind, d], id) => {
        if (kind === 'musicNavigationButtonRenderer')
          return { id, title: text(d.buttonText), subtitle: '', art: '', open: link(d.clickCommand), color: d.solid?.leftStripeColor ?? 0 };
        if (kind === 'musicTwoRowItemRenderer') {
          const nav = d.navigationEndpoint, play = playOf(d.thumbnailOverlay) ?? (isWatch(nav) ? nav : null);
          return { id, title: text(d.title), subtitle: text(d.subtitle), artist: artistOf(d.subtitle), art: picture(d.thumbnailRenderer), play: link(play), open: pageOf(nav), own: ownOf(d.menu),
            video: nav?.watchEndpoint?.videoId ?? '', round: d.thumbnailRenderer?.musicThumbnailRenderer?.thumbnailCrop === 'MUSIC_THUMBNAIL_CROP_CIRCLE', wide: /16_9/.test(d.aspectRatio ?? '') };
        }
        if (kind === 'lockupViewModel') {
          const m = d.metadata?.lockupMetadataViewModel, tap = d.rendererContext?.commandContext?.onTap?.innertubeCommand, play = find(d.contentImage, 'innertubeCommand').find(isWatch) ?? (isWatch(tap) ? tap : null);
          return { id, title: m?.title?.content ?? '', subtitle: find(m?.metadata, 'metadataParts').flat().map(p => p.text?.content).filter(Boolean).join(' • '),
            art: biggest(find(d.contentImage, 'sources').find(s => s[0]?.url)), play: link(play), open: pageOf(tap), video: play?.watchEndpoint?.videoId ?? '' };
        }
        if (kind === 'musicMultiRowListItemRenderer') {
          const play = playOf(d.overlay) ?? (isWatch(d.onTap) ? d.onTap : null), progress = d.playbackProgress?.musicPlaybackProgressRenderer;
          return { id, title: text(d.title), subtitle: text(d.subtitle), art: picture(d.thumbnail), play: link(play), video: d.onTap?.watchEndpoint?.videoId ?? '',
            length: text(progress?.durationText).replace(/^[\s•]+/, ''), about: text(d.description).split('\n')[0], played: progress?.playbackProgressPercentage ?? 0, wide: true };
        }
        const cols = (d.flexColumns ?? []).map(c => c.musicResponsiveListItemFlexColumnRenderer?.text);
        const own = cols[0]?.runs?.[0]?.navigationEndpoint, play = playOf(d.overlay) ?? (isWatch(own) ? own : null);
        return { id, title: text(cols[0]), subtitle: cols.slice(1).map(text).filter(Boolean).join(' • '), artist: artistOf(...cols.slice(1)), art: picture(d.thumbnail), play: link(play),
          open: pageOf(d.navigationEndpoint), length: text(d.fixedColumns?.[0]?.musicResponsiveListItemFixedColumnRenderer?.text), video: d.playlistItemData?.videoId ?? '',
          round: d.thumbnail?.musicThumbnailRenderer?.thumbnailCrop === 'MUSIC_THUMBNAIL_CROP_CIRCLE' };
      };
      const ITEMS = new Set(['musicResponsiveListItemRenderer', 'musicMultiRowListItemRenderer', 'musicTwoRowItemRenderer', 'musicNavigationButtonRenderer', 'lockupViewModel']);
      const SHELVES = new Set(['musicCardShelfRenderer', 'musicCarouselShelfRenderer', 'musicShelfRenderer', 'musicPlaylistShelfRenderer', 'gridRenderer', 'musicGridCarouselShelfViewModel']);
      const HEADERS = new Set(['musicResponsiveHeaderRenderer', 'musicImmersiveHeaderRenderer', 'musicVisualHeaderRenderer', 'musicDetailHeaderRenderer']);
      const OTHERS = new Set(['chipCloudChipRenderer', 'musicSortFilterButtonRenderer']);
      const entries = list => (list ?? []).flatMap(Object.entries);
      // The key for the rest of a list. With `again`, for the same list in another order.
      const ticket = (o, again = false) => {
        if (!o || typeof o !== 'object') return '';
        const own = (o.nextContinuationData ?? (again ? o.reloadContinuationData : null))?.continuation ?? o.continuationCommand?.token;
        if (own) return own;
        for (const v of Object.values(o)) { const t = ticket(v, again); if (t) return t; }
        return '';
      };
      // The parts of a page in order, and the keys for what comes next.
      const partsOf = data => {
        const parts = [];
        let list = '', lists = '';
        const walk = o => {
          if (!o || typeof o !== 'object') return;
          if (o.secondaryContents) { walk(o.tabs); return walk(o.secondaryContents); }
          for (const [kind, d] of Object.entries(o)) {
            if (SHELVES.has(kind)) {
              const inside = entries(d.contents ?? d.items);
              parts.push({ kind, d, items: inside.filter(([k]) => ITEMS.has(k)) });
              list = ticket(d.continuations) || ticket(inside.filter(([k]) => k === 'continuationItemRenderer'));
              walk([d.header, d.subheaders]);
            } else if (ITEMS.has(kind) || HEADERS.has(kind) || OTHERS.has(kind)) parts.push({ kind, d, items: [] });
            else if (kind === 'continuations') lists = ticket(d);
            else walk(d);
          }
        };
        walk([data?.header, data?.contents]);
        return { parts, next: [list, lists].filter(Boolean) };
      };

      const readSections = parts => {
        const sections = [], add = (title, style, items) => { items = items.filter(i => i.title && (i.play || i.open)).map((i, id) => ({ ...i, id })); if (items.length) sections.push({ id: sections.length, title, style, items }); };
        let loose = [];
        const flush = () => { add('', 'tracks', loose); loose = []; };
        for (const { kind, d, items: inside } of parts) {
          if (ITEMS.has(kind)) { loose.push(readItem([kind, d], loose.length)); continue; }
          if (!SHELVES.has(kind)) continue;
          flush();
          const items = inside.map(readItem), first = inside[0]?.[0];
          if (kind === 'musicCardShelfRenderer') {
            const nav = d.onTap ?? d.title?.runs?.[0]?.navigationEndpoint, play = playOf(d.thumbnailOverlay) ?? (isWatch(nav) ? nav : null);
            add('', 'top', [{ id: 0, title: text(d.title), subtitle: text(d.subtitle), art: picture(d.thumbnail), play: link(play), open: isWatch(nav) ? '' : link(nav), video: nav?.watchEndpoint?.videoId ?? '', artist: artistOf(d.subtitle) }]);
            add('', 'tracks', items);
          } else {
            const h = d.header?.musicCarouselShelfBasicHeaderRenderer ?? d.header?.gridHeaderRenderer;
            const title = text(d.title) || text(h?.title) || (d.header?.sectionHeaderViewModel?.headline?.content ?? '');
            add(title, first === 'musicNavigationButtonRenderer' ? 'buttons' : first === 'musicResponsiveListItemRenderer' ? 'tracks' : first === 'musicMultiRowListItemRenderer' ? 'episodes' : kind === 'gridRenderer' ? 'grid' : 'cards', items);
          }
        }
        flush();
        return sections;
      };
      const readHeader = parts => {
        const { kind, d } = parts.find(p => HEADERS.has(p.kind)) ?? {};
        if (!d) return null;
        const button = (d.buttons ?? []).map(b => started(b.musicPlayButtonRenderer)).find(Boolean);
        const artist = kind === 'musicImmersiveHeaderRenderer' || kind === 'musicVisualHeaderRenderer';
        return { title: text(d.title), by: artist ? text(d.title) : artistOf(d.straplineTextOne), subtitle: [text(d.straplineTextOne), text(d.subtitle), text(d.secondSubtitle), text(d.monthlyListenerCount)].filter(Boolean).join(' • '),
          about: text(d.description?.musicDescriptionShelfRenderer?.description ?? d.description), art: picture(d.foregroundThumbnail) || picture(d.thumbnail), artist, own: ownOf(d),   // the picture of a profile comes before its banner
          play: link(button ?? d.playButton?.buttonRenderer?.navigationEndpoint ?? d.startRadioButton?.buttonRenderer?.navigationEndpoint) };
      };
      const readPage = data => {
        updates = data?.frameworkUpdates?.entityBatchUpdate?.mutations ?? [];
        const { parts, next } = partsOf(data), all = kind => parts.filter(p => p.kind === kind).map(p => p.d);
        const chips = all('chipCloudChipRenderer').map((d, id) => ({ id, title: text(d.text), selected: !!d.isSelected, open: link(d.navigationEndpoint) })).filter(c => c.title && c.open);
        const s = all('musicSortFilterButtonRenderer')[0], menu = s?.menu?.musicMultiSelectMenuRenderer;
        const options = (menu?.options ?? []).map(o => o.musicMultiSelectMenuItemRenderer).filter(Boolean).map(o => ({ title: text(o.title), open: link(o.selectedCommand) }));
        const rows = parts.flatMap(p => ITEMS.has(p.kind) ? [[p.kind, p.d]] : p.items).filter(([kind]) => kind === 'musicResponsiveListItemRenderer');
        const shuffle = rows.map(([, d]) => d.navigationEndpoint).find(isWatch);
        return { header: readHeader(parts), chips, sort: menu ? { title: text(s.title), options } : null, shuffle: link(shuffle), sections: readSections(parts), next };
      };
      const readRest = r => {
        const c = Object.values(r.continuationContents ?? {})[0];
        const list = c?.contents ?? c?.items ?? (r.onResponseReceivedActions ?? []).flatMap(a => (a.appendContinuationItemsAction ?? a.reloadContinuationItemsCommand)?.continuationItems ?? []);
        const page = readPage({ header: c?.header, contents: [list, { continuations: c?.continuations }], frameworkUpdates: r.frameworkUpdates }), rows = entries(list);
        if (!page.next.length) page.next = [ticket(rows.filter(([k]) => k === 'continuationItemRenderer'))].filter(Boolean);
        return { page, same: rows.some(([k]) => ITEMS.has(k)) };
      };

      const server = () => $('ytmusic-app')?.networkManager;
      // Search gives the rest of a list only at its own address, so its keys carry it.
      const found = page => ({ ...page, next: page.next.map(k => k + ' /search') });
      const rest = async key => {
        const [continuation, from] = key.split(' '), { page, same } = readRest(await server().fetch(from ?? '/browse', { continuation }));
        return { page: from ? found(page) : page, same };
      };
      const account = () => server().fetch('/account/account_menu', {});
      const visit = async endpoint => {
        // The address of your own channel is only in the account menu.
        const e = endpoint === 'channel' ? { browseEndpoint: { browseId: find(await account(), 'browseId').find(id => id.startsWith('UC')) } } : JSON.parse(endpoint);
        if (e.searchEndpoint) return found(readPage(await server().fetch('/search', { query: e.searchEndpoint.query, params: e.searchEndpoint.params })));
        if (e.browseEndpoint) return readPage(await server().fetch('/browse', { browseId: e.browseEndpoint.browseId, params: e.browseEndpoint.params }));
        return (await rest(ticket(e, true))).page;
      };

      // New playlists are private.
      const playlistsFor = async video => find(await server().fetch('/playlist/get_add_to_playlist', { videoIds: [video] }), 'playlistAddToOptionRenderer')
        .filter(d => d.addToPlaylistServiceEndpoint?.playlistEditEndpoint)
        .map((d, id) => ({ id, title: text(d.title), subtitle: text(d.shortBylineText), art: biggest(find(d.thumbnailRenderer, 'thumbnails')[0]), play: d.playlistId }));
      const save = async (video, playlistId, on) => {
        const action = on ? { action: 'ACTION_ADD_VIDEO', addedVideoId: video, dedupeOption: 'DEDUPE_OPTION_CHECK' } : { action: 'ACTION_REMOVE_VIDEO_BY_VIDEO_ID', removedVideoId: video };
        const r = await server().fetch('/browse/edit_playlist', { playlistId, actions: [action] });
        return r.status === 'STATUS_SUCCEEDED' ? 'done' : on && find(r, 'confirmDialogRenderer').length ? 'alreadyThere' : 'failed';
      };
      const createPlaylist = async (title, video) => (await server().fetch('/playlist/create', { title, privacyStatus: 'PRIVATE', videoIds: video ? [video] : [] })).playlistId ?? '';

      const deletePlaylist = async playlistId => {
        const r = await server().fetch('/playlist/delete', { playlistId });
        return !!r && !r.error && (r.status ?? 'STATUS_SUCCEEDED') === 'STATUS_SUCCEEDED';
      };

      // Starts something without loading the page again, so the music does not stop.
      const go = endpoint => { const a = $('ytmusic-nav-bar a.yt-simple-endpoint'); if (!a) return; const old = a.data; a.data = endpoint; a.click(); a.data = old; };

      // The songs around the one that plays. The first one stays, or a click would move every row.
      let head = { at: 0, id: '' };
      const sendQueue = () => {
        const all = rows(), now = here(all), id = n => all[n]?.both[0].videoId ?? '';
        if (id(head.at) !== head.id || now < head.at + Math.min(head.at, 8) || now > head.at + 200) { const at = now > 100 ? now - 60 : 0; head = { at, id: id(at) }; }
        const from = head.at;
        post({ kind: 'queue', items: all.slice(from, Math.max(from + 60, now + 31)).map(({ data }, n) => ({
          id: from + n, title: text(data.title), subtitle: text(data.shortBylineText ?? data.longBylineText), art: biggest(data.thumbnail?.thumbnails), length: text(data.lengthText),
          video: data.videoId ?? '', play: String(from + n), selected: from + n === now })) });
      };
      let told = 0, sung = '', heeded = null;
      const sendSoon = () => { clearTimeout(told); told = setTimeout(sendQueue, 60); };
      // The app draws the list, so the page does not have to. With Premium it made all of it again for every song, and stood still for a second.
      const heed = () => {
        $('ytmusic-player-queue')?.remove();
        const store = memory()?.store ?? memory();
        if (!store?.subscribe || store === heeded) return;
        heeded = store;
        let last = [];
        store.subscribe(() => { refused(); const q = queue(), now = [q?.items, q?.automixItems, q?.autoplay, q?.repeatMode]; if (now.some((x, n) => x !== last[n])) { last = now; sendSoon(); } });
        sendQueue();
      };

      // The first lists come with the page. The others are asked for later.
      const shelves = [];
      let following = '';
      const addShelves = page => {
        shelves.push(...page.sections.filter(s => s.title && s.style !== 'buttons' && s.items.length > 2));
        following = page.next[0] ?? '';
        if (shelves.length) post({ kind: 'shelves', sections: shelves.map((s, id) => ({ ...s, id })), more: !!following });
      };
      const begin = () => {
        const first = !shelves.length && location.pathname === '/' && window.ytcfg?.get?.('YTMUSIC_INITIAL_DATA')?.find(d => d.path === '/browse')?.data;
        if (first) addShelves(readPage(typeof first === 'string' ? JSON.parse(first) : first));
      };
      const early = setInterval(() => { begin(); if (shelves.length || document.readyState === 'complete') clearInterval(early); }, 50);
      // Says whether you are signed in, then sends the profile picture.
      const hello = setInterval(async () => {
        heed();
        const signedIn = window.ytcfg?.get?.('LOGGED_IN');
        if (signedIn === undefined || !server()?.fetch || !$('ytmusic-nav-bar a.yt-simple-endpoint')) return;
        clearInterval(hello);
        post({ kind: 'account', signedIn: !!signedIn, avatar: '' });
        if (signedIn) account().then(m => post({ kind: 'account', signedIn: true, avatar: biggest(find(m, 'accountPhoto')[0]?.thumbnails) })).catch(() => {});
        begin();   // on a busy Mac this can come first
        for (let i = 0, failed = 0; location.pathname === '/' && (following || !shelves.length) && i < 10 && failed < 5;) {
          try { addShelves(following ? (await rest(following)).page : await visit('{"browseEndpoint":{"browseId":"FEmusic_home"}}')); i++; }
          catch { await sleep(500 * ++failed); }
        }
        if (following) addShelves({ sections: [], next: [] });
      }, 100);

      // YouTube has no pictures for genres, so we take covers from their playlists. This is done without cookies.
      const coversOf = async endpoint => {
        const e = JSON.parse(endpoint).browseEndpoint, { clientName, clientVersion, hl, gl } = window.ytcfg.get('INNERTUBE_CONTEXT').client;
        const r = await fetch('/youtubei/v1/browse?prettyPrint=false', { method: 'POST', credentials: 'omit', headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ context: { client: { clientName, clientVersion, hl, gl } }, browseId: e.browseId, params: e.params }) });
        const found = new Set(), look = o => {
          if (!o || typeof o !== 'object' || found.size > 1) return;
          const p = o.musicTwoRowItemRenderer && picture(o.musicTwoRowItemRenderer.thumbnailRenderer);
          p ? found.add(p) : Object.values(o).forEach(look);
        };
        look((await r.json()).contents);
        return [...found];
      };
      // The list as YouTube knows it. Songs added after it join it first, or the one you pick would move.
      const own = () => [$('ytmusic-app'), $('ytmusic-player-bar')].flatMap(e => [e, e?.polymerController, e?.inst]).find(e => e?.queue?.selectQueueItem)?.queue;
      const pick = r => { if (queue()?.automixItems?.includes(r.item)) join(); own()?.getItems().includes(r.item) ? own().selectQueueItem(r.item) : go(r.data.navigationEndpoint); };
      // The button of YouTube asks for another list and stops the song. This mixes the list that is here.
      const mix = () => {
        gather();
        const list = queue()?.items, now = list?.indexOf(current()?.item) ?? -1;
        if (now >= 0) memory().dispatch({ type: 'SHUFFLE', payload: now });
        if (!list || queue().items === list) control('shuffle', 'Shuffle')?.click();
      };
      // With an account, the page brings back the song of last time and holds it. If you ask for another one too soon, it holds that one too, and all after it.
      const release = () => { if (own()?.blockPlaybackAutostart) own().blockPlaybackAutostart = false; };
      // A song you ask for has to play. Sometimes the page only loads it. `same` are the versions of it that may be here already.
      let wished = -1e9, right = () => false;
      const insist = same => {
        const since = wished = performance.now(), was = song();
        right = () => song() !== was || !!same?.includes(was);
        release();
        for (const t of [500, 2500]) setTimeout(() => { if (since === wished) urge(); }, t);
      };
      const urge = () => { if (right() && video()?.paused && video().readyState > 2 && !isAd() && !trying && rested < wished) commands.play(); };
      document.addEventListener('canplay', () => { if (performance.now() - wished < 10000) urge(); }, true);
      // Some songs YouTube does not play, or not without an account. The app is told once, and again when you press Play.
      let refusal = null;
      const refused = again => {
        const r = api()?.getPlayerResponse?.(), { status = 'OK', reason = '' } = r?.playabilityStatus ?? {};
        if (status === 'OK' || !again && location.pathname === '/') return false;   // nobody has asked yet for the song of last time
        const d = playing();
        if (d) post({ kind: 'state', ...named(d), video: song(), origin: origin(), duration: seconds(d.lengthText), volume: volume(), repeat: repeating(), paused: true, unsure: true });
        if (again || r !== refusal) { refusal = r; post({ kind: 'refused', video: song() ?? '', account: status === 'LOGIN_REQUIRED', why: reason }); }
        return true;
      };

      const lanes = Array.from({ length: 10 }, () => Promise.resolve([]));
      let lane = 0;

      const commands = {
        covers: endpoint => { const i = lane++ % lanes.length; return lanes[i] = lanes[i].then(() => coversOf(endpoint)).catch(() => []); },
        play: () => { if (refused(true)) return; release(); handlers.play ? handlers.play() : video()?.play(); },
        pause: () => { rested = performance.now(); handlers.pause ? handlers.pause() : video()?.pause(); },
        next: () => { forget(); announce(1); stay(1); insist(); handlers.nexttrack?.({ action: 'nexttrack' }); },
        previous: () => { if (video()?.currentTime < 2.5) announce(-1); forget(); stay(-1); insist(); handlers.previoustrack?.({ action: 'previoustrack' }); },   // later than this, it only goes back to the start of the song
        seek: t => { if (isAd()) return; forget(); jump = { to: t, id: api()?.getVideoData?.()?.video_id }; handlers.seekto ? handlers.seekto({ action: 'seekto', seekTime: t }) : (video().currentTime = t); },
        volume: x => { loudness = api()?.setVolume ? null : x; if (loudness === null) api().setVolume(Math.round(x * 100)); },
        like: () => { $('button', likeBox() ?? undefined)?.click(); setTimeout(send, 600); },
        shuffle: () => mix(),
        repeat: to => { for (let n = 0; n < 3 && (to ? repeating() !== to : !n); n++) control('repeat', 'Repeat')?.click(); setTimeout(send, 300); },   // each click is the next kind
        playlists: video => playlistsFor(video),
        save: (video, to) => { const [playlist, on] = JSON.parse(to); return save(video, playlist, on); },
        createPlaylist: (title, video) => createPlaylist(title, video),
        deletePlaylist: id => deletePlaylist(id),
        captions: async id => {   // the language of the song, and the ones written by people first
          const r = api()?.getPlayerResponse?.(), all = r?.videoDetails?.videoId === id ? r.captions?.playerCaptionsTracklistRenderer?.captionTracks ?? [] : [], heard = all.find(t => t.kind === 'asr');
          const best = all.find(t => t.kind !== 'asr' && (!heard || t.languageCode.slice(0, 2) === heard.languageCode.slice(0, 2))) ?? heard;
          if (!best) return '';
          const { events } = await (await fetch(best.baseUrl + '&fmt=json3')).json();
          return JSON.stringify({ written: best.kind !== 'asr', events: events.filter(e => e.segs && !e.aAppend).map(e => [e.tStartMs / 1000, e.segs.map(s => [(s.tOffsetMs ?? 0) / 1000, s.utf8 ?? ''])]) });
        },
        visit: (id, endpoint) => visit(endpoint).then(page => post({ kind: 'page', id, page }), () => post({ kind: 'page', id })),
        more: (id, next) => rest(next).then(r => post({ kind: 'more', id, ...r }), () => post({ kind: 'more', id })),
        start: async endpoint => {
          const e = JSON.parse(endpoint), w = e.watchEndpoint ?? e.watchPlaylistEndpoint, before = location.href, was = song(), at = video()?.currentTime ?? 0;
          if (w?.videoId && w.videoId === was && refused(true)) return sendQueue();   // the page would not ask for it again
          forget(); stay(0); insist([w?.videoId]); go(e);
          await sleep(5000);
          // If nothing changed, opens the song at its normal address.
          if (w && location.href === before && song() === was && was !== w.videoId && (video()?.currentTime ?? 0) >= at) {
            const q = new URLSearchParams(); if (w.videoId) q.set('v', w.videoId); if (w.playlistId) q.set('list', w.playlistId);
            location.href = '/watch?' + q;
          }
        },
        queue: () => sendQueue(),
        place: () => place(),
        cut: (id, bars) => { cuts[id] = bars.split(' ').map(Number); fit(); send(); if (videoMode && !isAd()) settle(); },
        light: on => { lit = on; if (on) { seen = 0; follow(); } },
        cleared: () => { cleared(); settle(); },
        quality: lines => { wanted = lines; since = Date.now(); prefer(); sharpen(); setTimeout(send, 400); },
        playQueue: i => {
          const all = rows(), r = all[i];
          if (!r) return;
          if (Number(i) === here(all)) return video()?.paused ? commands.play() : commands.pause();
          forget(); tell(r); stay(0); insist(r.both.map(d => d.videoId)); pick(r);
        },
        // A song that is stuck asks for its data again. The page and its list stay.
        wake: id => {
          const v = video(), at = v?.currentTime ?? 0, row = id && id !== song() && rows().find(r => r.data.videoId === id);
          if (row) return pick(row);   // the page has not even changed the song
          if (!(v?.readyState > 0)) return api()?.loadVideoById?.({ videoId: song(), startSeconds: at });
          for (const t of [at + 4 < v.duration ? at + 4 : Math.max(at - 4, 0), at]) api().seekTo(t, true);   // a jump to the same place would change nothing
        },
        mode: m => {
          videoMode = m === 'video'; look(isAd()); prefer(); sharpen();
          const t = $('ytmusic-av-toggle'); if (videoMode && t && !t.hasAttribute('toggle-disabled')) $('.video-button', t)?.click();
          window.dispatchEvent(new Event('resize'));
          if (videoMode && !isAd()) settle();
        },
      };
      window.__petunia = (name, a, b) => commands[name]?.(a, b);

      const style = document.createElement('style');
      style.textContent = `
        html, body, ytmusic-app, ytmusic-app-layout { background: transparent !important; }
        ytmusic-app-layout > *, tp-yt-app-drawer, ytmusic-popup-container { visibility: hidden !important; }
        yt-page-navigation-progress { display: none !important; }   /* the red line while a page loads */
        ytmusic-app-layout > [slot="player-bar"], #player-bar-background, .song-media-controls { display: none !important; }
        html.petunia-video, html.petunia-video body { overflow: hidden !important; }
        html.petunia-video ytmusic-player-page :not(ytmusic-player, ytmusic-player *) { visibility: hidden !important; }   /* in a narrow card the page brings out its phone controls */
        html.petunia-video :is(ytmusic-player-page, ytmusic-player, #song-video, #movie_player, .html5-video-container, video) { transition: none !important; animation: none !important; }
        html.petunia-video ytmusic-player-page { transform: none !important; visibility: visible !important; position: fixed !important; inset: 0 !important; width: 100vw !important; height: 100vh !important; padding: 0 !important; background: transparent !important; z-index: 50 !important; }
        html.petunia-video ytmusic-player { position: fixed !important; inset: 0 !important; width: 100vw !important; height: 100vh !important; max-width: none !important; max-height: none !important; margin: 0 !important; background: #000 !important; border-radius: 0 !important; visibility: visible !important; z-index: 60 !important; }
        html.petunia-video ytmusic-player :is(#song-video, #song-image, #movie_player, .html5-video-container) { width: 100% !important; height: 100% !important; }
        html.petunia-video ytmusic-player video { width: 100% !important; height: 100% !important; left: 0 !important; top: 0 !important; object-fit: contain !important; }
        html.petunia-video:not(.petunia-ad) ytmusic-player video { width: var(--clip-w, 100%) !important; height: var(--clip-h, 100%) !important; left: var(--clip-x, 0) !important; top: var(--clip-y, 0) !important; object-fit: fill !important; }
        html.petunia-video:not(.petunia-ad) ytmusic-player, html.petunia-video:not(.petunia-ad) ytmusic-player :is(#song-video, #movie_player, .html5-video-container) { background: none !important; }
        /* What lies over a clip: suggestions, the badge of the channel, the end screen, the circle that Petunia has too. Never during an ad. */
        html.petunia-video:not(.petunia-ad) #movie_player :is(.ytp-chrome-top, .ytp-chrome-bottom, .ytp-gradient-top, .ytp-gradient-bottom, .ytp-cards-teaser, .ytp-cards-button, .ytp-ce-element, .ytp-overlays-container, .ytp-spinner, .iv-branding, .branding-img-container) { display: none !important; }
        /* The page would hide the cursor over a clip, or turn it into a hand under our buttons. */
        #movie_player, html:not(.petunia-ad) * { cursor: default !important; }
        /* Ads: below the video the card has a 74 px strip for Sponsored and Skip. Nothing is hidden or covered. */
        html.petunia-ad ytmusic-player { border-radius: 20px !important; overflow: hidden !important; background: rgb(22 23 28) !important; }
        html.petunia-ad ytmusic-player video { height: calc(100% - 74px) !important; }
        html.petunia-over ytmusic-player-page, html.petunia-over ytmusic-player-page * { visibility: hidden !important; }   /* the song that comes next would show through the card that fades */`;
      const attach = () => (document.head ?? document.documentElement).append(style);
      document.head ? attach() : document.addEventListener('DOMContentLoaded', attach, { once: true });
    })();
    """#

    /// macOS 26 keeps the last picture of every clip until the page closes, up to 13 MB each. This takes the picture away just before a clip leaves.
    static let release = #"""
    (() => {
      const source = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'srcObject');
      Object.defineProperty(HTMLMediaElement.prototype, 'srcObject', { ...source, set(next) {
        const track = this.videoTracks?.[0];
        if (!next && track && !this.ended) { this.play().catch(() => {}); track.selected = false; }   // a clip at rest holds its picture until it plays
        source.set.call(this, next);
      } });
      addEventListener('playing', e => { if (!e.target.readyState) e.stopImmediatePropagation(); }, true);   // nobody should hear about that
    })();
    """#
}
