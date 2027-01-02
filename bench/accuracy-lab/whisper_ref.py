"""Whisper on the CPU, following Cadence's engine rule by rule.

The weights come from the same ggml file the app uses. The sound preparation, the
choice of each word piece and the way long recordings move from window to window
are ports of whisper.blood (mel.blood, token_rules.blood, `pick`, lanes.blood),
so the text can be compared with the engine's own. Each idea under test is an
option in `Options`; with the defaults this is the engine of today.
"""
import dataclasses
import math
import re
import struct
import wave
import zlib

import numpy as np
import torch
import torch.nn.functional as F

RATE, HOP, N_FFT = 16000, 160, 400
# "Real sound only" (engine/patches/0012). The loudest point of every recording is moved to the same
# level, so that silence after it is always the same value and can be encoded once, ahead of time.
PEAK = 1.5
SILENCE = (PEAK - 8 + 4) / 4
# A nearly silent recording is not made louder than this (30 dB), or its noise would look like speech.
MOST_GAIN = 3.0
# Encoder positions of silence (20 ms each) that are still encoded after the sound.
AFTER_SOUND = 8
LEAST_CTX = 16
FULL_FRAMES, FULL_CTX = 3000, 1500  # 30 seconds: 10 ms sound frames, 20 ms encoder positions
EOT, SOT, PREV, NO_SPEECH = 50256, 50257, 50360, 50361
TS_BEGIN, N_VOCAB = 50363, 51864
SAMPLE_LEN = 224
SUPPRESS = [
    1, 2, 7, 8, 9, 10, 14, 25, 26, 27, 28, 29, 31, 58, 59, 60, 61, 62, 63, 90, 91, 92, 93,
    357, 366, 438, 532, 685, 705, 796, 930, 1058, 1220, 1267, 1279, 1303, 1343, 1377, 1391, 1635, 1782, 1875, 2162,
    2361, 2488, 3467, 4008, 4211, 4600, 4808, 5299, 5855, 6329, 7203, 9609, 9959, 10563, 10786, 11420, 11709,
    11907, 13163, 13697, 13700, 14808, 15306, 16410, 16791, 17992, 19203, 19510, 20724, 22305, 22935, 27007,
    30109, 30420, 33409, 34949, 40283, 40493, 40549, 47282, 49146, 50257, 50357, 50358, 50359, 50360, 50361, 50362]


@dataclasses.dataclass(frozen=True)
class Pieces:
    """Where a model's special pieces are. Every English model shares one layout; the
    multilingual ones shift it and must also be told the language and the task."""
    eot: int
    sot: int
    prev: int
    no_speech: int
    ts_begin: int
    size: int
    start: tuple      # what the decoder is given before it writes its first piece
    specials: tuple   # special pieces that may never be written


ENGLISH = Pieces(EOT, SOT, PREV, NO_SPEECH, TS_BEGIN, N_VOCAB, (SOT,),
                 (50257, 50357, 50358, 50359, 50360, 50361, 50362))
# large-v3 and large-v3-turbo know 100 languages. The start says: English (50259), transcribe (50360).
LARGE_V3 = Pieces(50257, 50258, 50362, 50363, 50365, 51866, (50258, 50259, 50360),
                  (50258, 50359, 50360, 50361, 50362, 50363, 50364))
LAYOUTS = {pieces.size: pieces for pieces in (ENGLISH, LARGE_V3)}

# Marks that are not speech, as OpenAI's tokenizer lists them (`non_speech_tokens`).
NOT_SPEECH = [*'"#()*+/:;<=>@[\\]^_`{|}~「」『』',
              *"<< >> <<< >>> -- --- -( -[ (' (\" (( )) ((( ))) [[ ]] {{ }} ♪♪ ♪♪♪".split()]
MUSIC = "♩♪♫♬♭♮♯"


@dataclasses.dataclass(frozen=True)
class Options:
    margin: float | None = None   # seconds of empty window after the sound; None = always 30 s
    least: float = 0.0            # never use a window shorter than this many seconds
    step: int = 1                 # round the window up to a multiple of this many positions
    fill: str = "zero"            # what the empty part holds: "zero" (as today) or "silence"
    stop: float | None = None     # no new sentence may start later than this many seconds before the end
    tail: bool = False            # give the decoder ready-made results for the part that was not encoded
    real: bool = False            # encode only the real sound, against stored keys and values of silence
    guard: bool = False           # repeat a suspicious window with the full 30 s
    beams: int = 1
    retry: bool = False           # OpenAI's retry with rising temperature
    retry_beams: int = 0          # a second, wider pass on the windows that look unsure
    prompt: str = ""              # text fed before the start token, as OpenAI does for earlier text
    prompt_truth: bool = False    # the clip's own rare words as the prompt: an upper bound, not a setting
    only_words: bool = False      # allow only word pieces that some English word is spelled with

    def context(self, frames):
        """How many encoder positions a window with this many sound frames gets."""
        if self.real:
            return min(FULL_CTX, max(LEAST_CTX, math.ceil(frames / 2) + AFTER_SOUND))
        if self.margin is None:
            return FULL_CTX
        wanted = max(math.ceil(frames / 2) + round(self.margin * 50), round(self.least * 50))
        return min(FULL_CTX, math.ceil(wanted / self.step) * self.step)

    def last_start(self, frames, pieces=ENGLISH):
        """The first time stamp at which no new sentence may start any more."""
        if self.stop is None:
            return pieces.size
        return pieces.ts_begin + max(1, math.ceil(frames / 2 - self.stop * 50))


def read_wav(path):
    with wave.open(str(path)) as f:
        assert (f.getframerate(), f.getnchannels(), f.getsampwidth()) == (RATE, 1, 2), path
        return np.frombuffer(f.readframes(f.getnframes()), dtype="<i2")


class Model:
    def __init__(self, path):
        with open(path, "rb") as f:
            data = f.read()
        head = struct.unpack_from("<12i", data)
        assert head[0] == 0x67676D6C and head[11] == 1, "expected a ggml file with 16-bit weights"
        (self.n_ctx, self.width, self.heads, self.enc_layers) = head[2:6]
        assert head[1] in LAYOUTS, f"no layout is known for a vocabulary of {head[1]} pieces"
        self.pieces = LAYOUTS[head[1]]
        self.dec_layers = head[9]
        at = 48
        mels, bins = struct.unpack_from("<2i", data, at)
        self.filters = torch.tensor(np.frombuffer(data, "<f4", mels * bins, at + 8).reshape(mels, bins).copy())
        at += 8 + 4 * mels * bins
        count, = struct.unpack_from("<i", data, at)
        at += 4
        self.vocab = []
        for _ in range(count):
            size, = struct.unpack_from("<i", data, at)
            self.vocab.append(data[at + 4:at + 4 + size])
            at += 4 + size
        self.w, self.shapes = {}, {}
        while at < len(data):
            dims, name_size, kind = struct.unpack_from("<3i", data, at)
            shape = struct.unpack_from(f"<{dims}i", data, at + 12)[::-1]
            at += 12 + 4 * dims
            name = data[at:at + name_size].decode()
            at += name_size
            dtype = "<f2" if kind == 1 else "<f4"
            size = math.prod(shape)
            values = np.frombuffer(data, dtype, size, at).reshape(shape)
            at += size * np.dtype(dtype).itemsize
            self.w[name] = torch.tensor(values.astype(np.float32))
        for conv in ("encoder.conv1.bias", "encoder.conv2.bias"):
            self.w[conv] = self.w[conv].flatten()
        self.ranks = {piece: rank for rank, piece in enumerate(self.vocab)}
        self.suppress = self.never_written()
        # The engine has the English list written out, so the two ways must agree.
        assert self.pieces is not ENGLISH or self.suppress == SUPPRESS, "the list of banned pieces has changed"
        self.mask = torch.zeros(self.pieces.size, dtype=torch.bool)
        self.mask[self.suppress] = True
        # Filled in by the lab when a run allows only word pieces it was given.
        self.word_mask = None

    # --- Text ---------------------------------------------------------------

    def text(self, tokens):
        return b"".join(self.vocab[t] for t in tokens if t < self.pieces.eot)

    def never_written(self):
        """The pieces the decoder may not write: marks that are not speech, and the special ones."""
        banned = {self.join(" -")[0], self.join(" '")[0], *self.pieces.specials}
        for mark in [*NOT_SPEECH, *MUSIC]:
            for found in (self.join(mark), self.join(" " + mark)):
                if len(found) == 1 or mark in MUSIC:
                    banned.add(found[0])
        return sorted(banned)

    def encode_text(self, text):
        """GPT-2's word pieces: join the neighbours that come first in the list."""
        out = []
        for word in re.findall(r"'(?:s|t|re|ve|m|ll|d)| ?[^\W\d_]+| ?\d+| ?[^\s\w]+|\s+", text):
            out += self.join(word)
        return out

    def join(self, word):
        """The pieces of one word, or of one run of marks."""
        parts = [bytes([b]) for b in word.encode()]
        while len(parts) > 1:
            ranks = [self.ranks.get(a + b, math.inf) for a, b in zip(parts, parts[1:])]
            best = min(range(len(ranks)), key=ranks.__getitem__)
            if ranks[best] == math.inf:
                break
            parts[best:best + 2] = [parts[best] + parts[best + 1]]
        return [self.ranks[p] for p in parts]

    # --- Sound --------------------------------------------------------------

    def mel(self, pcm, level=False):
        """The normalised spectrogram [frames, 80 or 128], and the value that stands for silence.

        With `level`, the loudest point is moved to PEAK, and silence is always SILENCE.
        """
        frames = len(pcm) // HOP
        # OpenAI adds 30 s of zeros. Two more frames are all that can still touch the sound.
        audio = F.pad(torch.tensor(pcm.astype(np.float32) / 32768), (0, 3 * N_FFT))
        spec = torch.stft(audio, N_FFT, HOP, window=torch.hann_window(N_FFT), return_complex=True).abs() ** 2
        logs = (self.filters @ spec).clamp(min=1e-10).log10()
        if level:
            logs = (logs + min(PEAK - float(logs.max()), MOST_GAIN)).clamp(min=PEAK - 8)
            return ((logs[:, :frames] + 4) / 4).T, SILENCE
        floor = logs.max() - 8
        return ((logs[:, :frames].maximum(floor) + 4) / 4).T, float((max(floor, -10.0) + 4) / 4)

    def norm(self, x, name):
        return F.layer_norm(x, (x.shape[-1],), self.w[name + ".weight"], self.w[name + ".bias"])

    def linear(self, x, name):
        return F.linear(x, self.w[name + ".weight"], self.w.get(name + ".bias"))

    def split(self, x):
        return x.unflatten(-1, (self.heads, -1)).transpose(-3, -2)

    def mlp(self, x, name):
        return self.linear(F.gelu(self.linear(x, name + ".0")), name + ".2")

    def encode(self, mel, fill, ctx, silence=None, keep=None):
        """The encoder on `ctx` positions. Only the sound that is there is passed in.

        `silence` holds the keys and values of an all-silent window, one pair per layer. The sound
        then looks at them for every position after `ctx`, as if the whole 30 seconds were encoded.
        `keep` is a list that receives such pairs.
        """
        # Four more frames than the positions need, so that the convolutions see silence at the edge.
        frames = 2 * ctx + (4 if silence is not None or keep is not None else 0)
        x = torch.full((frames, mel.shape[1]), fill)
        x[:len(mel)] = mel[:frames]
        x = F.gelu(F.conv1d(x.T[None], self.w["encoder.conv1.weight"], self.w["encoder.conv1.bias"], padding=1))
        x = F.gelu(F.conv1d(x, self.w["encoder.conv2.weight"], self.w["encoder.conv2.bias"], stride=2, padding=1))
        x = x[0].T[:ctx] + self.w["encoder.positional_embedding"][:ctx]
        x = x[None]
        for layer in range(self.enc_layers):
            name = f"encoder.blocks.{layer}"
            y = self.norm(x, name + ".attn_ln")
            q, k, v = (self.split(self.linear(y, f"{name}.attn.{part}")) for part in ("query", "key", "value"))
            if keep is not None:
                keep.append((k.half(), v.half()))
            if silence is not None:
                k, v = (torch.cat([own, rest[:, :, ctx:].float()], 2) for own, rest in zip((k, v), silence[layer]))
            y = F.scaled_dot_product_attention(q, k, v).transpose(-3, -2).flatten(-2)
            x = x + self.linear(y, name + ".attn.out")
            x = x + self.mlp(self.norm(x, name + ".mlp_ln"), name + ".mlp")
        return self.norm(x, "encoder.ln_post")[0]

    def learn_silence(self):
        """Encodes 30 seconds of silence once. Returns the keys and values, and the encoder's result."""
        pairs = []
        result = self.encode(torch.zeros(0, len(self.filters)), SILENCE, FULL_CTX, keep=pairs)
        return pairs, result

    def encode_real(self, mel, ctx, learned):
        """Encodes only the real sound of a window. Silence stands in for everything after it."""
        pairs, result = learned
        return torch.cat([self.encode(mel, SILENCE, ctx, silence=pairs), result[ctx:]])

    # --- Words --------------------------------------------------------------

    def cross(self, sounds):
        """Keys and values of each encoder result, padded to one length, and who may look where."""
        longest = max(len(s) for s in sounds)
        padded = torch.stack([F.pad(s, (0, 0, 0, longest - len(s))) for s in sounds])
        allowed = None
        if any(len(s) != longest for s in sounds):
            allowed = (torch.arange(longest)[None] < torch.tensor([len(s) for s in sounds])[:, None])[:, None, None]
        # The engine keeps these in 16 bits.
        pairs = [tuple(self.split(self.linear(padded, f"decoder.blocks.{l}.cross_attn.{part}")).half().float()
                       for part in ("key", "value")) for l in range(self.dec_layers)]
        return pairs, allowed

    def step(self, tokens, at, cross, allowed, cache):
        """Feeds tokens [rows, n] at position `at`. Returns the scores after every token."""
        n = tokens.shape[1]
        x = self.w["decoder.token_embedding.weight"][tokens] + self.w["decoder.positional_embedding"][at:at + n]
        for layer in range(self.dec_layers):
            name = f"decoder.blocks.{layer}"
            y = self.norm(x, name + ".attn_ln")
            q, k, v = (self.split(self.linear(y, f"{name}.attn.{part}")) for part in ("query", "key", "value"))
            k, v = k.half().float(), v.half().float()
            if cache[layer] is not None:
                k, v = torch.cat([cache[layer][0], k], 2), torch.cat([cache[layer][1], v], 2)
            cache[layer] = (k, v)
            y = F.scaled_dot_product_attention(q, k, v, is_causal=n > 1)
            x = x + self.linear(y.transpose(-3, -2).flatten(-2), name + ".attn.out")
            q = self.split(self.linear(self.norm(x, name + ".cross_attn_ln"), name + ".cross_attn.query"))
            y = F.scaled_dot_product_attention(q, *cross[layer], attn_mask=allowed)
            x = x + self.linear(y.transpose(-3, -2).flatten(-2), name + ".cross_attn.out")
            x = x + self.mlp(self.norm(x, name + ".mlp_ln"), name + ".mlp")
        return F.linear(self.norm(x, "decoder.ln"), self.w["decoder.token_embedding.weight"])


def next_ranges(sampled, last_start=None, pieces=ENGLISH):
    """Which word pieces and which time stamps may come next (token_rules.blood).

    `last_start` is the one addition: a sentence that would start there or later is not
    begun, which leaves the end token as the only choice.
    """
    begin = pieces.ts_begin
    if not sampled:
        return 0, 0, begin, begin + 51
    last = sampled[-1]
    if last >= begin:
        if len(sampled) == 1 or sampled[-2] >= begin:
            return 0, begin, 0, 0
        return pieces.eot, begin, last, max(last, pieces.size if last_start is None else last_start)
    stamps = [t for t in sampled if t >= begin]
    return 0, begin, (stamps[-1] + 1 if stamps else begin), pieces.size


def allowed_logprobs(model, logits, sampled, last_start=None):
    """Log-probabilities after OpenAI's rules, -inf for what is not allowed (`pick`)."""
    text_lo, text_hi, ts_lo, ts_hi = next_ranges(sampled, last_start, model.pieces)
    begin = model.pieces.ts_begin
    kept = torch.full_like(logits, -math.inf)
    kept[text_lo:text_hi] = logits[text_lo:text_hi]
    kept[ts_lo:ts_hi] = logits[ts_lo:ts_hi]
    kept[model.mask] = -math.inf
    if model.word_mask is not None:
        kept[:begin][~model.word_mask[:begin]] = -math.inf
        kept[model.pieces.eot] = logits[model.pieces.eot]
    stamps = kept[begin:]
    if ts_hi > ts_lo and stamps.logsumexp(0) > kept[:begin].max():
        kept[:begin] = -math.inf
    return kept - kept.logsumexp(0)


@dataclasses.dataclass
class Result:
    tokens: list
    logprob: float
    no_speech: float
    steps: int
    # The least certain piece, the ratio OpenAI uses to spot repeats, and the temperature used.
    least: float = 0.0
    ratio: float = 0.0
    temperature: float = 0.0


def compression(raw):
    return len(raw) / len(zlib.compress(raw)) if raw else 0.0


def finish(model, tokens, probs, no_speech, steps, temperature=0.0):
    return Result(tokens, sum(probs) / (len(tokens) + 1), no_speech, steps, min(probs),
                  compression(model.text(tokens).strip()), temperature)


def start(model, sounds, prompt):
    cross, allowed = model.cross(sounds)
    cache = [None] * model.dec_layers
    pieces = model.pieces
    before = [pieces.prev, *prompt] if prompt else []
    first = [*before, *pieces.start]
    logits = model.step(torch.tensor([first] * len(sounds)), 0, cross, allowed, cache)
    # Whether there is speech at all is read right after the start piece, as OpenAI does.
    no_speech = logits[:, len(before)].softmax(-1)[:, pieces.no_speech].tolist()
    return cross, allowed, cache, len(first), logits[:, -1], no_speech


def greedy(model, sounds, prompt=(), temperature=0.0, generator=None, last_starts=None):
    """One result per encoder output: always the likeliest piece, or a random draw if temperature > 0."""
    cross, allowed, cache, at, logits, no_speech = start(model, sounds, prompt)
    eot = model.pieces.eot
    rows = len(sounds)
    last_starts = last_starts or [None] * rows
    sampled, probs, done = [[] for _ in range(rows)], [[] for _ in range(rows)], [False] * rows
    # The prompt, when there is one, is fed in one token at a time too.
    steps = [at] * rows
    while True:
        following = []
        for row in range(rows):
            if done[row]:
                following.append(eot)
                continue
            steps[row] += 1
            logprobs = allowed_logprobs(model, logits[row], sampled[row], last_starts[row])
            if temperature:
                token = int(torch.multinomial((logprobs / temperature).softmax(0), 1, generator=generator))
            else:
                token = int(logprobs.argmax())
            probs[row].append(float(logprobs[token]))
            if token != eot:
                sampled[row].append(token)
            done[row] = token == eot or len(sampled[row]) == SAMPLE_LEN
            following.append(token)
        if all(done):
            break
        logits = model.step(torch.tensor(following)[:, None], at, cross, allowed, cache)[:, -1]
        at += 1
    return [finish(model, sampled[r], probs[r], no_speech[r], steps[r], temperature) for r in range(rows)]


def beam(model, sound, width, prompt=(), last_start=None):
    """OpenAI's beam search with patience 1: follow the `width` best sentences side by side.

    `steps` counts the decoder rows evaluated, not the rounds: the engine, like any
    implementation, must run the decoder once per row, so a width of 3 costs about
    three times the decoder work of choosing the likeliest piece each time.
    """
    cross, allowed, cache, at, logits, (no_speech,) = start(model, [sound], prompt)
    beams = [([], [])]
    finished, steps = [], at
    for _ in range(SAMPLE_LEN):
        steps += len(beams)
        options = []
        for row, (tokens, probs) in enumerate(beams):
            best = allowed_logprobs(model, logits[row], tokens, last_start).topk(width + 1)
            for value, token in zip(best.values.tolist(), best.indices.tolist()):
                if value > -math.inf:
                    options.append((sum(probs) + value, row, token, value))
        options.sort(key=lambda o: -o[0])
        kept, rows = [], []
        for _, row, token, value in options:
            tokens, probs = beams[row]
            if token == model.pieces.eot:
                finished.append((tokens, probs + [value]))
            else:
                kept.append((tokens + [token], probs + [value]))
                rows.append(row)
            if len(kept) == width:
                break
        beams = kept
        if len(finished) >= width or not beams:
            break
        cache = [(k[rows], v[rows]) for k, v in cache]
        cross_rows = [(k.expand(len(rows), -1, -1, -1), v.expand(len(rows), -1, -1, -1)) for k, v in cross]
        logits = model.step(torch.tensor([b[0][-1:] for b in beams]), at, cross_rows, allowed, cache)[:, -1]
        at += 1
    # As in OpenAI's code, unfinished sentences only fill up places that are left.
    finished = finished[:width]
    finished += sorted(beams, key=lambda b: -sum(b[1]))[:width - len(finished)]
    tokens, probs = max(finished, key=lambda f: sum(f[1]) / max(len(f[0]), 1))
    return finish(model, tokens, probs, no_speech, steps)


def suspicious(result):
    """Signs of a bad window that cost nothing to check: a repeat, a low average or no end."""
    return result.ratio > 2.4 or result.logprob < -1 or len(result.tokens) == SAMPLE_LEN


def needs_retry(result):
    if result.no_speech > 0.6 and result.logprob < -1:
        return False
    return result.ratio > 2.4 or result.logprob < -1


def decode(model, sounds, options, last_starts):
    prompt = model.encode_text(" " + options.prompt.strip()) if options.prompt else ()
    if options.beams > 1:
        results = [beam(model, sound, options.beams, prompt, last) for sound, last in zip(sounds, last_starts)]
    else:
        results = greedy(model, sounds, prompt, last_starts=last_starts)
    if options.retry:
        for i, sound in enumerate(sounds):
            generator = torch.Generator().manual_seed(1)
            for temperature in (0.2, 0.4, 0.6, 0.8, 1.0):
                if not needs_retry(results[i]):
                    break
                tries = greedy(model, [sound] * 5, prompt, temperature, generator, [last_starts[i]] * 5)
                steps = results[i].steps + max(t.steps for t in tries)
                results[i] = max(tries, key=lambda t: t.logprob)
                results[i].steps = steps
    if options.retry_beams and options.beams == 1:
        for i, sound in enumerate(sounds):
            if not needs_retry(results[i]):
                continue
            again = beam(model, sound, options.retry_beams, prompt, last_starts[i])
            again.steps += results[i].steps
            if again.logprob > results[i].logprob:
                results[i] = again
            else:
                results[i].steps = again.steps
    return results


def apply_window(tokens, logprob, no_speech, size, ts_begin=TS_BEGIN):
    """Splits a window into pieces of text and says how far to move on (lanes.blood)."""
    if no_speech > 0.6 and logprob < -1:
        return [], size
    n = len(tokens)
    single_end = n >= 2 and tokens[-2] < ts_begin <= tokens[-1]
    ends = [i for i in range(1, n) if tokens[i] >= ts_begin and tokens[i - 1] >= ts_begin]
    if not ends:
        return [tokens], size
    if single_end:
        ends.append(n)
    pieces = [tokens[a:b] for a, b in zip([0, *ends], ends)]
    move = size if single_end else max(1, (tokens[ends[-1] - 1] - ts_begin) * 2)
    return pieces, move
