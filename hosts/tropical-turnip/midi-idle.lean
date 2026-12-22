namespace Midi
@[extern "midi_open"] opaque init : IO UInt32
@[extern "midi_subscribe"] opaque subscribe (source : @& String) : IO UInt32
@[extern "midi_next"] opaque nextEvent (timeoutMs : UInt32) : IO UInt32
end Midi

namespace ScreenSaver
@[extern "saver_inhibit"] opaque inhibit (app reason : @& String) : IO UInt32
@[extern "saver_release"] opaque release (cookie : UInt32) : IO UInt32
end ScreenSaver

-- ALSA seq_event.h: NOTE..KEYPRESS and CONTROLLER..PITCHBEND.
-- Ignore system traffic, especially clock (36) and active sensing (42).
def isPlaying (event : UInt32) : Bool :=
  (5 ≤ event && event ≤ 8) || (10 ≤ event && event ≤ 13)

#guard [6, 7, 8, 10, 11, 12, 13].all isPlaying
#guard ![0, 36, 42, 130].any isPlaying

def main : IO Unit := do
  let _ ← Midi.init
  let mut retryAt := 0
  let mut lease : Option (UInt32 × Nat) := none
  repeat
    let now ← IO.monoMsNow
    if now ≥ retryAt then
      -- Resolve by name again after unplug/replug, even if ALSA reuses the ID.
      let _ ← Midi.subscribe "P-Series:0"
      retryAt := now + 2000
    let event ← Midi.nextEvent 1000
    let now ← IO.monoMsNow
    if isPlaying event then
      let cookie ← match lease with
        | some (cookie, _) => pure cookie
        | none => ScreenSaver.inhibit "midi-idle" "Playing P-Series"
      lease := some (cookie, now + 15000)
    else if let some (cookie, deadline) := lease then
      if now ≥ deadline then
        ScreenSaver.release cookie |> discard
        lease := none
