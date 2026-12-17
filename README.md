# tchak

![the opening: a mouth beatboxes the title](screenshots/opening.png)

Beatbox a groove and a band plays it, better. Press K3, say *boum*,
*tchak*, *ts* into the microphone for two bars, and tchak hears it: which
sound is a kick, a snare or a hi-hat, where each fell, how late you are.
It puts your groove right, as far as you ask, finds the drum groove it is
closest to, and a drummer and a bass player take it from there: fills at
the end of the phrases, crashes, a ride in the second eight bars, breaks,
drum solos made from your groove, and an ending. No microphone? Tap it on
the grid, the keys or a MIDI pad, or let the demo beatboxer show you.

## Install

- **norns-js**: open the scripts store (the bag button, top right), find it on the *made for
  norns-js* shelf, press **get**, then **restart** when the page asks.
- **norns**: in maiden, `;install https://github.com/pinktentacle/tchak`,
  then SYSTEM > RESTART once so its engine is loaded.

## Play

| | |
|---|---|
| K3 | record: a count-in of sticks, then two bars of beatbox |
| K2 | start the band; while it plays, a break |
| K2, held | the end |
| K1 + K3 | a drum solo now |
| K1 + K2 | forget your groove (the chosen one comes back) |
| E1 | tempo |
| E2 | correction, how far your groove is put right (*fix*) |
| E3 | energy (*fire*) |
| K1 + E1 | style |
| K1 + E2 | groove (*auto* takes the one nearest yours) |
| K1 + E3 | kit: by style, modelled, the 808 samples |

**The screen.** On the left are the kit's four lanes: from the top, the
cymbals, the hi-hat, the snare and the kick. Each column is a pulse of the
bar, and a dot is a stroke, which flashes as it sounds. The dashes under them
are the bass, higher for a higher note. On the right are the groove, its style,
what tchak is doing (*recording*, *groove*, *solo*, *break*) with the tempo,
the source and the kit, then two bars: *fix* is the correction (E2) and
*fire* the energy (E3). The four small squares at the top are the four bars of
the phrase.

While you record, a mouth at the top left opens with your voice, and each
sound it hears is drawn in the lane of the drum it stands for, where it fell in
the bar. *rec 2/2* means the second bar of two. The wide mark is where the
recording is now.

![recording: each sound you make, in the lane of the drum it stands for, where it fell](screenshots/recording.png)

When the recording ends, your sounds slide to the places they were put right
to, and a count of four comes before the band plays.

![heard: your sounds slide to their places, with the count before the band comes in](screenshots/heard.png)

Then the band plays your groove, with the bass under it.

![the band playing: cymbals, hi-hat, snare, kick, and the bass under them](screenshots/groove.png)

K2 while it plays makes a break, and the screen says *break*.

![a break](screenshots/break.png)

K1 + K3 starts a drum solo, and the screen says *solo*. The strokes flash as
they sound.

![a drum solo: the strokes flash as they sound](screenshots/solo.png)

**Beatboxing.** Three sounds are enough: a low *boum* for the kick, a
*tchak*, *pf* or *k* for the snare, a *ts* for the hi-hat; hold it,
*tsss*, for an open hat. Say them as you like: after each recording the
ear learns where your voice puts them, so the second take is heard
better than the first. With **headphones** the drums can play along as
you beatbox (*drums as you beatbox*) and the band keeps playing while
you record a new groove over it. With **speakers** (the default) the
band stops while you record, the count-in is quiet sticks, and tchak
learns how loud those sticks come back into the microphone so as not to
take them for you. A quiet microphone (a phone's has no gain control of
its own) is heard as a loud one: what the ear listens to is lifted from
the room's own floor, by 30 dB at most, and a sound counts only if it
stands out of that floor, so the room's noise is not taken for one.

**Tapping.** While recording, the whole grid is three pads (columns 1-5
kick, 6-11 snare, 12-16 hi-hat); K2 is a kick and K3 a snare; a MIDI pad
plays by its General MIDI note (36 kick, 38 snare, 42 hat; others by
register), with its velocity. Set *you play with* to *taps* to keep the
microphone off.

**The demo beatboxer** (*you play with* > *the demo beatboxer*): a
synthetic mouth says a groove of the style into the same ear your voice
goes to, with a voice's timing. It shows what tchak does, and it is how
the ear was measured.

**The grid**, when not recording: rows 1-5 are the kit (cymbals and
toms, open hat, hi-hat, snare, kick) and row 7 the bass, a column a
pulse. Press a key in
rows 2-5 to change that stroke (a kick: off, on, accent; a snare: on,
accent, ghost, cross-stick; a hat: on, accent; row 2 opens or closes the
hat). Hold one to hear its drum. Bottom row: record, play (hold: the
end), solo, four energy keys, mutes for kick, snare, hats, cymbals,
percussion and bass. On a grid of 64 half the cycle is shown, the bass on
row 6, then record, play, solo and the energy on row 7, the mutes on row 8,
whose last key goes to the other half. On a grid of 256, rows 10 to 16 are
the three pads, always there to play along.

## How it plays

**Hearing.** The engine listens all the time. A spectral onset detector
(and a second one on the lows, which catches a *boum* right after a *pf*)
marks each sound; 30 ms later the engine sends its levels under 200 Hz,
around 1.5 kHz and over 5 kHz, its spectral centroid and flatness, and
its time on the server's clock, which the script lines up with its own.
A sound is placed by where its energy lies (the centroid), its middle
against its hiss, and how noisy it is, and goes to the nearest of three
prototypes; a sound mostly under 200 Hz in its first 30 ms is a kick,
even under the hiss of an open hat still ringing. 85 ms after, the hiss
still there tells an open hat.

**Putting it right.** The two bars are folded into one, at 16 pulses or
12 (the division is chosen by how well each explains your timing), and
lateness is learned per input. A lag longer than half a pulse would turn
the whole groove; the correction tries the groove one or two pulses
earlier or later and takes that only if it fits clearly better.
*Correction* morphs your strokes towards the nearest groove of the style:
at 0 % you get exactly what you said, at 100 % the groove.

**The band.** Your kicks and snares stay; the hat the groove has goes
under them (a beatboxer cannot say both at once), and if you said no hat
at all the groove's comes in. Phrases are four bars: a fill on the
fourth, a crash after it, the open hat at the end of the second. The
second eight bars move to the ride. Energy brings sixteenths on the hat,
ghost notes, the kick's push, the style's percussion (tambourine,
shaker, cowbell, clap). The bass follows your kick in hip-hop and funk,
walks in the shuffle, drops the one in reggae, plays bossa or off-beats,
over the style's chords; it approaches each change by a note. Each voice
has a habit (the snare sits a little back), the tightness sets how much
they wander, the warm-up pushes the tempo and the energy a little as it
goes on. Every break and solo renews the variations.

## Styles and grooves

Nine styles, 30 grooves: rock / pop (backbeat, rock, pop, push,
driving), funk / soul (funk, funk two, open funk, soul), hip-hop (boom
bap, boom bap two, laid back), house / disco (four on the floor, disco,
two-step), breakbeat (breakbeat, breakbeat two, two-step break), reggae
(one drop, steppers, rockers), shuffle / blues in 12 (shuffle, slow
blues, half-time shuffle, 12/8 ballad), latin (bossa, afrobeat),
half-time (half-time, trap, half-time two). The style also sets the
swing, the kit, the bass's way and its scale.

## Measured

**Hearing** (the demo beatboxer through the engine in norns-js, the
correction at 0 %): 12 recordings of grooves of every style, 2 bars
each, all 12 heard exactly, open hats included (and a groove with a
kick right after an open hat, three times out of three). The features
of the demo's sounds: *boum* centroid 150 Hz, *pf* 3.5 kHz with its
middle above its hiss, *k* 1.7 kHz, *ts* 10 kHz nearly all hiss; open
hats leave 0.20 to 0.35 of their hiss after 85 ms, closed ones under
0.05. The ear
was tuned on that synthetic voice only: **your voice is the real test**,
and the first take is the hardest. With a synthetic microphone (taps at
-45 dBFS in a -65 dBFS room): 25 hits heard of 26 (19 without the lift),
at -55 dBFS 24 (12 without), the room alone none; at -20 dBFS in a
-45 dBFS room 27 (28 without).

**Level and load** (norns-js, the band playing): RMS 0.12 at energy 50
with either kit, 0.14 at 95, peaks 0.58 to 0.76. Each drum's level was
set by measuring it alone. The engine at under 3 % CPU on average, 5 %
at its peak.

## Parameters

- **tchak**: style, groove, tempo, correction, energy, variation,
  warm-up, swing, drum solos, solo length, breaks
- **you**: you play with (voice, taps, demo), you listen on (headphones,
  speakers), drums as you beatbox, mic gain, sensitivity, bars recorded,
  count-in, sticks, division, your latency, demo voice level
- **the band**: kit, bass, bass sound, key, kick / snare / toms tuning,
  tightness, dynamics, stereo width
- **mix**: kick, snare, hi-hat, toms, cymbals, percussion, bass
- **effects**: reverb, reverb size, reverb brightness, echo, echo on,
  echo time, echo repeats, echo brightness, compression, drive, bass,
  treble, level
- **midi**: in device and channel; out (drums on channel 10, the bass on
  its own channel), out device

What you recorded and what the ear learned of your voice are kept in
`dust/data/tchak/`, with the settings.

## Licence

MIT. The 808 kit plays the samples that come with norns
(`dust/audio/common/808`).
