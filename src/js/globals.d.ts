/* wikimusic - the free music knowledge encyclopaedia
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
*/

/// The ambient surface the scripts share, and nothing else.
///
/// A script is a global script rather than a module, so a type declared in one
/// of them is visible to all of them: what is written here is the little that
/// more than one script has to agree on.  Everything else a script knows about
/// a page it declares where it uses it, beside the code that uses it.

/// `webkitAudioContext' is the name Safari had for the audio interface before
/// it agreed on one, and it is not in the DOM types this build reads.  Two
/// scripts build an audio graph -- the chord guide and the metronome -- and
/// both reach the interface the same way.
type AudioContextConstructor = typeof AudioContext;
type SafariWindow = Window & {
  webkitAudioContext?: AudioContextConstructor;
};
