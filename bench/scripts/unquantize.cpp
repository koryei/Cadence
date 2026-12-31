// Expands a quantized Whisper model to the 16-bit numbers that our engine reads.
//
//   unquantize small.en-q5_1.bin small.en-q5_1-as-fp16.bin
//
// Quantizing stores each weight in about 5 or 8 bits instead of 16, which loses a little
// precision. The engine cannot read such files. Expanding them does not bring the precision back,
// so running the result shows what quantizing does to ACCURACY. It says nothing about speed or
// memory: the expanded model is as large as the original.
//
// Formats: ggml-common.h and quantize_row/dequantize_row in ggml-quants.c, whisper.cpp c331e9ca.
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

namespace {

enum Type : int32_t { F32 = 0, F16 = 1, Q5_1 = 7, Q8_0 = 8 };
constexpr uint32_t kMagic = 0x67676d6c;
constexpr int kBlock = 32;  // both formats store 32 weights together
constexpr size_t kQ5Bytes = 24, kQ8Bytes = 34;

[[noreturn]] void fail(const std::string& why) {
  std::fprintf(stderr, "error: %s\n", why.c_str());
  std::exit(1);
}

struct File {
  std::FILE* handle;
  File(const char* path, const char* mode) : handle(std::fopen(path, mode)) {
    if (!handle) fail(std::string("cannot open ") + path);
  }
  void read(void* to, size_t n) {
    if (std::fread(to, 1, n, handle) != n) fail("the model file ends too early");
  }
  void write(const void* from, size_t n) {
    if (std::fwrite(from, 1, n, handle) != n) fail("cannot write the result. Is the disk full?");
  }
  int32_t copyNumber(File& to) {
    int32_t value;
    read(&value, 4);
    to.write(&value, 4);
    return value;
  }
  void copyBytes(File& to, size_t n) {
    std::vector<char> bytes(n);
    read(bytes.data(), n);
    to.write(bytes.data(), n);
  }
};

float half(const uint8_t* at) {
  _Float16 value;
  std::memcpy(&value, at, 2);
  return static_cast<float>(value);
}

// Block: scale, lowest value, the fifth bit of all 32 weights, then their lower four bits.
void expandQ5(const uint8_t* in, _Float16* out) {
  const float scale = half(in), lowest = half(in + 2);
  uint32_t fifth;
  std::memcpy(&fifth, in + 4, 4);
  for (int i = 0; i < kBlock; ++i) {
    const uint8_t pair = in[8 + i % 16];
    const int low = i < 16 ? pair & 15 : pair >> 4;
    out[i] = static_cast<_Float16>((low | ((fifth >> i & 1) << 4)) * scale + lowest);
  }
}

// Block: scale, then 32 signed bytes.
void expandQ8(const uint8_t* in, _Float16* out) {
  const float scale = half(in);
  for (int i = 0; i < kBlock; ++i) out[i] = static_cast<_Float16>(static_cast<int8_t>(in[2 + i]) * scale);
}

// Everything before the tensors is copied, except the number that says how weights are stored.
void copyHeader(File& in, File& out) {
  if (static_cast<uint32_t>(in.copyNumber(out)) != kMagic) fail("this is not a ggml Whisper model");
  for (int i = 0; i < 10; ++i) in.copyNumber(out);
  int32_t stored;
  in.read(&stored, 4);
  const int32_t plain = F16;
  out.write(&plain, 4);
  const int32_t mels = in.copyNumber(out), bins = in.copyNumber(out);
  if (mels <= 0 || mels > 1024 || bins <= 0 || bins > 4096) fail("the sound filters have an impossible size");
  in.copyBytes(out, size_t(mels) * bins * 4);
  const int32_t words = in.copyNumber(out);
  if (words < 0 || words > 1000000) fail("the vocabulary has an impossible size");
  for (int i = 0; i < words; ++i) {
    const int32_t length = in.copyNumber(out);
    if (length < 0 || length > 4096) fail("a vocabulary entry has an impossible size");
    in.copyBytes(out, length);
  }
}

// Copies or expands one tensor. Returns false at the end of the file.
bool copyTensor(File& in, File& out, int& expanded) {
  int32_t head[3];  // dimensions, name length, type
  const size_t got = std::fread(head, 1, sizeof head, in.handle);
  if (got == 0 && std::feof(in.handle)) return false;
  if (got != sizeof head) fail("the model file ends too early");
  const auto [dimensions, nameLength, type] = head;
  if (dimensions < 1 || dimensions > 4 || nameLength < 1 || nameLength > 256) fail("a tensor header is damaged");
  int32_t sizes[4] = {1, 1, 1, 1};
  in.read(sizes, 4 * size_t(dimensions));
  size_t count = 1;
  for (int32_t size : sizes) {
    if (size < 1 || count > (size_t(1) << 32) / size) fail("a tensor has an impossible size");
    count *= size;
  }
  const bool quantized = type == Q5_1 || type == Q8_0;
  if (!quantized && type != F32 && type != F16) fail("a tensor has type " + std::to_string(type) + "; only Q5_1 and Q8_0 can be expanded");
  if (quantized && sizes[0] % kBlock != 0) fail("a quantized row does not fill whole blocks");

  const int32_t newHead[3] = {dimensions, nameLength, quantized ? int32_t(F16) : type};
  out.write(newHead, sizeof newHead);
  out.write(sizes, 4 * size_t(dimensions));
  in.copyBytes(out, nameLength);
  if (!quantized) {
    in.copyBytes(out, count * (type == F32 ? 4 : 2));
    return true;
  }
  const size_t blocks = count / kBlock, blockBytes = type == Q5_1 ? kQ5Bytes : kQ8Bytes;
  std::vector<uint8_t> packed(blocks * blockBytes);
  std::vector<_Float16> plain(count);
  in.read(packed.data(), packed.size());
  for (size_t i = 0; i < blocks; ++i) {
    (type == Q5_1 ? expandQ5 : expandQ8)(&packed[i * blockBytes], &plain[i * kBlock]);
  }
  out.write(plain.data(), count * 2);
  ++expanded;
  return true;
}

}  // namespace

int main(int argc, char** argv) {
  if (argc != 3) fail("usage: unquantize QUANTIZED.bin RESULT.bin");
  // Renamed at the end, so that a stop half-way never looks like a finished model.
  const std::string partial = std::string(argv[2]) + ".part";
  File in(argv[1], "rb"), out(partial.c_str(), "wb");
  copyHeader(in, out);
  int tensors = 0, expanded = 0;
  while (copyTensor(in, out, expanded)) ++tensors;
  if (expanded == 0) fail("nothing in this model is quantized");
  if (std::fclose(out.handle) != 0 || std::rename(partial.c_str(), argv[2]) != 0) fail("cannot finish the result");
  std::printf("Expanded %d of %d tensors\n", expanded, tensors);
}
