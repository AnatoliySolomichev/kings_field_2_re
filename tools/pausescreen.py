#!/usr/bin/env python3
"""The PAUSE screen, as the game's own code draws and ends it.

    python3 tools/pausescreen.py                 its frames and runs over menu1
    python3 tools/pausescreen.py --export DIR    pausescreen.json, for godot/selftest.gd

`player_controller` reads the pad at the head of every frame, whatever the
player's state (0x80031120), and while the pause's slot is held --
`buttons & bind_pause` (0x80081882, START, which the options screen never
writes) -- calls `sub_8001a634`, the PAUSE screen: over the frame on the
screen (`sub_80027198`), the music cued off (`cue_sound([0x801b0a08])`) when
the music is on (`0x801b25dc`) and playing (`0x801b0a04` 1); `ui_sound(0xc)`;
every button let go (`pad_wait_release`); then two frames at a time of the
plate of 0x8007e5a0 at (0x6a, 0x71) and "pause" (gp + 0x6c) in the small
letters, shadowed, at (0x8c, 0x74), and one pad word (`pad_read_latch`), until
a word holds the pause's slot; then `ui_sound(0xc)`, every button let go, the
music cued back (`0x80067acc([0x801b0a08])`) on the same test, and
`sub_80027310(0)`, which puts the draw buffers back.

And pause_menu's hidden readout, `sub_8001a9dc`, which its main page draws
before the status page while R1 and L1 were both held at its last word: the
level loaded (`0x8018fadd`) times 10000 plus the player's cell across times
100 plus along, six figures with leading zeroes (`number_digits(v, 6, 1,
0)`), at (0xf7, 0xd2) -- 40 frames over levels and places strewn.

Each frame case strews the boxes' byte over menu1's RAM and keeps the
primitives of the frame after a few words that do not end it; each run,
scripted words, how many it took, the sounds, and the music's two calls over
the three bytes strewn. The self-test (`godot/selftest.gd _pause_screen`)
holds `menu.gd pause_frame`, `pause_press` and `pause_music` to them.
"""
import json
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mipsrun                                                       # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
PAUSE = 0x8001A634
PAD_LATCH, PAD_DRAIN, PAD_WAIT = 0x800279A4, 0x800279D8, 0x80027A40
FRAME_END = 0x800270F8
CUE_SOUND, MUSIC_BACK = 0x8007311C, 0x80067ACC
BIND_PAUSE = 0x80081882
MUSIC_ON, MUSIC_PLAYING, MUSIC_CUE = 0x801B25DC, 0x801B0A04, 0x801B0A08
BOX_SEMI = 0x801B25E4            # OPTION 2's last byte: the menus' boxes clear (1) or solid (0)
STOOD = (0x80027198, 0x80027310)
START, SELECT = 0x0800, 0x0100


class Done(Exception):
    pass


def _menu1():
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    return open(path, "rb").read() if os.path.exists(path) else None


def _cpu(ram, words):
    """menu1's machine with the pad stood in: pad_read_latch hands `words`
    in turn, then the pause's slot; the waits do nothing; the music's two
    calls are kept, with their argument."""
    cpu = mipsrun.menu_cpu(ram)
    left = list(words)
    music = []
    cpu.hooks[mipsrun.VSYNC] = lambda c: (c.wr(mipsrun.GP + 0x1C, 4, 0), 0)[1]
    cpu.hooks[PAD_WAIT] = lambda c: 0
    cpu.hooks[PAD_DRAIN] = lambda c: 0
    cpu.hooks[PAD_LATCH] = lambda c: left.pop(0) if left else c.rd(BIND_PAUSE, 2)
    cpu.hooks[CUE_SOUND] = lambda c: (music.append(["cue_sound", mipsrun.s32(c.r[4])]), 0)[1]
    cpu.hooks[MUSIC_BACK] = lambda c: (music.append(["sub_80067acc", mipsrun.s32(c.r[4])]), 0)[1]
    for a in STOOD:
        cpu.hooks[a] = lambda c: 0
    return cpu, left, music


def _word(rng, pause):
    """A pad word that may or may not hold the pause's slot."""
    w = rng.choice((0, 0, 0x1000, 0x4000, 0x20, 0x40, SELECT, rng.randrange(0x10000)))
    return w & ~pause


def frame_case(ram, rng):
    """The frame after a few words that do not end it: the plate and the word."""
    import gpuframe
    probe, _l, _m = _cpu(ram, [])
    pause = probe.rd(BIND_PAUSE, 2)
    words = [_word(rng, pause) for _ in range(rng.randrange(0, 4))]
    cpu, _left, _music = _cpu(ram, words)
    semi = rng.choice((0, 1))
    cpu.wr(BOX_SEMI, 1, semi)
    got = {"frames": 0}
    want = 2 * len(words) + rng.choice((1, 2))

    def frame_end(c):
        got["frames"] += 1
        if got["frames"] == want:
            buf = c.ram[0x1AEAE8]
            got["prims"] = mipsrun.two_d(gpuframe.frame(c.ram, buf))
            raise Done()
        return 0
    cpu.hooks[FRAME_END] = frame_end
    try:
        cpu.call(PAUSE)
    except Done:
        pass
    return {"screen": "pause", "words": words, "semi": semi,
            "prims": [[d, p] for d, p in got.get("prims", [])]}


def run_case(ram, rng):
    """The screen run whole on a scripted pad: how many words it took, the
    sounds, and the music's calls over its three bytes."""
    probe, _l, _m = _cpu(ram, [])
    pause = probe.rd(BIND_PAUSE, 2)
    if rng.random() < 0.3:
        pause = 1 << rng.randrange(16)
    words = [_word(rng, pause) for _ in range(rng.randrange(0, 8))]
    words.append(pause | (rng.randrange(0x10000) if rng.random() < 0.3 else 0))
    mipsrun.HEARD.clear()
    cpu, left, music = _cpu(ram, words)
    cpu.wr(BIND_PAUSE, 2, pause)
    on = rng.choice((0, 1, 1, rng.randrange(256)))
    playing = rng.choice((0, 1, 1, 2, -1))
    cue = rng.choice((0, 1, 5, rng.randrange(0x10000) - 0x8000))
    cpu.wr(MUSIC_ON, 1, on)
    cpu.wr(MUSIC_PLAYING, 4, playing & 0xFFFFFFFF)
    cpu.wr(MUSIC_CUE, 2, cue & 0xFFFF)
    cpu.hooks[FRAME_END] = lambda c: 0
    cpu.call(PAUSE)
    return {"screen": "pause_run", "words": words, "used": len(words) - len(left),
            "pause": pause, "heard": list(mipsrun.HEARD), "on": on, "playing": playing,
            "cue": cue, "music": music}


READOUT = 0x8001A9DC
LEVEL_LOADED, PLAYER_X, PLAYER_Z = 0x8018FADD, 0x801B25F0, 0x801B25F8


def readout_case(ram, rng):
    """The menu's cell readout, sub_8001a9dc, after frame_begin over menu1:
    the level loaded and the player's place strewn, the frame's primitives."""
    lv = rng.choice((rng.randrange(28), rng.randrange(28), rng.randrange(256)))
    x = rng.choice((rng.randrange(80 << 11), rng.randrange(1 << 11), rng.randrange(80 << 11)))
    z = rng.choice((rng.randrange(80 << 11), rng.randrange(1 << 11), rng.randrange(80 << 11)))
    semi = rng.choice((0, 1))
    m = bytearray(ram)
    for a, n, v in ((LEVEL_LOADED, 1, lv), (PLAYER_X, 4, x), (PLAYER_Z, 4, z), (BOX_SEMI, 1, semi)):
        o = a & 0x1FFFFF
        m[o:o + n] = v.to_bytes(n, "little")
    prims, _cpu = mipsrun.frame(bytes(m), [(READOUT,)])
    return {"screen": "readout", "level": lv, "x": x, "z": z, "semi": semi,
            "prims": [[d, p] for d, p in mipsrun.two_d(prims)]}


def cases(n=40, runs=100, seed=0x1A634):
    ram = _menu1()
    if ram is None:
        return [], []
    rng = random.Random(seed)
    frames = []
    while len(frames) < n:
        c = frame_case(ram, rng)
        if c["prims"]:
            frames.append(c)
    return frames, [run_case(ram, rng) for _ in range(runs)]


def readout_cases(n=40, seed=0x1A9DC):
    ram = _menu1()
    if ram is None:
        return []
    rng = random.Random(seed)
    return [readout_case(ram, rng) for _ in range(n)]


def export(out_dir):
    cs, rs = cases()
    with open(os.path.join(out_dir, "pausescreen.json"), "w") as fh:
        json.dump({"_note": "tools/pausescreen.py: sub_8001a634's frames as the game's own "
                            "draws them over menu1, and its runs on scripted pads; "
                            "sub_8001a9dc's readout over places strewn",
                   "cases": cs, "runs": rs, "readout": readout_cases()},
                  fh, separators=(",", ":"))
    return len(cs), len(rs)


def main():
    a = sys.argv[1:]
    if a and a[0] == "--export":
        n, r = export(a[1] if len(a) > 1 else os.path.join(ROOT, "out", "godot"))
        print(f"pausescreen.json: {n} frames, {r} runs")
        return 0
    cs, rs = cases()
    if not cs:
        print("  no menu1 snapshot to run the PAUSE screen over")
        return 0
    drawn = sum(1 for c in cs if c["prims"])
    cued = sum(1 for r in rs if r["music"])
    ro = readout_cases()
    shown = sum(1 for c in ro if len(c["prims"]) == 12)
    print(f"  the PAUSE screen (sub_8001a634) as the game's own draws it over menu1: {drawn} of "
          f"{len(cs)} frames caught, {sum(len(c['prims']) for c in cs)} primitives; {len(rs)} "
          f"runs on scripted pads, {cued} with the music cued off and back; the menu's cell "
          f"readout (sub_8001a9dc) {shown} of {len(ro)} frames of six figures")
    return 0 if drawn == len(cs) and shown == len(ro) else 1


if __name__ == "__main__":
    sys.exit(main())
