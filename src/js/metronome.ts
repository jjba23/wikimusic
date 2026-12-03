/* wikimusic - the free music knowledge encyclopaedia
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
*/

/// A click track for a page a reader is practising from.
///
/// The sound is *made*, not fetched.  A click is twenty milliseconds of a
/// triangle wave with an envelope on it, built in the browser's own audio
/// graph, so a metronome costs a page no file, no network request and no
/// licence -- and an instance that reaches no CDN at run time still has one.
///
/// The clicks are scheduled ahead of the clock rather than fired by a timer.
/// A timer that fires every beat drifts by however late the browser runs it,
/// and a metronome that drifts is worse than none; so the beat times are
/// counted out in the audio clock's own seconds, a tenth of a second ahead of
/// the sound card, and the timer only ever asks for the next few of them.
///
/// The words are the page's, not this file's.  A page writes both labels its
/// control can show -- the metronome running and the metronome stopped -- and
/// this script un-hides one of them, so a translated page stays translated.
///
/// A page may hold more than one metronome, so everything below is reached by
/// the identifier the markup carries.  The identifiers are the only contract
/// between this file and the view that renders it:
///
///   <id>-tempo        the tempo, in beats per minute
///   <id>-beats        the beats in a bar
///   <id>-toggle       the control that starts and stops it
///   <id>-start        that control's label while it is stopped
///   <id>-stop         that control's label while it is running
///   <id>-beat-<n>     the lamps, one per beat the meter can hold
///   <id>-lamps        the row the lamps live in
///   <id>-widget       the whole control, hidden until this script finds it

/// One metronome that is running: the audio graph it is heard through, the
/// timer that asks for its next beats, the beats already scheduled and where
/// in the bar it has got to.
type MetronomeState = {
  context: AudioContext;
  timer: number | null;
  /// The lamps still waiting to be lit: one timeout per beat already handed to
  /// the audio clock.
  pending: number[];
  nextBeat: number;
  beat: number;
  tempo: number;
};

const wikimusicMetronome = (() => {
  // How often the scheduler asks for more beats, and how far ahead of the
  // sound card it keeps them.  The lookahead is a compromise: long enough that
  // a late timer still has beats waiting, short enough that a tempo change is
  // heard within a beat of the reader making it.
  const lookaheadMilliseconds = 25;
  const lookaheadSeconds = 0.12;

  // The click itself: an accented first beat, a quiet one elsewhere.  The
  // frequencies are high enough to cut through a guitar and short enough not
  // to ring past the beat.
  const accentFrequency = 1600;
  const beatFrequency = 1000;
  const clickSeconds = 0.03;

  const defaultTempo = 120;
  const defaultBeats = 4;
  const slowestTempo = 20;
  const fastestTempo = 300;

  const running = new Map<string, MetronomeState>();

  const part = (id: string, suffix: string): HTMLElement | null =>
    document.getElementById(id + suffix);

  const bounded = (
    value: string | number | null | undefined,
    lowest: number,
    highest: number,
    fallback: number,
  ): number => {
    const number = Number.parseInt(String(value), 10);
    if (!Number.isFinite(number)) {
      return fallback;
    }
    return Math.min(Math.max(number, lowest), highest);
  };

  const tempoOf = (id: string): number => {
    const field = part(id, "-tempo") as HTMLInputElement | null;
    return bounded(field && field.value, slowestTempo, fastestTempo, defaultTempo);
  };

  const beatsOf = (id: string): number => {
    const field = part(id, "-beats") as HTMLSelectElement | null;
    return bounded(field && field.value, 1, 6, defaultBeats);
  };

  const lampsOf = (id: string): HTMLElement[] => {
    const lamps: HTMLElement[] = [];
    for (let beat = 1; beat <= 6; beat++) {
      const lamp = part(id, "-beat-" + beat);
      if (lamp) {
        lamps.push(lamp);
      }
    }
    return lamps;
  };

  // The lamps are the reader's own clock: the one that is lit is the beat that
  // is sounding.  A meter of three shows three of the six the page wrote.
  const showMeter = (id: string): void => {
    const beats = beatsOf(id);
    lampsOf(id).forEach((lamp, index) => {
      lamp.hidden = index >= beats;
      lamp.classList.add("opacity-40");
    });
  };

  const lightBeat = (id: string, index: number): void => {
    lampsOf(id).forEach((lamp, position) => {
      if (position === index) {
        lamp.classList.remove("opacity-40");
      } else {
        lamp.classList.add("opacity-40");
      }
    });
  };

  const click = (
    context: AudioContext,
    when: number,
    accent: boolean,
  ): void => {
    const oscillator = context.createOscillator();
    const gain = context.createGain();
    oscillator.type = "triangle";
    oscillator.frequency.value = accent ? accentFrequency : beatFrequency;
    gain.gain.setValueAtTime(0, when);
    gain.gain.linearRampToValueAtTime(accent ? 0.7 : 0.35, when + 0.002);
    gain.gain.exponentialRampToValueAtTime(0.0001, when + clickSeconds);
    oscillator.connect(gain);
    gain.connect(context.destination);
    oscillator.start(when);
    oscillator.stop(when + clickSeconds + 0.01);
  };

  const schedule = (id: string): void => {
    const state = running.get(id);
    if (!state) {
      return;
    }
    const beats = beatsOf(id);
    // A tempo read afresh on every lookahead is what makes the tempo field
    // take effect while the metronome is running, which is what a reader
    // turning it down mid-practice expects.
    state.tempo = tempoOf(id);
    const secondsPerBeat = 60 / state.tempo;
    while (state.nextBeat < state.context.currentTime + lookaheadSeconds) {
      const index = state.beat % beats;
      click(state.context, state.nextBeat, index === 0);
      // The lamp is lit when the sound is *heard*, not when it is scheduled,
      // so it waits for the audio clock to reach the beat it belongs to.
      const delay = Math.max(
        0,
        (state.nextBeat - state.context.currentTime) * 1000,
      );
      state.pending.push(setTimeout(() => lightBeat(id, index), delay));
      state.nextBeat += secondsPerBeat;
      state.beat += 1;
    }
  };

  const stopped = (id: string): void => {
    const state = running.get(id);
    if (state) {
      if (state.timer !== null) {
        clearInterval(state.timer);
      }
      state.pending.forEach(clearTimeout);
      if (state.context.state !== "closed") {
        state.context.close();
      }
      running.delete(id);
    }
    showMeter(id);
    const button = part(id, "-toggle");
    const start = part(id, "-start");
    const stop = part(id, "-stop");
    if (start) {
      start.hidden = false;
    }
    if (stop) {
      stop.hidden = true;
    }
    if (button) {
      button.setAttribute("aria-pressed", "false");
    }
  };

  const start = (id: string): void => {
    if (running.has(id)) {
      return;
    }
    const field = part(id, "-tempo");
    if (!field) {
      return;
    }
    const Sound: AudioContextConstructor | undefined =
      window.AudioContext || (window as SafariWindow).webkitAudioContext;
    if (!Sound) {
      return;
    }
    const context = new Sound();
    // A browser only lets a page make a sound after the reader has asked for
    // one, and pressing this control is exactly that; the context is created
    // here and nowhere else.
    context.resume();
    running.set(id, {
      context,
      timer: null,
      pending: [],
      nextBeat: context.currentTime + 0.08,
      beat: 0,
      tempo: tempoOf(id),
    });
    schedule(id);
    const state = running.get(id);
    if (state) {
      state.timer = setInterval(() => schedule(id), lookaheadMilliseconds);
    }
    showMeter(id);
    const button = part(id, "-toggle");
    const start = part(id, "-start");
    const stop = part(id, "-stop");
    if (start) {
      start.hidden = true;
    }
    if (stop) {
      stop.hidden = false;
    }
    if (button) {
      button.setAttribute("aria-pressed", "true");
    }
  };

  const toggle = (id: string): void => {
    if (running.has(id)) {
      stopped(id);
    } else {
      start(id);
    }
  };

  // A meter changed while the metronome runs is heard on the next beat, and
  // the lamps follow it straight away.
  const meterChanged = (id: string): void => {
    const state = running.get(id);
    if (state) {
      state.beat = 0;
    }
    showMeter(id);
  };

  const ready = (): void => {
    const widgets = document.querySelectorAll<HTMLElement>("[data-metronome]");
    Array.prototype.forEach.call(widgets, (widget: HTMLElement) => {
      widget.hidden = false;
      showMeter(widget.id);
    });
  };

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", ready);
  } else {
    ready();
  }

  return { toggle, meterChanged, start, stop };
})();

// The markup reaches these by name, the way the rest of the site's controls
// reach their own handlers.
function wikimusicMetronomeToggle(id: string): void {
  wikimusicMetronome.toggle(id);
}

function wikimusicMetronomeMeterChanged(id: string): void {
  wikimusicMetronome.meterChanged(id);
}
