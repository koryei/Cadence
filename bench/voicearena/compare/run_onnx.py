"""Runs one ONNX speech model over the clips with ONNX Runtime, on the CPU.

    run_onnx.py --runtime onnx-asr --model-dir pk2-onnx [--int8] --manifest ... --clips ... --out ...
    run_onnx.py --runtime sherpa --model-dir pku-int8 --manifest ... --clips ... --out ...
    run_onnx.py --runtime moonshine --model-dir medium-streaming-en/quantized --manifest ...

`onnx-asr` reads the Parakeet TDT v2 export, `sherpa` the Parakeet Unified one,
and `moonshine` Moonshine's medium streaming model, which picks its own threads. The peak memory includes Python and ONNX Runtime; `startup_rss_mb` says how
much of it was there before the model was loaded.
"""
import argparse
import pathlib
import resource
import sys
import time
import wave

import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import clipset  # noqa: E402


def peak_mb():
    return round(resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024)


def read_wav(path):
    with wave.open(str(path)) as f:
        pcm = np.frombuffer(f.readframes(f.getnframes()), dtype="<i2")
    return pcm.astype(np.float32) / 32768


def onnx_asr_model(folder, int8, threads):
    """(function from sound to text, weight files)."""
    import onnx_asr
    import onnxruntime
    options = onnxruntime.SessionOptions()
    options.intra_op_num_threads = threads
    model = onnx_asr.load_model("nemo-parakeet-tdt-0.6b-v2", folder, quantization="int8" if int8 else None,
                                sess_options=options, providers=["CPUExecutionProvider"])
    names = (["encoder-model.int8.onnx", "decoder_joint-model.int8.onnx"] if int8 else
             ["encoder-model.onnx", "encoder-model.onnx.data", "decoder_joint-model.onnx"])
    return (lambda sound: model.recognize(sound, sample_rate=16000)), [folder / name for name in names]


def sherpa_model(folder, threads):
    import sherpa_onnx
    files = {part: next(folder.glob(f"{part}*.onnx")) for part in ("encoder", "decoder", "joiner")}
    recogniser = sherpa_onnx.OfflineRecognizer.from_transducer(
        **{part: str(path) for part, path in files.items()}, tokens=str(folder / "tokens.txt"),
        num_threads=threads, model_type="nemo_transducer", feature_dim=128)

    def transcribe(sound):
        stream = recogniser.create_stream()
        stream.accept_waveform(16000, sound)
        recogniser.decode_stream(stream)
        return stream.result.text

    # Weights too big for one ONNX file sit beside it, so every weight file is counted.
    return transcribe, [p for p in folder.iterdir() if p.is_file() and p.suffix in ("", ".onnx", ".data", ".weights")]


def moonshine_model(folder):
    """Moonshine's own runtime. Its voice detector cuts a clip into lines, which are joined with spaces."""
    from moonshine_voice.moonshine_api import ModelArch
    from moonshine_voice.transcriber import Transcriber
    model = Transcriber(folder, ModelArch.MEDIUM_STREAMING)

    def transcribe(sound):
        return " ".join(line.text.strip() for line in model.transcribe_without_streaming(sound.tolist(), 16000).lines)

    return transcribe, [p for p in folder.iterdir() if p.suffix == ".ort"]


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    clipset.arguments(parser)
    parser.add_argument("--runtime", choices=["onnx-asr", "sherpa", "moonshine"], required=True)
    parser.add_argument("--model-dir", type=pathlib.Path, required=True)
    parser.add_argument("--int8", action="store_true", help="onnx-asr only: the 8-bit files")
    parser.add_argument("--threads", type=int, default=8)
    args = parser.parse_args()

    clips = clipset.load(args.manifest, args.clips, args.split)
    startup = peak_mb()
    began = time.time()
    if args.runtime == "onnx-asr":
        transcribe, weights = onnx_asr_model(args.model_dir, args.int8, args.threads)
    elif args.runtime == "sherpa":
        transcribe, weights = sherpa_model(args.model_dir, args.threads)
    else:
        transcribe, weights = moonshine_model(args.model_dir)
    texts = {clip: transcribe(read_wav(wav)).strip() for clip, wav, _ in clips}
    clipset.save(args.out, texts, {
        "runtime": f"ONNX Runtime through {args.runtime}",
        "weight_bytes": sum(path.stat().st_size for path in weights),
        "peak_rss_mb": peak_mb(),
        "startup_rss_mb": startup,
        "wall_seconds": round(time.time() - began),
        "clips": len(clips),
    })
    print(f"{args.out.stem}: {len(clips)} clips, peak {peak_mb()} MB")


if __name__ == "__main__":
    main()
