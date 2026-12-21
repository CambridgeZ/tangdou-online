export type SfxCue =
  | 'bean_pop'
  | 'lock_confirm'
  | 'cancel'
  | 'rps_reveal'
  | 'mystery_launch'
  | 'kick_burst'
  | 'victory'
  | 'defeat'
  | 'countdown_tick'
  | 'ring';

const SFX_FILES: Record<Exclude<SfxCue, 'countdown_tick' | 'ring'>, string> = {
  bean_pop: '/static/audio/sfx_bean_pop.mp3',
  lock_confirm: '/static/audio/sfx_lock_confirm.mp3',
  cancel: '/static/audio/sfx_cancel.mp3',
  rps_reveal: '/static/audio/sfx_rps_reveal.mp3',
  mystery_launch: '/static/audio/sfx_mystery_launch.mp3',
  kick_burst: '/static/audio/sfx_kick_burst.mp3',
  victory: '/static/audio/sfx_victory.mp3',
  defeat: '/static/audio/sfx_defeat.mp3',
};

const BGM_FILE = '/static/audio/bgm_candy_table.mp3';

class AudioManager {
  private muted = false;
  private bgmMuted = false;
  private unlocked = false;
  private bgmCtx: UniApp.InnerAudioContext | null = null;
  // #ifdef H5
  private h5Bgm: HTMLAudioElement | null = null;
  private h5AudioCtx: AudioContext | null = null;
  // #endif

  applySettings(muted: boolean, bgmMuted: boolean): void {
    this.muted = muted;
    this.bgmMuted = bgmMuted;
    this.syncBgmState();
  }

  unlock(): void {
    if (this.unlocked) {
      this.syncBgmState();
      return;
    }
    this.unlocked = true;
    this.syncBgmState();
  }

  private syncBgmState(): void {
    const shouldPlay = this.unlocked && !this.muted && !this.bgmMuted;
    // #ifdef H5
    if (typeof window !== 'undefined' && typeof Audio !== 'undefined') {
      if (!this.h5Bgm) {
        this.h5Bgm = new Audio(BGM_FILE);
        this.h5Bgm.loop = true;
        this.h5Bgm.volume = 0.24;
      }
      if (shouldPlay) {
        this.h5Bgm.play().catch(() => {});
      } else {
        this.h5Bgm.pause();
      }
      return;
    }
    // #endif

    // Mini Program & App
    if (!this.bgmCtx && typeof uni.createInnerAudioContext === 'function') {
      const ctx = uni.createInnerAudioContext();
      ctx.src = BGM_FILE;
      ctx.loop = true;
      ctx.volume = 0.24;
      this.bgmCtx = ctx;
    }
    if (this.bgmCtx) {
      if (shouldPlay) {
        try {
          this.bgmCtx.play();
        } catch {}
      } else {
        try {
          this.bgmCtx.pause();
        } catch {}
      }
    }
  }

  play(cue: SfxCue): void {
    if (this.muted) return;
    if (cue === 'countdown_tick' || cue === 'ring') {
      this.playBeep(cue === 'ring' ? 880 : 660, cue === 'ring' ? 0.14 : 0.08);
      return;
    }
    const src = SFX_FILES[cue];
    if (!src) return;

    // #ifdef H5
    if (typeof window !== 'undefined' && typeof Audio !== 'undefined') {
      try {
        const el = new Audio(src);
        el.volume = 0.65;
        el.play().catch(() => {});
      } catch {}
      return;
    }
    // #endif

    try {
      const ctx = uni.createInnerAudioContext();
      ctx.src = src;
      ctx.volume = 0.7;
      ctx.onEnded(() => {
        try {
          ctx.destroy();
        } catch {}
      });
      ctx.onError(() => {
        try {
          ctx.destroy();
        } catch {}
      });
      ctx.play();
    } catch {}
  }

  private playBeep(freq: number, durationSec: number): void {
    // #ifdef H5
    try {
      const Ctor =
        window.AudioContext ||
        (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
      if (Ctor) {
        if (!this.h5AudioCtx) this.h5AudioCtx = new Ctor();
        if (this.h5AudioCtx.state === 'suspended') {
          void this.h5AudioCtx.resume().catch(() => {});
        }
        const osc = this.h5AudioCtx.createOscillator();
        const gain = this.h5AudioCtx.createGain();
        osc.type = 'triangle';
        osc.frequency.value = freq;
        gain.gain.setValueAtTime(0.12, this.h5AudioCtx.currentTime);
        gain.gain.exponentialRampToValueAtTime(0.001, this.h5AudioCtx.currentTime + durationSec);
        osc.connect(gain);
        gain.connect(this.h5AudioCtx.destination);
        osc.start();
        osc.stop(this.h5AudioCtx.currentTime + durationSec);
        return;
      }
    } catch {}
    // #endif
    this.play('bean_pop');
  }

  destroy(): void {
    // #ifdef H5
    if (this.h5Bgm) {
      this.h5Bgm.pause();
      this.h5Bgm = null;
    }
    if (this.h5AudioCtx) {
      this.h5AudioCtx.close().catch(() => {});
      this.h5AudioCtx = null;
    }
    // #endif
    if (this.bgmCtx) {
      try {
        this.bgmCtx.stop();
        this.bgmCtx.destroy();
      } catch {}
      this.bgmCtx = null;
    }
  }
}

export const audioManager = new AudioManager();
