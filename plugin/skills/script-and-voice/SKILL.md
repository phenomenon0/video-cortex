---
name: video-cortex-script-and-voice
description: Multi-character documentary scriptwriting, Fish Audio S2 Pro [tag] prosody direction, zero-shot local voice cloning via pure-CUDA fish-s2-cuda, and Whisper word-level timeline alignment for Video Cortex.
---

# Script & Voice Casting Skill

Video Cortex runs **Fish Audio S2 Pro locally in pure CUDA** (`engines/fish-s2-cuda`) with zero Python/PyTorch at inference time (`~112 MiB` RAM, `2×` realtime) and zero-shot voice cloning across arbitrarily many characters.

## Multi-Voice Casting Workflow (`plugin/tools/voice_cast.py`)

Write a cast script JSON:
```json
{
  "fps": 30,
  "cast": {
    "narrator": {
      "ref_audio": "refs/narrator.wav",
      "ref_text": "Exact reference transcript.",
      "profile": "narrator_warm",
      "pan": 0.0,
      "gain": 0.96
    },
    "enzo": {
      "ref_audio": "refs/enzo_ref.wav",
      "ref_text": "Exact character reference transcript.",
      "profile": "room_dialogue",
      "pan": 0.18,
      "gain": 0.92
    }
  },
  "lines": [
    {
      "id": "s01_hook",
      "scene_id": "scene_01",
      "speaker": "narrator",
      "pause_after_sec": 0.35,
      "text": "[deep documentary narrator, measured] In 1963, a tractor maker bought a Ferrari."
    },
    {
      "id": "s04_quote",
      "scene_id": "scene_04",
      "speaker": "enzo",
      "pause_after_sec": 0.45,
      "text": "[calm, aristocratic, slight pause] You may be able to drive a tractor, but you will never handle a Ferrari."
    }
  ]
}
```

Execute casting:
```bash
python3 plugin/tools/voice_cast.py \
  --script cast_script.json \
  --out-dir /var/tmp/vc-voices \
  --model-dir /path/to/fish-s2-pro \
  --codec /var/tmp/fish-s2-cuda-build/codec_folded.safetensors \
  --cli-bin /var/tmp/fish-s2-cuda-build/fish-s2-cli
```

Outputs:
- Per-line 44.1 kHz WAV files in `--out-dir/clips/`
- `voice_tracks.json` ready to drop directly into `FilmIr.audio_map.voice_tracks` (with acoustic `VoiceProfile`: `narrator_warm`, `room_dialogue`, `archival_radio`, `phone`)
- `timeline.json` with exact scene start/end frames & estimated or Whisper-refined word cues for `wordFrame()` / `wordSec()` binding.

## Cinema Audio Transitions (Run `video-cortex catalog --category audio`)

Avoid rigid slide-deck cuts where narration stops dead at the visual boundary:
- **J-Cut (`audio_transition.j_cut_sec: 0.45–1.0`)**: Incoming voice enters *before* the visual cut.
- **L-Cut (`audio_transition.l_cut_sec: 0.50–1.2`)**: Outgoing music/ambience lingers *after* the visual cut with equal-power fade-out.
- **Equal-Power Crossfades**: Default (`fade_curve: "equal_power"`) on all `voice_tracks` and `music_stems` — eliminates the `-3 dB` midpoint dip.
- **Transition DSP**: `filter_sweep` (`low_pass_open`, `low_pass_close`, `high_pass_open`, `high_pass_close`), `reverse_reverb: true`, `tape_stop: true`, plus `audio_map.auto_transition_sfx: true` for stereo-panned Foley coupled to every visual transition.
